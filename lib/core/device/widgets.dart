import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

import '../../features/cameras/domain/camera_catalog.dart';
import '../brand/app_look.dart';
import '../db/favourites.dart';
import '../diagnostics/launch_timer.dart';
import '../diagnostics/crumbs.dart';
import '../processing/taken_date.dart';
import '../../features/settings/application/settings_controllers.dart';
import '../monetization/pro.dart';
import '../monetization/allowance.dart';
import '../db/media_repository.dart';
import '../../features/corkboard/application/sample_prints.dart';
import '../../features/party/domain/party_event.dart';
import '../../features/party/application/party_api.dart';
import '../../features/party/application/party_state.dart';
import '../../features/party/domain/party_invite.dart';
import '../../features/party/presentation/party_text.dart';
import '../../features/camera/application/camera_ui_state.dart'
    show PrefKeys, appModeProvider, selectedCameraProvider;
import '../providers.dart';

/// The home and lock screen widgets (iPhone: ios/DarkroomWidgets; Android:
/// DarkroomWidget.kt): what they show comes from here, through the native
/// side's `darkroom/widgets` (AppDelegate / MainActivity)
/// into a keychain item they share. Sent when the developer or the board
/// changes, when the app icon changes, and when the app goes to the
/// background; the widgets count the developer down by themselves from the
/// ready times.
///
/// Their taps come back as links, `darkroom://open/<route>` (Flutter's deep
/// linking): `corkboard`, `camera/<id>`, or nothing (just open). They
/// become routes the camera screen follows (pendingRouteProvider), as the
/// app icon's shortcuts do.
/// Android: the Live Update on the lock screen and in the status bar
/// (LiveUpdate.kt) is on, unless switched off in Settings.
final liveUpdateProvider = NotifierProvider<LiveUpdateNotifier, bool>(LiveUpdateNotifier.new);

class LiveUpdateNotifier extends Notifier<bool> {
  @override
  bool build() {
    try {
      return ref.read(sharedPrefsProvider).getBool(PrefKeys.liveUpdate) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(PrefKeys.liveUpdate, on);
  }
}

abstract final class WidgetBridge {
  static const _channel = MethodChannel('darkroom/widgets');

  static Timer? _debounce;
  static String? _sentImages;
  static String? _sentPrints;
  static Set<String> _sentPool = const {};

  /// A print's slight tilt, its own for good: from its id, -5.7..5.7
  /// degrees, never nearly straight (digital pictures sit straight).
  @visibleForTesting
  static double tiltOf(String id) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    final a = (h % 900) / 100 - 4.5;
    return a.abs() < 1.2 ? (a < 0 ? a - 1.2 : a + 1.2) : a;
  }

  static String? _pictureOf(MediaItem m) {
    for (final p in [m.thumbPath, if (m.kind == MediaKind.photo) m.outputPath]) {
      if (p != null && File(p).existsSync()) return p;
    }
    return null;
  }

