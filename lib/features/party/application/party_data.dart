import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/net_log.dart';

import 'package:material_ui/material_ui.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;

import '../../../core/db/media_repository.dart';
import '../../../core/providers.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../domain/party_event.dart';
import '../../../core/db/party_shots.dart';
import 'party_api.dart';
import 'party_state.dart';

/// When the server's photo list is asked for again on its own (a refresh
/// button and pulling down ask any time; so does opening the board, if
/// it's been a while):
///  * before anything can show (a party that hasn't opened, photos face
///    down till the morning after): not at all, until that moment;
///  * an instant party that's on: every minute;
///  * the day after it ends (or after the reveal): every 10 minutes, for
///    shots sent late from phones that had no signal;
///  * after that: never (only a refresh).
/// Each ask is a "not modified" from the server unless something changed.
Duration? partyRefreshAfter(PartyEvent e, DateTime now) {
  const live = Duration(minutes: 1), late = Duration(minutes: 10), day = Duration(days: 1);
  if (e.reveal == PartyReveal.instant) {
    if (e.upcomingAt(now)) return e.startsAt.difference(now);
    if (e.liveAt(now)) {
      final left = e.endsAt.difference(now);
      return left < live ? left : live;
    }
    return now.difference(e.endsAt) < day ? late : null;
  }
  // morning after: while it's on, the count every minute; then the reveal
  if (e.liveAt(now)) {
    final left = e.endsAt.difference(now);
    return left < live ? left : live;
  }
  if (!e.revealedAt(now)) return e.revealAt.difference(now);
  return now.difference(e.revealAt) < day ? late : null;
}

/// Whether the photos can be out at all yet.
bool partyPhotosOut(PartyEvent e, DateTime now) =>
    e.reveal == PartyReveal.instant ? !e.upcomingAt(now) : e.revealedAt(now);

/// Nobody else is in [e] and every shot in it is this phone's: nothing to
/// fetch from the server (standby).
bool partyAlone(PartyEvent e) => e.guests < 2 && e.shots <= PartyMine.count(e.id);

/// This phone's own shot count per party, as last counted (party_state's
/// taken() and the shots database).
abstract final class PartyMine {
  static final _counts = <String, int>{};
  static int count(String id) => _counts[id] ?? 0;
  static void set(String id, int n) => _counts[id] = n;
}

final _random = math.Random();

/// Up to [seconds] at random (timed asks spread out across phones).
Duration _spread(int seconds) => Duration(milliseconds: _random.nextInt(seconds * 1000));

/// When each event's list last came from the server.
final _fetchedAt = <String, DateTime>{};

/// Events whose phone-kept list has been shown this launch.
final _shownKept = <String>{};

/// Asks the server for [eventId]'s photos now (the refresh button).
void refreshPartyPhotos(WidgetRef ref, String eventId) => ref.invalidate(_serverPhotosProvider(eventId));

/// The same, only if it's been more than [stale] (opening the board).
void freshenPartyPhotos(WidgetRef ref, String eventId, {Duration stale = const Duration(seconds: 30)}) {
  final at = _fetchedAt[eventId];
  if (at == null || DateTime.now().difference(at) > stale) refreshPartyPhotos(ref, eventId);
}

/// The server's list, asked for again on [partyRefreshAfter]'s timetable,
/// and only while the app is in front (back in front, at once if due).
/// A party's photos stay in memory 10 minutes after the last screen showing
/// them goes (they were fetched again from nothing each time: the
/// Corkboard's strip vanished and the board spun for seconds).
void _keepAWhile(Ref ref) {
  final link = ref.keepAlive();
  Timer? t;
  ref.onCancel(() => t = Timer(const Duration(minutes: 10), link.close));
  ref.onResume(() => t?.cancel());
  ref.onDispose(() => t?.cancel());
}

