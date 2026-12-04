import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A named piece of the screen the speed test can measure and take away.
///
/// Wraps a part of the UI (the camera's face, the corkboard's frame,
/// Darkroom 98's bezel...). It always times how long painting that part
/// takes on the UI thread (a Stopwatch round the child's paint: cheap), and
/// a speed test plan can hide it by name ("hide": ["camera.face"]): laid
/// out and kept (its state, a camera, carries on) but not drawn. What a
/// part costs the GPU shows as the difference with it hidden.
///
/// Nested probes: a parent's time includes its children's.
class Probe extends SingleChildRenderObjectWidget {
  const Probe(this.name, {super.key, required super.child});

  final String name;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderProbe(name);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderProbe).name = name;
}

/// The probes' switches and timings.
class Probes {
  Probes._();

  /// Names hidden now (a plan's "hide").
  static final hidden = ValueNotifier<Set<String>>(const {});

  /// Every probe painted since the app started, and its paint time so far
  /// (µs, how many paints, the slowest since [resetMax]).
  static final totals = <String, ({int us, int count, int max})>{};

  /// Adds [us] µs of work to [name] (a probe's paint, or a piece of work
  /// timed by hand: the 3D renders' passes).
  static void record(String name, int us) {
    final t = totals[name];
    totals[name] = t == null
        ? (us: us, count: 1, max: us)
        : (us: t.us + us, count: t.count + 1, max: us > t.max ? us : t.max);
  }

  /// A copy of [totals] (to take a step's share: [since]).
  static Map<String, ({int us, int count, int max})> snapshot() => Map.of(totals);

  static void resetMax() {
    for (final e in totals.entries.toList()) {
      totals[e.key] = (us: e.value.us, count: e.value.count, max: 0);
    }
  }

  /// Each probe's paint ms per frame since [before] over [frames] frames,
  /// and its slowest paint (ms), the costliest first.
  static List<({String name, double perFrame, double max, int paints})> since(
    Map<String, ({int us, int count, int max})> before,
    int frames,
  ) {
    final out = <({String name, double perFrame, double max, int paints})>[];
    for (final MapEntry(key: name, value: now) in totals.entries) {
      final was = before[name];
      final us = now.us - (was?.us ?? 0), n = now.count - (was?.count ?? 0);
      if (n <= 0) continue;
      out.add((name: name, perFrame: us / 1000 / (frames <= 0 ? n : frames), max: now.max / 1000, paints: n));
    }
    out.sort((a, b) => b.perFrame.compareTo(a.perFrame));
    return out;
  }

  /// Hides [names] (replacing what was hidden).
  static void hide(Iterable<String> names) {
    final s = names.toSet();
    if (s.length == hidden.value.length && s.containsAll(hidden.value)) return;
    hidden.value = s;
  }
}

class _RenderProbe extends RenderProxyBox {
  _RenderProbe(this._name);

  String _name;
  set name(String v) {
    if (v == _name) return;
    _name = v;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    Probes.hidden.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    Probes.hidden.removeListener(markNeedsPaint);
    super.detach();
  }

  final _clock = Stopwatch();

  @override
  void paint(PaintingContext context, Offset offset) {
    if (Probes.hidden.value.contains(_name)) return;
    _clock
      ..reset()
      ..start();
    super.paint(context, offset);
    _clock.stop();
    Probes.record(_name, _clock.elapsedMicroseconds);
  }
}