  /// A picture file as a ~360 px PNG for the widget's print. Made on the
  /// CPU in a background isolate, never by the GPU: widgets are sent as the
  /// app goes to the background, and reading an image back from the GPU
  /// then (no screen to draw on) crashed phones on OpenGL (Play crash
  /// reports, Motorola / Redmi).
  static Future<Uint8List?> _fileThumbnail(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      return await Isolate.run(() => _png(bytes, 360));
    } catch (_) {
      return null;
    }
  }

  /// The big widget's stats: up to four that mean something right now,
  /// most useful first, never a zero or something that doesn't apply (no
  /// battery or roll on Pro; at a party, the party's numbers).
  static Future<List<Map<String, String>>> _statsOf(
    ProviderContainer c,
    MediaRepository film,
    MediaRepository sd,
    List<MediaItem> pending,
    int board,
    PartyEvent? party,
    DateTime now,
  ) async {
    final out = <Map<String, String>>[];
    void add(String value, String label) {
      if (out.length < 4) out.add({'value': value, 'label': label});
    }

    String clock(DateTime t) => PartyText.clock(t);
    String left(Duration d) => d.inMinutes >= 120
        ? '${d.inHours}h'
        : d.inMinutes >= 1
        ? '${d.inMinutes}m'
        : 'now';

    // At a Party Roll: its own numbers.
    if (party != null && now.isBefore(party.endsAt)) {
      if (party.guests >= 2) add('${party.guests}', 'guests');
      final live = party.liveAt(now);
      if (live) add(left(party.endsAt.difference(now)), 'left');
      if (party.reveal == PartyReveal.morningAfter && now.isBefore(party.revealAt)) {
        add(clock(party.revealAt), 'photos out');
      }
      if (!live) add(PartyText.when(party.startsAt, now), 'opens');
      return out;
    }

    var pro = false;
    try {
      pro = c.read(proProvider);
    } catch (_) {}

    // Developing: when it'll all be out (more than one: the next is shown already).
    final waiting = pending.where((m) => m.readyAt.isAfter(now)).toList();
    if (waiting.length > 1) {
      final last = waiting.map((m) => m.readyAt).reduce((a, b) => a.isAfter(b) ? a : b);
      add(clock(last), 'all ready');
    }

    // The free version: today's roll and the digital battery (Pro has neither).
    if (!pro) {
      try {
        final a = c.read(allowanceProvider.notifier).today;
        final stock = a.stock;
        if (stock == null) {
          add('1 roll', 'ready to load today');
        } else if (a.filmUsed >= a.rollSize) {
          add('Out', 'new roll at ${Allowance.refillHour}am');
        } else {
          final spec = CameraCatalog.byId(stock);
          final n = a.rollSize - a.filmUsed;
          add(spec.recordsVideo ? '${n}s' : '$n left', '${spec.name} today');
        }
        if (a.batteryUsed > 0) {
          add(
            '${((Allowance.battery - a.batteryUsed).clamp(0, Allowance.battery) * 100 ~/ Allowance.battery)}%',
            'digital battery',
          );
        }
      } catch (_) {}
    }

    // What's been shot: the board, this week, a streak, and all-time.
    if (board > 0) add('$board', board == 1 ? 'print on the board' : 'prints on the board');
    final days = <String>{};
    var week = 0, total = 0;
    for (final repo in [film, sd]) {
      for (final m in await repo.all()) {
        if (SamplePrints.isSample(m)) continue;
        total++;
        final t = m.capturedAt;
        if (now.difference(t) < const Duration(days: 7)) week++;
        days.add('${t.year}-${t.month}-${t.day}');
      }
    }
    if (week > 0 && week != board) add('$week', 'this week');
    var streak = 0;
    var d = DateTime(now.year, now.month, now.day);
    // (today not shot yet doesn't break it: counted from yesterday)
    if (!days.contains('${d.year}-${d.month}-${d.day}')) d = d.subtract(const Duration(days: 1));
    while (days.contains('${d.year}-${d.month}-${d.day}')) {
      streak++;
      d = d.subtract(const Duration(days: 1));
    }
    if (streak >= 2) add('$streak days', 'in a row');
    if (total >= 20 && total != board) add('$total', 'photos taken');
    return out;
  }

  /// The photo widget's pool (see publish): (item, digital?, its kinds).
  static Future<List<({MediaItem item, bool digital, List<String> cats})>> _poolOf(
    ProviderContainer c,
    MediaRepository film,
    MediaRepository sd,
    DateTime now,
  ) async {
    Set<String> stars;
    try {
      stars = c.read(favouritesProvider);
    } catch (_) {
      stars = const {};
    }
    final all = <({MediaItem item, bool digital, List<String> cats})>[];
    for (final (repo, digital) in [(film, false), (sd, true)]) {
      for (final m in await repo.readyItems()) {
        if (m.kind != MediaKind.photo || m.readyAt.isAfter(now) || SamplePrints.isSample(m)) continue;
        // (Photo Room makes: collages, cards and strips don't fit a photo's frame)
        if (_pictureOf(m) == null || CameraCatalog.isPhotoRoom(m.cameraId)) continue;
        all.add((
          item: m,
          digital: digital,
          cats: [
            if (m.fromParty) 'party' else if (digital) 'digital' else 'film',
            if (stars.contains(m.id)) 'favourites',
          ],
        ));
      }
    }
    // (the same pick all day: a new one tomorrow)
    final rnd = math.Random(now.year * 1000 + now.month * 40 + now.day);
    final shuffled = [...all]..shuffle(rnd);
    final picked = <String, ({MediaItem item, bool digital, List<String> cats})>{};
    for (final cat in const ['film', 'digital', 'favourites', 'party']) {
      for (final p in shuffled.where((p) => p.cats.contains(cat)).take(4)) {
        picked[p.item.id] = p;
      }
    }
    for (final p in shuffled) {
      if (picked.length >= 16) break;
      picked[p.item.id] = p;
    }
    return picked.values.take(16).toList();
  }

  static bool _stampsNow(ProviderContainer c, String cameraId) {
    if (!CameraCatalog.byId(cameraId).supportsTimestamp) return false;
    try {
      return c.read(cameraSettingsProvider.notifier).of(cameraId).timestamp;
    } catch (_) {
      return false;
    }
  }

  /// Pool photos with their own date stamp burned in (TakenDate.stamped):
  /// the widget keeps it in view and adds none.
  static final _stamped = <String, bool>{};

  /// A pool photo: a 360 px JPEG, made on the CPU; and whether its file says
  /// it has a date stamp (null: not said).
  static Future<(Uint8List, bool?)?> _poolPicture(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      return await Isolate.run(() {
        final d = img.decodeImage(bytes);
        if (d == null) return null;
        final stamped = TakenDate.stamped(d.exif);
        final long = math.max(d.width, d.height);
        final small = long > 360
            ? img.copyResize(
                d,
                width: d.width >= d.height ? 360 : null,
                height: d.height > d.width ? 360 : null,
              )
            : d;
        return (img.encodeJpg(small, quality: 74), stamped);
      });
    } catch (_) {
      return null;
    }
  }

  /// [bytes] (any picture) as a PNG [width] px wide.
  static Uint8List? _png(Uint8List bytes, int width) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final small = decoded.width > width ? img.copyResize(decoded, width: width) : decoded;
    return img.encodePng(small, level: 6);
  }

  static void start(ProviderContainer container) {
    if (defaultTargetPlatform != TargetPlatform.iOS && defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    WidgetsBinding.instance.addObserver(_Links(container));
    // Opened from a widget: the link it was opened with.
    final first = routeOf(Uri.tryParse(WidgetsBinding.instance.platformDispatcher.defaultRouteName));
    if (first != null) _request(container, first);

    void soon() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 2), () => unawaited(publish(container)));
    }

    container.read(filmRepositoryProvider).changes.listen((_) => soon());
    container.read(sdCardRepositoryProvider).changes.listen((_) => soon());
    // Party Roll: joining, stepping out, the event's numbers, your shots.
    container.listen(partyProvider, (_, _) => soon());
    container.listen(liveUpdateProvider, (_, _) => unawaited(publish(container)));
    try {
      container.read(partyShotsProvider).changes.listen((_) => soon());
    } catch (_) {}
    Look.notifier.addListener(soon);
    WidgetsBinding.instance.addObserver(_Lifecycle(() => unawaited(publish(container))));
    soon();
  }

  /// A link's route for the camera screen. A Party Roll invite is also kept
  /// at once (PartyNotifier.remember), so it outlives a restart or the tour.
  static void _request(ProviderContainer c, String route) {
    if (route.startsWith('party:')) {
      final code = route.substring(6);
      LaunchTimer.after('invite: link');
      Crumbs.add('invite: link');
      unawaited(c.read(partyProvider.notifier).remember(code));
      // The party asked about now, while the app starts: the join screen
      // opens on the answer instead of waiting for it.
      try {
        unawaited(c.read(partyApiProvider).lookup(code).then<void>((_) {}, onError: (Object _) {}));
      } catch (_) {}
    }
    c.read(pendingRouteProvider.notifier).request(route);
  }

  /// Opened by a widget's camera link: that camera becomes the one the app
  /// opens on, before anything loads (main.dart), so the camera and its 3D
  /// body load once, not the last one first and then this one.
  static void applyLaunchLink(ProviderContainer c, {required bool pro}) {
    if (defaultTargetPlatform != TargetPlatform.iOS && defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    final route = routeOf(Uri.tryParse(WidgetsBinding.instance.platformDispatcher.defaultRouteName));
    if (route == null || !route.startsWith('camera:')) return;
    final spec = CameraCatalog.all.where((s) => s.id == route.substring(7)).firstOrNull;
    if (spec == null) return;
    unawaited(c.read(appModeProvider.notifier).set(spec.mode));
    if (!spec.pro || pro) unawaited(c.read(selectedCameraProvider.notifier).select(spec.mode, spec.id));
  }

  /// A widget's link as a route: `corkboard`, `camera:<id>`, `open`; null
  /// for anything that isn't one of ours.
  @visibleForTesting
  static String? routeOf(Uri? uri) {
    if (uri == null) return null;
    // A Party Roll invite (its web link or ours): the join screen.
    final invite = PartyInvite.codeOf(uri);
    if (invite != null) return 'party:$invite';
    final parts = [
      if (uri.scheme == 'darkroom' && uri.host.isNotEmpty && uri.host != 'open') uri.host,
      ...uri.pathSegments.where((p) => p.isNotEmpty),
    ];
    if (uri.scheme != 'darkroom' && uri.scheme.isNotEmpty) return null;
    if (parts.isEmpty) return uri.scheme == 'darkroom' ? 'open' : null;
    switch (parts.first) {
      case 'corkboard':
        return 'corkboard';
      case 'camera':
        if (parts.length > 1 && CameraCatalog.all.any((c) => c.id == parts[1])) return 'camera:${parts[1]}';
        return 'open';
      case 'partyinfo':
        return parts.length > 1 && parts[1].isNotEmpty ? 'partyinfo:${parts[1]}' : 'open';
      case 'partyphotos':
        return parts.length > 1 && parts[1].isNotEmpty ? 'partyphotos:${parts[1]}' : 'open';
      case 'print' || 'photo':
        return parts.length > 1 && parts[1].isNotEmpty ? '${parts.first}:${parts[1]}' : 'open';
      case 'moderate':
        return 'moderate';
      case 'open':
        return 'open';
    }
    return null;
  }

  /// Sends the widgets what they show now.
  static Future<void> publish(ProviderContainer c) async {
    try {
      final now = DateTime.now();
      final film = c.read(filmRepositoryProvider);
      final sd = c.read(sdCardRepositoryProvider);
      final pending = await film.pendingDevelopment(now);
      final board = await film.developedCount(now);
      // The cameras used most, film and digital together; never a Pro one
      // the phone can't open.
      final counts = <String, int>{};
      for (final repo in [film, sd]) {
        for (final (id, n) in await repo.cameraCounts()) {
          counts[id] = (counts[id] ?? 0) + n;
        }
      }
      final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .map((e) => e.key)
          .where((id) => CameraCatalog.all.any((s) => s.id == id))
          .take(3)
          .toList();
      // The cameras used last (a widget setting picks these instead).
      final lastUsed = <String, int>{};
      for (final repo in [film, sd]) {
        for (final (id, t) in await repo.recentCameras()) {
          if (t > (lastUsed[id] ?? -1)) lastUsed[id] = t;
        }
      }
      final recent = (lastUsed.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .map((e) => e.key)
          .where((id) => CameraCatalog.all.any((s) => s.id == id))
          .take(3)
          .toList();
      // In a Party Roll (the viewfinder shows its chip: in it, stepped out,
      // or not open yet): its numbers instead of the latest print, and its
      // cameras instead of the most-used ones.
      final party =
          c.read(partyShootingProvider) ?? c.read(partyRejoinProvider) ?? c.read(partyUpcomingProvider);
      final partyRolls = party == null
          ? const <String>[]
          : party.knownRolls.where((id) => CameraCatalog.all.any((s) => s.id == id)).take(3).toList();
      Map<String, Object?> cam(String id) => {'id': id, 'name': CameraCatalog.byId(id).name};
      final cameras = [for (final id in top) cam(id)];
      Map<String, Object?>? partyJson;
      if (party != null) {
        var mine = 0;
        // (in it and shooting: its own shots developing replace one's own
        // on the widgets, while it's the one picked and not stepped out of)
        final partyReady = <int>[], partyStarted = <int>[];
        try {
          final shots = c.read(partyShotsProvider);
          mine = await shots.countFor(party.id);
          if (identical(party, c.read(partyShootingProvider))) {
            for (final m in await shots.shotsFor(party.id)) {
              final ready = m.capturedAt.add(CameraCatalog.byId(m.cameraId).developTime);
              if (ready.isAfter(now)) {
                partyReady.add(ready.millisecondsSinceEpoch);
                partyStarted.add(m.capturedAt.millisecondsSinceEpoch);
              }
            }
          }
        } catch (_) {}
        partyJson = {
          'id': party.id,
          'name': party.name,
          'shots': party.shots,
          'label': '${party.shots == 1 ? 'party photo' : 'party photos'}${mine > 0 ? ' · $mine yours' : ''}',
          'mine': mine,
          'inParty': identical(party, c.read(partyShootingProvider)),
          'ready': partyReady,
          'started': partyStarted,
          'cameras': [for (final id in partyRolls) cam(id)],
          'opens': 'Opens ${PartyText.when(party.startsAt, now)}',
          'live': 'Open till ${PartyText.clock(party.endsAt)}',
          'starts': party.startsAt.millisecondsSinceEpoch,
          'ends': party.endsAt.millisecondsSinceEpoch,
        };
      }
      // Pictures only when the set (or the icon, which can change them)
      // changed: they're the costly part.
      final pictured = {...top, ...recent, ...partyRolls};
      final key = '${Look.current.name}:${pictured.join(',')}';
      final images = <String, Uint8List>{};
      if (key != _sentImages) {
        for (final id in pictured) {
          final png = await _thumbnail(CameraCatalog.byId(id).artwork);
          if (png != null) images[id] = png;
        }
      }
      // The latest print, shown while nothing is developing: the newest
      // finished picture now, and the last one still in the developer (the
      // widget shows that one itself once it's out, app closed or not).
      // (the Corkboard's three sample prints were never taken: never shown)
      final latestFilm = await film.latestReady(now);
      final shownFilm = latestFilm == null || SamplePrints.isSample(latestFilm) ? null : latestFilm;
      final shownSd = await sd.latestReady(now);
      final shown = [
        shownFilm,
        shownSd,
      ].nonNulls.fold<MediaItem?>(null, (a, b) => a == null || b.readyAt.isAfter(a.readyAt) ? b : a);
      final upcoming = pending
          .where((m) => m.status == MediaStatus.ready && _pictureOf(m) != null)
          .lastOrNull;
      Map<String, Object?>? printOf(MediaItem? m, {required bool digital}) => m == null
          ? null
          : {
              'id': m.id,
              'digital': digital,
              'at': (digital ? m.capturedAt : m.readyAt).millisecondsSinceEpoch,
              'tilt': digital ? 0 : tiltOf(m.id),
            };
      // A couple of the prints before it, stacked behind it on the widget
      // (only as many as there are: one or two prints, one or two shown).
      final behind = <(MediaItem, bool)>[];
      for (final (repo, digital) in [(film, false), (sd, true)]) {
        for (final m in (await repo.readyItems()).reversed.take(8)) {
          if (m.kind != MediaKind.photo || m.readyAt.isAfter(now) || SamplePrints.isSample(m)) continue;
          if (m.id == shown?.id || m.id == upcoming?.id || _pictureOf(m) == null) continue;
          if (CameraCatalog.isPhotoRoom(m.cameraId)) continue;
          behind.add((m, digital));
        }
      }
      DateTime when((MediaItem, bool) x) => x.$2 ? x.$1.capturedAt : x.$1.readyAt;
      behind.sort((a, b) => when(b).compareTo(when(a)));
      final stack = behind.take(2).toList();
      final printKey = '${shown?.id}:${upcoming?.id}:${stack.map((x) => x.$1.id).join(',')}';
      if (printKey != _sentPrints) {
        for (final (name, m) in [
          ('__latest', shown),
          ('__upcoming', upcoming),
          for (final (i, x) in stack.indexed) ('__stack${i + 1}', x.$1),
        ]) {
          final path = m == null ? null : _pictureOf(m);
          final png = path == null ? null : await _fileThumbnail(path);
          if (png != null) images[name] = png;
        }
      }
      // The photo widget's pool: up to 16 photos, a few of each kind (film,
      // digital, favourites, Party Roll) so every choice has some, picked
      // afresh each day; small JPEGs, only the new ones sent.
      final pool = await _poolOf(c, film, sd, now);
      for (final p in pool) {
        if (_sentPool.contains(p.item.id)) continue;
        final path = _pictureOf(p.item);
        final pic = path == null ? null : await _poolPicture(path);
        if (pic == null) continue;
        images['pool_${p.item.id}'] = pic.$1;
        // (older photos don't say: the camera's setting now is the best guess)
        _stamped[p.item.id] = pic.$2 ?? _stampsNow(c, p.item.cameraId);
      }
      final stats = await _statsOf(c, film, sd, pending, board, party, now);
      final json = jsonEncode({
        'look': Look.current.name,
        'ready': [for (final m in pending) m.readyAt.millisecondsSinceEpoch],
        // (when each went in: the lock screen's ring fills from there)
        'started': [for (final m in pending) m.capturedAt.millisecondsSinceEpoch],
        'board': board,
        'cameras': cameras,
        'recent': [for (final id in recent) cam(id)],
        'latest': printOf(shown, digital: shown != null && identical(shown, shownSd)),
        'upcoming': printOf(upcoming, digital: false),
        'stack': [for (final (m, digital) in stack) printOf(m, digital: digital)],
        'party': partyJson,
        'live': c.read(liveUpdateProvider),
        'stats': stats,
        'pool': [
          for (final p in pool)
            {
              'id': p.item.id,
              'at': p.item.capturedAt.millisecondsSinceEpoch,
              'digital': p.digital,
              'cats': p.cats,
              'camera': CameraCatalog.byId(p.item.cameraId).name,
              if (_stamped[p.item.id] ?? false) 'stamped': true,
            },
        ],
      });
      final ok = await _channel.invokeMethod<bool>('update', {'json': json, 'images': images});
      if (ok == true) {
        _sentImages = key;
        _sentPrints = printKey;
        _sentPool = {for (final p in pool) p.item.id};
      }
    } catch (_) {
      // (no widgets here, or the app is closing)
    }
  }

  /// [asset] as a 200 px PNG for a widget tile (on the CPU too).
  static Future<Uint8List?> _thumbnail(String asset) async {
    try {
      final data = (await rootBundle.load(asset)).buffer.asUint8List();
      return await Isolate.run(() => _png(data, 200));
    } catch (_) {
      return null;
    }
  }
}

/// A widget tapped while the app runs: its link becomes a route (and
/// Flutter's own navigator never sees it).
class _Links with WidgetsBindingObserver {
  _Links(this.container);

  final ProviderContainer container;

  @override
  Future<bool> didPushRouteInformation(RouteInformation info) async {
    // (a deep link with no route of ours, "/" included, just opens the app:
    // handled here so the navigator doesn't push another home screen)
    final route = WidgetBridge.routeOf(info.uri) ?? 'open';
    WidgetBridge._request(container, route);
    return true;
  }
}

class _Lifecycle with WidgetsBindingObserver {
  _Lifecycle(this.onPause);

  final VoidCallback onPause;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) onPause();
  }
}
