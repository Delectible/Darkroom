import 'dart:io';
import 'dart:ui';

import 'package:darkroom/core/processing/fe2/fe2_jank.dart';
import 'package:flutter_test/flutter_test.dart';

/// Debug's slow-frame count: frames go to what Film Engine 2 was doing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FrameTiming frame(int start, int buildMs, int rasterMs) => FrameTiming(
    vsyncStart: start,
    buildStart: start,
    buildFinish: start + buildMs * 1000,
    rasterStart: start + buildMs * 1000,
    rasterFinish: start + (buildMs + rasterMs) * 1000,
    rasterFinishWallTime: start + (buildMs + rasterMs) * 1000,
  );

  test('slow frames are counted by what was running', () {
    Fe2Jank.clear();
    final id = Fe2Jank.start('GPU');
    sleep(const Duration(milliseconds: 100));
    final now = DateTime.now().microsecondsSinceEpoch;
    // (engine clock = ours here: the last frame finished just now)
    Fe2Jank.feed([frame(now - 80000, 4, 30), frame(now - 40000, 5, 5), frame(now - 8000, 2, 2)]);
    Fe2Jank.end(id);
    final r = Fe2Jank.report().join('\n');
    expect(r, contains('GPU: 1 of 3, worst build 5 ms, raster 30 ms'));
    // a frame long before the span counts for nothing
    Fe2Jank.feed([frame(now - 10000000, 40, 40)]);
    expect(Fe2Jank.report().join('\n'), contains('GPU: 1 of 3'));
  });

  test('the worst frames say which step ran', () async {
    Fe2Jank.clear();
    final id = Fe2Jank.start('GPU');
    final t0 = DateTime.now().microsecondsSinceEpoch;
    await Fe2Jank.step('blur 2000x3000', () => Future<void>.delayed(const Duration(milliseconds: 120)));
    final t1 = DateTime.now().microsecondsSinceEpoch;
    sleep(const Duration(milliseconds: 20));
    final now = DateTime.now().microsecondsSinceEpoch;
    Fe2Jank.feed([frame(t0 + 10000, 2, 90), frame(t1 + 5000, 1, 1), frame(now - 1000, 1, 1)]);
    Fe2Jank.end(id);
    final r = Fe2Jank.report().join('\n');
    expect(r, contains('Worst frames, and what ran then:'));
    expect(r, contains('90 ms raster: blur 2000x3000'));
  });
}
