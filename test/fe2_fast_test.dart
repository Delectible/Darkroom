import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:darkroom/core/processing/fe2/fe2_cpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// The CPU's fast way (Fe2Fast) against its plain passes (the reference,
/// itself held to the lab by fe2_parity_test), on the lab's fixtures.
void main() {
  final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());
  final cases = jsonDecode(File('test/fixtures/fe2/manifest.json').readAsStringSync()) as List;

  (int worst, double mean, double within1) diff(Uint8List a, Uint8List b) {
    var worst = 0, sum = 0, near = 0;
    for (var i = 0; i < a.length; i++) {
      final d = (a[i] - b[i]).abs();
      if (d > worst) worst = d;
      if (d <= 1) near++;
      sum += d;
    }
    return (worst, sum / a.length, near / a.length);
  }

  for (final c in cases.cast<Map<String, dynamic>>()) {
    test('the fast way matches the plain passes: ${c['name']}', () async {
      final s = c['shot'] as Map<String, dynamic>;
      final shot = Fe2Shot(
        ev: (s['ev'] as num?)?.toDouble(),
        light: s['light'] as String,
        phone: s['phone'] as bool,
        glass: s['glass'] as String?,
        flash: s['flash'] as bool,
      );
      final stock = pack.stocks[c['stock']]!;
      final i = img.decodePng(File('test/fixtures/fe2/${c['name']}_in.png').readAsBytesSync())!;
      final src = i.convert(numChannels: 3).toUint8List();
      final w = i.width, h = i.height, seed = c['seed'] as int, proxy = c['proxy'] as int;
      final (meter, small, _, _) = Fe2Cpu.measure(pack, stock, shot, src, w, h, proxy: proxy, plain: true);
      final want = Fe2Cpu.develop(pack, stock, shot, src, w, h, meter, seed: seed, device: Fe2CpuDevice());

      // the same passes, row by row from tables: a level at most
      final same = Fe2Cpu.develop(pack, stock, shot, src, w, h, meter, seed: seed, coarse: false);
      final (w0, m0, _) = diff(same, want);
      expect(w0, lessThanOrEqualTo(1), reason: 'same passes: worst');
      expect(m0, lessThan(0.02), reason: 'same passes: mean');

      // as the app runs it: its own metering copy, the wide blurs from
      // smaller copies
      final (meter2, small2, _, _) = Fe2Cpu.measure(pack, stock, shot, src, w, h, proxy: proxy);
      final (wm, _, _) = diff(small2, small);
      expect(wm, lessThanOrEqualTo(3), reason: 'metering copy');
      final got = Fe2Cpu.develop(pack, stock, shot, src, w, h, meter2, seed: seed);
      final (w1, m1, n1) = diff(got, want);
      // ignore: avoid_print
      print(
        '${c['name']}: worst $w1, mean ${m1.toStringAsFixed(3)}, within 1: ${(n1 * 100).toStringAsFixed(2)}%',
      );
      expect(n1, greaterThan(0.99), reason: 'within a level');
      expect(m1, lessThan(0.2), reason: 'mean');
      expect(w1, lessThanOrEqualTo(8), reason: 'worst');

      // a small frame (blurs wider than it, shrunk copies a few pixels)
      const tw = 70, th = 50;
      final tiny = Uint8List(tw * th * 3);
      for (var y = 0; y < th; y++) {
        tiny.setRange(y * tw * 3, (y + 1) * tw * 3, src, (y * w + 20) * 3);
      }
      final (tm, _, _, _) = Fe2Cpu.measure(pack, stock, shot, tiny, tw, th, proxy: 16, plain: true);
      final tWant = Fe2Cpu.develop(pack, stock, shot, tiny, tw, th, tm, seed: seed, device: Fe2CpuDevice());
      final tGot = Fe2Cpu.develop(pack, stock, shot, tiny, tw, th, tm, seed: seed, coarse: false);
      expect(diff(tGot, tWant).$1, lessThanOrEqualTo(1), reason: 'small frame');
      expect(diff(Fe2Cpu.develop(pack, stock, shot, tiny, tw, th, tm, seed: seed), tWant).$2, lessThan(0.3));

      // in strips: the very same picture
      final strips = await Fe2Cpu.developBanded(pack, stock, shot, src, w, h, meter2, seed: seed, bands: 2);
      expect(strips, got);
    });
  }
}