final _serverPhotosProvider = FutureProvider.autoDispose.family<List<PartyPhoto>, String>((
  ref,
  eventId,
) async {
  _keepAWhile(ref);
  // (only what the timetable depends on: a new shot count alone doesn't
  // fetch the list again)
  ref.watch(
    partyProvider.select((s) {
      final x = s.events.where((x) => x.id == eventId).firstOrNull;
      return x == null ? null : (x.reveal, x.startsAt, x.endsAt, x.revealAt, x.removed, partyAlone(x));
    }),
  );
  final e = ref.read(partyProvider).events.where((x) => x.id == eventId).firstOrNull;
  // (still being made: nothing on the server yet)
  if (e == null || e.pending) return const [];
  final now = DateTime.now();
  final after = partyRefreshAfter(e, now);
  if (after != null) {
    var due = false;
    // (a few seconds' spread: every phone at hundreds of parties revealed
    // at 9 doesn't ask in the same second)
    final t = Timer(after + const Duration(seconds: 1) + _spread(8), () {
      final front = WidgetsBinding.instance.lifecycleState;
      if (front == null || front == AppLifecycleState.resumed) {
        ref.invalidateSelf();
      } else {
        due = true;
      }
    });
    final life = AppLifecycleListener(onResume: () => due ? ref.invalidateSelf() : null);
    ref.onDispose(() {
      t.cancel();
      life.dispose();
    });
  }
  final out = partyPhotosOut(e, now);
  try {
    PartyMine.set(e.id, await ref.read(partyShotsProvider).countFor(e.id));
  } catch (_) {}
  // Standby: nobody else in it, nothing but this phone's own shots, or
  // people in it but nothing shot by anyone yet. Nothing to download (its
  // own shots show from the phone); only the party itself now and then, to
  // notice someone joining or the first shot.
  if (partyAlone(e) || e.shots == 0) {
    if (e.liveAt(now) || e.upcomingAt(now)) {
      final t = Timer(const Duration(minutes: 5) + _spread(30), () async {
        final front = WidgetsBinding.instance.lifecycleState;
        if (front != null && front != AppLifecycleState.resumed) return;
        try {
          ref.read(partyProvider.notifier).update(await ref.read(partyApiProvider).refresh(e));
        } catch (_) {}
        ref.invalidateSelf();
      });
      ref.onDispose(t.cancel);
    }
    return const [];
  }
  // (nothing to show and nothing going on: the server isn't asked; while a
  // morning-after party is on it is, for the live shot count alone)
  if (!out && !e.liveAt(now)) return const [];
  final api = ref.read(partyApiProvider);
  // First time this launch: the list kept on the phone at once (the board,
  // the Corkboard strip and the widgets show it straight away), then the
  // server's changes since (a 304 or a few rows).
  if (_shownKept.add(eventId) && out) {
    final kept = await api.keptPhotos(e);
    if (kept != null && kept.isNotEmpty) {
      NetLog.note('photo list ${e.code}: the copy kept on the phone shown at once (${kept.length} photos)');
      scheduleMicrotask(ref.invalidateSelf);
      return kept;
    }
  }
  final t = Stopwatch()..start();
  final list = await api.photos(e);
  NetLog.note('photo list ${e.code}: ${t.elapsedMilliseconds} ms, ${list.length} photos');
  _fetchedAt[eventId] = DateTime.now();
  // (the party's own state rides on the list: merged in, no request of its own)
  final st = api.eventState(eventId);
  if (st != null) ref.read(partyProvider.notifier).merge(eventId, st);
  // (everyone's shots as they're taken, carried by the list)
  final live = api.liveShots(eventId);
  if (live != null) ref.read(partyProvider.notifier).liveShots(eventId, live);
  // (guests' reports waiting for a host: PartyAlertListener asks)
  ref.read(partyAlertCountProvider.notifier).set(eventId, api.alertCount(eventId));
  return out ? list : const [];
});

