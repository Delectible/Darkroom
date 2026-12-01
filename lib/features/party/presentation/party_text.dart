import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show BuildContext, Widget;

import '../../../core/providers.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../domain/party_event.dart';

/// Party Roll's words, the same everywhere (Corkboard panel, event info, the
/// join screen, the chip's sheet; the website uses the same lines).
abstract final class PartyText {
  static String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  /// "142 shots taken so far among 41 people"
  static String shots(PartyEvent e) =>
      '${_n(e.shots, 'photo', 'photos')} ${e.endedAt(DateTime.now()) ? '' : 'so far '}'
      'from ${_n(e.guests, 'person', 'people')}';

  /// "Party is open until 2:00 tonight" (or opens, or ended)
  static String open(PartyEvent e, [DateTime? at]) {
    final now = at ?? DateTime.now();
    if (e.upcomingAt(now)) return 'Party opens ${when(e.startsAt, now)}';
    if (e.liveAt(now)) return 'Party is open until ${when(e.endsAt, now)}';
    return 'Party ended ${when(e.endsAt, now)}';
  }

  /// "Photos will be available tomorrow at 9:00"
  static String available(PartyEvent e, [DateTime? at]) {
    final now = at ?? DateTime.now();
    if (e.reveal == PartyReveal.instant) {
      final mins = developMinutes(e);
      return mins == 0
          ? 'Photos appear as soon as they\'re taken'
          : 'Photos appear about ${_n(mins, 'min', 'mins')} after they\'re taken';
    }
    if (e.revealedAt(now)) return 'The photos are ready';
    return 'Photos will be available ${when(e.revealAt, now)}';
  }

  /// "You've taken 12 shots for the event"
  static String mine(int n) =>
      n == 0 ? "You haven't taken any yet" : "You've taken ${_n(n, 'photo', 'photos')} for the party";

  /// The Corkboard panel's one line: "8 shots, 4 from you · 3 hrs left"
  /// (or "Opens in 2 hrs", "photos tomorrow at 9:00am", "photos ready").
  static String summary(PartyEvent e, int mine, [DateTime? at]) {
    final now = at ?? DateTime.now();
    if (e.upcomingAt(now)) return 'Opens ${_soon(e.startsAt, now)}';
    final shots = '${_n(e.shots, 'photo', 'photos')}${mine > 0 ? ', $mine from you' : ''}';
    if (e.liveAt(now)) return '$shots · ${_left(e.endsAt.difference(now))}';
    if (e.revealedAt(now) || e.reveal == PartyReveal.instant) return '$shots · photos ready';
    return '$shots · photos ${when(e.revealAt, now)}';
  }

  /// "in 40 mins", "in 2 hrs", else [when].
  static String _soon(DateTime t, DateTime now) {
    final d = t.difference(now);
    if (d.inMinutes < 60) return 'in ${_n(d.inMinutes < 1 ? 1 : d.inMinutes, 'min', 'mins')}';
    if (d.inHours < 6) return 'in ${_n(d.inHours, 'hr', 'hrs')}';
    return when(t, now);
  }

  /// "3 hrs left", "40 mins left", "2 days left"
  static String _left(Duration d) {
    if (d.inDays >= 1) return '${_n(d.inDays, 'day', 'days')} left';
    if (d.inHours >= 1) return '${_n(d.inHours, 'hr', 'hrs')} left';
    return '${_n(d.inMinutes < 1 ? 1 : d.inMinutes, 'min', 'mins')} left';
  }

  /// The longest develop time among the event's cameras, in minutes.
  static int developMinutes(PartyEvent e) {
    var m = 0;
    for (final id in e.knownRolls) {
      final d = CameraCatalog.byId(id).developTime.inMinutes;
      if (d > m) m = d;
    }
    return m;
  }

  /// "today at 6:30", "tonight at 11:00", "tomorrow at 9:00", "Sat 6 Dec at 9:00"
  static String when(DateTime t, [DateTime? at]) {
    final now = at ?? DateTime.now();
    final days = DateTime(t.year, t.month, t.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    final hm = clock(t);
    if (days == 0) return '${t.hour >= 18 ? 'tonight' : 'today'} at $hm';
    if (days == 1) return 'tomorrow at $hm';
    if (days == -1) return 'yesterday at $hm';
    const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${wd[t.weekday - 1]} ${t.day} ${mo[t.month - 1]} at $hm';
  }

  static String clock(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${t.minute.toString().padLeft(2, '0')}${t.hour < 12 ? 'am' : 'pm'}';
  }

  /// "5h 29m 12s", "2d 4h"
  static String countdown(Duration d) {
    if (d.isNegative) d = Duration.zero;
    final days = d.inDays, h = d.inHours % 24, m = d.inMinutes % 60, s = d.inSeconds % 60;
    if (days > 0) return '${days}d ${h}h';
    // (seconds only in the last hour: a long wait doesn't need them ticking)
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }
}

/// How many shots this phone took for an event (kept up to date).
final partyMineProvider = StreamProvider.family<int, String>((ref, eventId) async* {
  final shots = ref.watch(partyShotsProvider);
  try {
    yield await shots.countFor(eventId);
  } catch (_) {
    yield 0;
    return;
  }
  await for (final _ in shots.changes) {
    yield await shots.countFor(eventId);
  }
});

/// A clock that ticks once a minute, on the minute: enough for "3 hrs
/// left" and for a screen's state (the screens' seconds are their own
/// [PartyCountdown]s, so a whole screen isn't built again every second).
final partyMinuteProvider = StreamProvider<DateTime>((ref) {
  final out = StreamController<DateTime>();
  Timer? t;
  void next() {
    final now = DateTime.now();
    out.add(now);
    t = Timer(Duration(seconds: 60 - now.second, milliseconds: 20 - now.millisecond), next);
  }

  next();
  ref.onDispose(() {
    t?.cancel();
    unawaited(out.close());
  });
  return out.stream;
});

/// A live countdown to [to] ("5h 29m 12s"): only it ticks every second.
class PartyCountdown extends ConsumerWidget {
  const PartyCountdown({super.key, required this.to, required this.builder});

  final DateTime to;
  final Widget Function(String left) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(partyTickProvider).value ?? DateTime.now();
    return builder(PartyText.countdown(to.difference(now)));
  }
}

/// A clock that ticks every second, for the countdowns.
final partyTickProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 1), (_) => DateTime.now());
});
