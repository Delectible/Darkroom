import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_gpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/fe2/fe2_probe.dart';
import 'package:darkroom/core/processing/fe2/fe2_program.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Film Engine 2 on the GPU against the lab's fixtures (and so the CPU
/// engine). Needs real float render targets: run with
///   flutter test --enable-impeller test/fe2_gpu_test.dart
/// (plain flutter test renders 8-bit, so these skip themselves).
void main() {
  final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());
  final cases = jsonDecode(File('test/fixtures/fe2/manifest.json').readAsStringSync()) as List;

  (Uint8List, int, int) png(String path) {
    final i = img.decodePng(File(path).readAsBytesSync())!.convert(numChannels: 3);
    return (i.toUint8List(), i.width, i.height);
  }

  testWidgets('FE2 on the GPU matches the lab', (tester) async {
    await tester.runAsync(() async {
      final dev = await Fe2GpuDevice.create();
      final probe = await Fe2Probe.run(dev);
      if (!probe.ok) {
        markTestSkipped('no float render targets here (${probe.reason}): run with --enable-impeller');
        return;
      }
      for (final c in cases.cast<Map<String, dynamic>>()) {
        final s = c['shot'] as Map<String, dynamic>;
        final shot = Fe2Shot(
          ev: (s['ev'] as num?)?.toDouble(),
          light: s['light'] as String,
          phone: s['phone'] as bool,
          glass: s['glass'] as String?,
          flash: s['flash'] as bool,
        );
        final stock = pack.stocks[c['stock']]!;
        final (src, w, h) = png('test/fixtures/fe2/${c['name']}_in.png');
        final (want, _, _) = png('test/fixtures/fe2/${c['name']}_out.png');
        final (meter, _, _, _) = Fe2Cpu.measure(pack, stock, shot, src, w, h, proxy: c['proxy'] as int);
        final frame = Fe2Frame(pack, stock, shot, w, h);
        final (out, _) = Fe2Program(
          dev,
          frame,
          seed: c['seed'] as int,
          meter: meter,
        ).render(await dev.source(src, w, h));
        final got = await Fe2GpuDevice.bytes(out);
        dev.reset();
        var worst = 0, sum = 0, off = 0;
        for (var i = 0; i < got.length; i++) {
          final d = (got[i] - want[i]).abs();
          if (d > worst) worst = d;
          if (d > 1) off++;
          sum += d;
        }
        final mean = sum / got.length;
        // ignore: avoid_print
        print('GPU ${c['name']}: max $worst, mean ${mean.toStringAsFixed(4)}, >1: $off');
        expect(worst, lessThanOrEqualTo(3), reason: '${c['name']} max difference');
        expect(off / got.length, lessThan(1e-3), reason: '${c['name']} share off by more than 1');
        expect(mean, lessThan(0.05), reason: '${c['name']} mean difference');
      }
      dev.dispose();
    });
  });
}
