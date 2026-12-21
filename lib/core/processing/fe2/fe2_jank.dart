import 'dart:async';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Debug (Film Engine 2 report): screen frames that took too long, by what
/// Film Engine 2 was doing at the time (several shots can overlap, so a
/// frame can count for more than one kind).
class Fe2Jank {
  const Fe2Jank._();

  /// A frame over this on the UI thread (build) or the raster thread is slow.
  static const slowMs = 16;

  static bool _on = false;
  static int _next = 0;
  static final _open = <int, (int, String)>{};
  static final _spans = <(int, int, String)>[];

  /// The engine's frame clock against ours (smallest gap seen).
  static int? _offset;

  /// kind -> (frames, slow, worst build ms, worst raster ms)
  static final _tally = <String, (int, int, int, int)>{};

  static int _now() => DateTime.now().microsecondsSinceEpoch;

  /// Starts a span of [kind]; end it with [end].
  static int start(String kind) {
    if (!_on) {
      _on = true;
      SchedulerBinding.instance.addTimingsCallback(_frames);
    }
    final id = _next++;
    _open[id] = (_now(), kind);
    return id;
  }

  static void end(int id) {
    final o = _open.remove(id);
    if (o == null) return;
    _spans.add((o.$1, _now(), o.$2));
    if (_spans.length > 400) _spans.removeRange(0, 100);
  }

  /// A span of [kind] from now for [d] (the screen right after a shot).
  /// What exactly was running (a GPU step, a read), for the worst frames.
  static final _steps = <(int, int, String)>[];

  /// The worst frames over [_worstMs]: (ms, build or raster, what ran).
  static final _worst = <(int, String, String)>[];
  static const _worstMs = 50;

  /// Times [f] as step [label] (see [_worst]).
  static Future<T> step<T>(String label, FutureOr<T> Function() f) async {
    final a = _now();
    try {
      return await f();
    } finally {
      _steps.add((a, _now(), label));
      if (_steps.length > 600) _steps.removeRange(0, 200);
    }
  }

  /// Marks the next [d] as step [label] (work the GPU does after we ask).
  static void after(String label, Duration d) {
    final a = _now();
    _steps.add((a, a + d.inMicroseconds, label));
  }

  static void lasting(String kind, Duration d) {
    final id = start(kind);
    Timer(d, () => end(id));
  }

  @visibleForTesting
  static void feed(List<FrameTiming> frames) => _frames(frames);

  static void _frames(List<FrameTiming> frames) {
    if (frames.isEmpty) return;
    final now = _now();
    final gap = now - frames.last.timestampInMicroseconds(FramePhase.rasterFinish);
    // (the smallest gap seen, but the phone's frame clock stops while it
    // sleeps and ours doesn't: a gap seconds above the old one means a
    // sleep, so start again from it; batches come about once a second)
    if (_offset == null || gap < _offset! || gap > _offset! + 5000000) _offset = gap;
    final off = _offset!;
    for (final f in frames) {
      final a = f.timestampInMicroseconds(FramePhase.buildStart) + off;
      final b = f.timestampInMicroseconds(FramePhase.rasterFinish) + off;
      final kinds = <String>{
        for (final s in _spans)
          if (s.$1 <= b && s.$2 >= a) s.$3,
        for (final o in _open.values)
          if (o.$1 <= b) o.$2,
      };
      if (kinds.isEmpty) continue;
      final build = f.buildDuration.inMilliseconds, raster = f.rasterDuration.inMilliseconds;
      final slow = build > slowMs || raster > slowMs;
      final ms = build > raster ? build : raster;
      if (ms > _worstMs) {
        final what = {
          for (final s in _steps)
            if (s.$1 <= b && s.$2 >= a) s.$3,
        };
        _worst
          ..add((ms, build > raster ? 'build' : 'raster', what.isEmpty ? kinds.join(', ') : what.join(', ')))
          ..sort((x, y) => y.$1 - x.$1);
        if (_worst.length > 5) _worst.removeLast();
      }
      for (final k in kinds) {
        final (n, s, wb, wr) = _tally[k] ?? (0, 0, 0, 0);
        _tally[k] = (n + 1, s + (slow ? 1 : 0), build > wb ? build : wb, raster > wr ? raster : wr);
      }
    }
  }

  /// One line per kind: slow frames of all, worst build / raster.
  static List<String> report() => [
    if (_tally.isEmpty) 'Slow frames: none counted yet',
    if (_tally.isNotEmpty) 'Slow frames (over $slowMs ms) while:',
    for (final e in _tally.entries)
      '  ${e.key}: ${e.value.$2} of ${e.value.$1}, worst build ${e.value.$3} ms, raster ${e.value.$4} ms',
    if (_worst.isNotEmpty) 'Worst frames, and what ran then:',
    for (final (ms, kind, what) in _worst) '  $ms ms $kind: $what',
  ];

  static void clear() {
    _offset = null;
    _tally.clear();
    _worst.clear();
    // (finished spans too: a late frame mustn't count for one cleared)
    _spans.clear();
    _steps.clear();
  }
}
