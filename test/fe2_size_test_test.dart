import 'dart:async';
import 'dart:io';

import 'package:darkroom/core/processing/fe2/fe2_probe.dart';
import 'package:darkroom/core/processing/fe2/fe2_gpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_size_test.dart';
import 'package:flutter_test/flutter_test.dart';

/// Debug > Film Engine 2 > GPU Size Test, where the GPU matches: every size
/// passes and every pass reads back level with the CPU (Impeller only).
void main() {
  testWidgets('the GPU size test finds nothing on a good GPU', (tester) async {
    await tester.runAsync(() async {
      final probe = await Fe2Probe.run(await Fe2GpuDevice.create());
      if (!probe.ok) {
        if (Platform.environment['FE2_GPU_REQUIRED'] != null) fail('no float render targets');
        markTestSkipped('no float render targets here: run with --enable-impeller');
        return;
      }
      final json = File('assets/film_engine/fe2.json').readAsStringSync();
      // (a callback holding something that can't go to an isolate, like the
      // Debug window's: the test must never send it along)
      final unsendable = Completer<void>();
      var said = 0;
      final r = await Fe2SizeTest.run(
        json,
        (_) {
          said++;
          if (said < 0) unsendable.complete();
        },
        only: const [(96, 128), (300, 400)],
        passes: true,
      );
      // ignore: avoid_print
      print(r);
      expect(r, isNot(contains('WRONG')));
      expect(r, isNot(contains('not read')));
      expect(r, contains('No pass off by over 5%.'));
    });
  });
}
