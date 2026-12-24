import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/camera/application/camera_ui_state.dart' show PrefKeys;

/// A shot in the lab's line, for guessing when it's done.
class PaceJob {
  PaceJob(this.key, this.due, {this.units = 1});

  /// Whose pace it goes at: the camera's id (stills), or `<id>:clip`.
  final String key;

  /// When its film timer ends.
  final DateTime due;

  /// How much of it there is: 1 for a still, the seconds of a clip.
  final double units;

  /// When its work began (null: waiting).
  DateTime? started;

  /// Its first half (reading the photo, Fe2Ahead) is done at capture, one
  /// photo at a time, and isn't finished yet; and when that began.
  bool ahead = false;
  DateTime? aheadStarted;

  /// When it was shot and when we guessed it would be done, for the Film
  /// Engine 2 numbers (how good are the guesses on this phone?).
  final DateTime queued = DateTime.now();
  DateTime? guess;
}

/// How long this phone takes per shot of each film, from the last few, and
/// from that when the darkroom's line will be empty.
class DevelopPace {
  const DevelopPace._();

  static SharedPreferencesWithCache? prefs;
  static const keep = 5;
  static Map<String, List<int>>? _ms;

  static Map<String, List<int>> get _all => _ms ??= _load();

  static Map<String, List<int>> _load() {
    try {
      final s = prefs?.getString(PrefKeys.developPace);
      if (s == null) return {};
      return (jsonDecode(s) as Map).map((k, v) => MapEntry(k as String, (v as List).cast<int>().toList()));
    } catch (_) {
      return {};
    }
  }

  /// [job] is done.
  static void add(PaceJob job, DateTime finished) {
    final t = job.started;
    if (t == null || job.units <= 0) return;
    final list = _all.putIfAbsent(job.key, () => [])..add(finished.difference(t).inMilliseconds ~/ job.units);
    if (list.length > keep) list.removeAt(0);
    try {
      unawaited(prefs?.setString(PrefKeys.developPace, jsonEncode(_all)));
    } catch (_) {
      // only a guess is lost
    }
  }

  /// [job]'s first half took from [PaceJob.aheadStarted] to [finished].
  static void addAhead(PaceJob job, DateTime finished) =>
      add(PaceJob('${job.key}$_front', job.due)..started = job.aheadStarted, finished);

  static const _front = ':front';

  static void clear() => _ms = {};

  /// How long [job]'s first half takes; 0 with nothing to go by.
  static double _aheadMs(PaceJob job) {
    final own = _all['${job.key}$_front'];
    if (own != null && own.isNotEmpty) return _middle(own).toDouble();
    final others = [
      for (final e in _all.entries)
        if (e.key.endsWith(_front)) ...e.value,
    ];
    return others.isEmpty ? 0 : _middle(others).toDouble();
  }

  /// The middle one of the last few (the app frozen mid-print makes one
  /// huge); a film without any goes by the other films' stills, a clip
  /// only by clips of its own camera.
  static double? msFor(PaceJob job) {
    final own = _all[job.key];
    if (own != null && own.isNotEmpty) return _middle(own) * job.units;
    if (job.key.endsWith(':clip')) return null;
    final others = [
      for (final e in _all.entries)
        if (!e.key.endsWith(':clip') && !e.key.endsWith(_front)) ...e.value,
    ];
    return others.isEmpty ? null : _middle(others).toDouble();
  }

  static int _middle(List<int> v) => ([...v]..sort())[v.length ~/ 2];

  /// When each of [jobs] should be out: the first halves one at a time in
  /// the order shot, then [slots] prints at once, the one due soonest next. Null if one of them has nothing to go by.
  static List<DateTime>? finishes(List<PaceJob> jobs, {required int slots, required DateTime now}) {
    final out = <PaceJob, DateTime>{};
    final lanes = <DateTime>[];
    final waiting = <PaceJob>[];
    for (final j in jobs) {
      final ms = msFor(j);
      if (ms == null) return null;
      final s = j.started;
      if (s == null) {
        waiting.add(j);
        continue;
      }
      // (past its usual time: soon)
      final end = s.add(Duration(milliseconds: ms.round()));
      final soon = now.add(Duration(milliseconds: ms ~/ 10));
      lanes.add(out[j] = end.isAfter(soon) ? end : soon);
    }
    while (lanes.length < math.max(1, slots)) {
      lanes.add(now);
    }
    final front = waiting.where((j) => j.ahead).toList()
      ..sort((a, b) => (a.aheadStarted ?? a.queued).compareTo(b.aheadStarted ?? b.queued));
    final read = <PaceJob, DateTime>{};
    var free = now;
    for (final j in front) {
      final ms = _aheadMs(j);
      final from = j.aheadStarted ?? free;
      final end = from.add(Duration(milliseconds: ms.round()));
      final soon = now.add(Duration(milliseconds: ms ~/ 10));
      free = read[j] = end.isAfter(soon) ? end : soon;
    }
    waiting.sort((a, b) => a.due.compareTo(b.due));
    for (final j in waiting) {
      lanes.sort();
      final ready = read[j];
      final from = ready != null && ready.isAfter(lanes[0]) ? ready : lanes[0];
      out[j] = lanes[0] = from.add(Duration(milliseconds: msFor(j)!.round()));
    }
    return [for (final j in jobs) out[j]!.isAfter(j.due) ? out[j]! : j.due];
  }

  /// "about 2 minutes", rounded up; null when it's only seconds.
  static String? words(Duration left) {
    final s = left.inSeconds;
    if (s < 8) return null;
    if (s <= 50) return 'under a minute';
    final m = (s / 60).ceil();
    if (s <= 70) return 'about a minute';
    if (m < 55) return 'about $m minutes';
    final h = (m / 60).round();
    return h <= 1 ? 'about an hour' : 'about $h hours';
  }
}
