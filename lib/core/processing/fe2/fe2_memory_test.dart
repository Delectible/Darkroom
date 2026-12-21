import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';

import 'fe2_gpu.dart';
import 'fe2_jank.dart';

/// Debug > Film Engine 2 > Memory Test: which GPU step holds the screen.
///
/// Build 314: freeing one 2000x3000 float picture (or reading the final one
/// back) came with 550-720 ms screen frames on the Pixel, one per frame or
/// all at once alike. This makes, reads and frees pictures of each size and
/// kind on their own, screen frames between, and reports the worst frame
/// during each step.
class Fe2MemoryTest {
  const Fe2MemoryTest._();

  static Future<void> _frames(int n) async {
    for (var i = 0; i < n; i++) {
      await Future.any([
        SchedulerBinding.instance.endOfFrame,
        Future<void>.delayed(const Duration(milliseconds: 40)),
      ]);
    }
  }

  static ui.Image _make(int w, int h, bool float) {
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawRect(
      ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()
        ..shader = ui.Gradient.linear(ui.Offset.zero, ui.Offset(w.toDouble(), h.toDouble()), const [
          ui.Color(0xFF203040),
          ui.Color(0xFFE0C0A0),
        ]),
    );
    final pic = rec.endRecording();
    final img = pic.toImageSync(
      w,
      h,
      targetFormat: float ? ui.TargetPixelFormat.rgbaFloat32 : ui.TargetPixelFormat.dontCare,
    );
    pic.dispose();
    return img;
  }

  /// Runs the steps (a minute or so); [progress] gets each step's name.
  /// Clears the slow-frame counts first: copy the report before.
  static Future<String> run(void Function(String) progress) async {
    Fe2Jank.clear();
    final kinds = <String>[];
    Future<void> step(String name, Future<void> Function() f) async {
      progress(name);
      kinds.add(name);
      final id = Fe2Jank.start(name);
      try {
        await f();
        await _frames(6);
      } finally {
        Fe2Jank.end(id);
      }
      await _frames(12);
    }

    final cases = [
      (2000, 3000, true, '6 MP float'),
      (2000, 3000, false, '6 MP 8-bit'),
      (1000, 1500, true, '1.5 MP float'),
    ];
    for (final (w, h, float, label) in cases) {
      for (var rep = 1; rep <= 3; rep++) {
        late ui.Image img;
        await step('make $label #$rep', () async {
          img = _make(w, h, float);
          await Fe2GpuDevice.finish(img);
        });
        await step('read $label #$rep', () async {
          await img.toByteData(
            format: float ? ui.ImageByteFormat.rawExtendedRgba128 : ui.ImageByteFormat.rawRgba,
          );
        });
        await step('free $label #$rep', () async => img.dispose());
      }
    }
    // freed a while after its last use (the GPU long done with it)
    final late = _make(2000, 3000, true);
    await Fe2GpuDevice.finish(late);
    await Future<void>.delayed(const Duration(seconds: 3));
    await step('free 6 MP float, 3 s after', () async => late.dispose());
    // three at once, as a shot's end did before
    final three = [for (var i = 0; i < 3; i++) _make(2000, 3000, true)];
    for (final i in three) {
      await Fe2GpuDevice.finish(i);
    }
    await _frames(12);
    await step('free three 6 MP float at once', () async {
      for (final i in three) {
        i.dispose();
      }
    });
    // (the engine hands over frame timings about once a second: wait for
    // the last steps' frames, or they show as "no frames")
    progress('collecting the last frames');
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    final report = Fe2Jank.report();
    final lines = [
      for (final k in kinds) report.firstWhere((l) => l.startsWith('  $k:'), orElse: () => '  $k: no frames'),
    ];
    return [
      'Memory Test: the worst screen frame during each step (each made, read',
      'and freed on its own, screen frames between)',
      ...lines,
    ].join('\n');
  }
}
