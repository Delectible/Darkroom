import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:darkroom/core/processing/fe2/fe2_cpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Film Engine 2's CPU engine against the lab, pixel for pixel, on the
/// fixtures tool/film_lab/fixtures.py renders (synthetic scenes).
void main() {
  final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());
  final cases = jsonDecode(File('test/fixtures/fe2/manifest.json').readAsStringSync()) as List;

  (Uint8List, int, int) png(String path) {
    final i = img.decodePng(File(path).readAsBytesSync())!.convert(numChannels: 3);
    return (i.toUint8List(), i.width, i.height);
  }

  for (final c in cases.cast<Map<String, dynamic>>()) {
    test('CPU engine matches the lab: ${c['name']}', () {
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
      final (meter, _, _, _) = Fe2Cpu.measure(
        pack,
        stock,
        shot,
        src,
        w,
        h,
        proxy: c['proxy'] as int,
        plain: true,
      );
      final m = c['meter'] as Map<String, dynamic>;
      expect(meter.ref, closeTo((m['ref'] as num).toDouble(), 2e-4), reason: 'ref');
      for (var k = 0; k < 3; k++) {
        expect(meter.mean[k], closeTo(((m['mean'] as List)[k] as num).toDouble(), 1e-4), reason: 'mean');
      }
      expect(meter.white, closeTo((m['white'] as num).toDouble(), 2e-4), reason: 'white');
      final got = Fe2Cpu.develop(
        pack,
        stock,
        shot,
        src,
        w,
        h,
        meter,
        seed: c['seed'] as int,
        device: Fe2CpuDevice(),
      );
      var worst = 0, sum = 0, off = 0;
      for (var i = 0; i < got.length; i++) {
        final d = (got[i] - want[i]).abs();
        if (d > worst) worst = d;
        if (d > 1) off++;
        sum += d;
      }
      final mean = sum / got.length;
      // ignore: avoid_print
      print('${c['name']}: max $worst, mean ${mean.toStringAsFixed(4)}, >1: $off');
      expect(worst, lessThanOrEqualTo(2), reason: 'max difference');
      expect(off / got.length, lessThan(1e-4), reason: 'share off by 2');
      expect(mean, lessThan(0.05), reason: 'mean difference');
    });
  }
}