/// The board's photos for an event: the server's list, and once the photos
/// are out, this phone's own shots as soon as they're developed, from the
/// phone, even before the server has them (no signal, still sending).
final partyPhotosProvider = FutureProvider.autoDispose.family<List<PartyPhoto>, String>((ref, eventId) async {
  _keepAWhile(ref);
  PartyShots? shots;
  try {
    final repo = ref.watch(partyShotsProvider);
    shots = repo;
    // (a new shot of one's own: the phone's list again, not the server's)
    final sub = repo.changes.listen((_) => ref.invalidateSelf());
    ref.onDispose(sub.cancel);
  } catch (_) {
    // (no shots database: tests)
  }
  final e = ref.watch(partyProvider.select((s) => s.events.where((x) => x.id == eventId).firstOrNull));
  if (e == null) return const [];
  final now = DateTime.now();
  final out = partyPhotosOut(e, now);
  List<PartyPhoto> server;
  try {
    server = await ref.watch(_serverPhotosProvider(eventId).future);
  } catch (_) {
    if (!out) rethrow;
    server = const [];
  }
  if (!out || shots == null) return server;
  final have = {for (final p in server) p.id};
  final own = <PartyPhoto>[];
  // This phone's own shots already on the server: shown from the phone's
  // file, never downloaded again.
  final local = <String, String>{};
  DateTime? next;
  try {
    for (final m in await shots.shotsFor(eventId)) {
      final path = m.outputPath;
      if (path != null && !m.isVideo && have.contains(m.id) && File(path).existsSync()) local[m.id] = path;
      if (have.contains(m.id) || m.isVideo || path == null || m.status != MediaStatus.ready) continue;
      final ready = m.capturedAt.add(CameraCatalog.byId(m.cameraId).developTime);
      if (ready.isAfter(now)) {
        // (in again the moment the next one is developed)
        if (next == null || ready.isBefore(next)) next = ready;
        continue;
      }
      own.add(
        PartyPhoto(
          id: m.id,
          guestId: '',
          guestName: 'You',
          cameraId: m.cameraId,
          takenAt: m.capturedAt,
          path: path,
          mine: true,
        ),
      );
    }
  } catch (_) {}
  if (next != null) {
    final t = Timer(next.difference(now) + const Duration(milliseconds: 500), ref.invalidateSelf);
    ref.onDispose(t.cancel);
  }
  if (local.isNotEmpty) {
    server = [for (final p in server) local.containsKey(p.id) ? p.withPath(local[p.id]!) : p];
  }
  if (own.isEmpty) return server;
  return [...server, ...own]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
});

/// This phone's shots for an instant-reveal event that are still developing
/// on the event's clock (each stock's develop time), shown as the darkroom
/// shows its own: developing, with the time they come out.
final partyDevelopingProvider = StreamProvider.autoDispose.family<List<MediaItem>, String>((
  ref,
  eventId,
) async* {
  final shots = ref.watch(partyShotsProvider);
  Future<List<MediaItem>> read() async {
    final now = DateTime.now();
    return [
      for (final m in await shots.shotsFor(eventId))
        if (m.capturedAt.add(CameraCatalog.byId(m.cameraId).developTime).isAfter(now))
          m.withDevelop(
            readyAt: m.capturedAt.add(CameraCatalog.byId(m.cameraId).developTime),
            status: MediaStatus.ready,
          ),
    ]..sort((a, b) => a.readyAt.compareTo(b.readyAt));
  }

  // Read again when a shot changes or the next one comes out (no polling).
  final tick = StreamController<void>();
  Timer? timer;
  void arm(List<MediaItem> list) {
    timer?.cancel();
    if (list.isEmpty) return;
    final wait = list.first.readyAt.difference(DateTime.now());
    timer = Timer(
      wait.isNegative ? Duration.zero : wait + const Duration(milliseconds: 300),
      () => tick.add(null),
    );
  }

  final sub = shots.changes.listen((_) => tick.add(null));
  ref.onDispose(() {
    timer?.cancel();
    unawaited(sub.cancel());
    unawaited(tick.close());
  });
  var list = await read();
  arm(list);
  yield list;
  await for (final _ in tick.stream) {
    list = await read();
    arm(list);
    yield list;
  }
});

/// Per event: guests' reports waiting for this phone's answer (hosts and
/// co-hosts), as the last photo list said.
final partyAlertCountProvider = NotifierProvider<PartyAlertCount, Map<String, int>>(PartyAlertCount.new);

class PartyAlertCount extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() => const {};

  void set(String eventId, int n) {
    if ((state[eventId] ?? 0) != n) state = {...state, eventId: n};
  }
}
