// Dev-only: Film Engine 2 CPU speed and match bench.
//   dart run tool/fe2_bench.dart ref  out_dir photo.jpg [photo2.jpg ...]
//   dart run tool/fe2_bench.dart cmp  out_dir photo.jpg [photo2.jpg ...]
// ref writes each case's print (raw RGB) to out_dir; cmp renders them again
// with the engine as it is now and says how far each is from its ref, how
// long it took and where the time went. env CASES=a,b picks cases, TIMES=1
// prints the per-pass times.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math' as math;

import 'package:darkroom/core/processing/fe2/fe2_cpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_device.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:image/image.dart' as img;

class Timed extends Fe2CpuDevice {
  final ms = <String, double>{};
  final n = <String, int>{};
  @override
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    final t = Stopwatch()..start();
    final out = super.run(kernel, inputs, uniforms, width, height);
    final key = '${kernel.name}${width * height > 1000000 ? '' : ' (low)'}';
    ms[key] = (ms[key] ?? 0) + t.elapsedMicroseconds / 1000;
    n[key] = (n[key] ?? 0) + 1;
    return out;
  }
}

const cases = <String, (String, Fe2Shot)>{
  'soft': ('soft400', Fe2Shot(ev: 12, light: 'day')),
  'sunny': ('sunny100', Fe2Shot(ev: 13, light: 'shade')),
  'summer_flash': ('summer200', Fe2Shot(ev: 5, light: 'tungsten', flash: true)),
  'neon': ('neon800t', Fe2Shot(ev: 6, light: 'tungsten')),
  'postcard': ('postcard50', Fe2Shot(ev: 9, light: 'mixed')),
  'noir': ('noir400', Fe2Shot(ev: 11, light: 'day')),
  'instant': ('instant', Fe2Shot(ev: 8, light: 'mixed')),
  'snapshot': ('snapshot27', Fe2Shot(ev: 9, light: 'day')),
  'soft_honey': ('soft400', Fe2Shot(ev: 12, light: 'day', glass: 'honey')),
  'noir_rose': ('noir400', Fe2Shot(ev: 12, light: 'day', glass: 'rose')),
  'instant_lagoon': ('instant', Fe2Shot(ev: 10, light: 'day', glass: 'lagoon', comp: 1)),
  'snapshot_dark': ('snapshot27', Fe2Shot(ev: 5, light: 'tungsten')),
};

Future<void> main(List<String> args) async {
  final mode = args[0], dir = Directory(args[1])..createSync(recursive: true);
  final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());
  final pick = Platform.environment['CASES']?.split(',');
  final times = Platform.environment['TIMES'] == '1';
  var worstIn = 100.0, totalMs = 0, count = 0;
  for (var pi = 2; pi < args.length; pi++) {
    final src = img
        .decodeImage(File(args[pi]).readAsBytesSync())!
        .convert(format: img.Format.uint8, numChannels: 3);
    for (final e in cases.entries) {
      if (pick != null && !pick.contains(e.key)) continue;
      final stock = pack.stocks[e.value.$1]!;
      final k = stock.scanPx / math.min(src.width, src.height);
      final s = img.copyResize(
        src,
        width: (src.width * k).round(),
        height: (src.height * k).round(),
        interpolation: img.Interpolation.cubic,
      );
      final w = s.width, h = s.height;
      final rgb = s.getBytes(order: img.ChannelOrder.rgb);
      final shot = e.value.$2;
      final tm = Stopwatch()..start();
      final (meter, _, _, _) = Fe2Cpu.measure(
        pack,
        stock,
        shot,
        rgb,
        w,
        h,
        plain:
            mode == 'ref' || Platform.environment['PLAIN'] == '1' || Platform.environment['METER'] == 'plain',
      );
      final mMs = tm.elapsedMilliseconds;
      final dev = Timed();
      final plain = mode == 'ref' || Platform.environment['PLAIN'] == '1';
      final prof = times && !plain ? <String, int>{} : null;
      final t = Stopwatch()..start();
      final bands = int.parse(Platform.environment['BANDS'] ?? '1');
      final out = bands > 1 && !plain
          ? await Fe2Cpu.developBanded(
              pack,
              stock,
              shot,
              rgb,
              w,
              h,
              meter,
              seed: 7 + pi,
              bands: bands,
              peak: (b) => dev.peakBytes = b,
            )
          : Fe2Cpu.develop(
              pack,
              stock,
              shot,
              rgb,
              w,
              h,
              meter,
              seed: 7 + pi,
              device: plain ? dev : null,
              peak: (b) => dev.peakBytes = b,
              profile: prof,
            );
      final ms = t.elapsedMilliseconds;
      final f = File('${dir.path}/${pi}_${e.key}.rgb');
      if (mode == 'ref') {
        f.writeAsBytesSync(out);
        print('${e.key} ${w}x$h: $ms ms (meter $mMs)');
      } else {
        final ref = f.readAsBytesSync();
        var sum = 0.0, worst = 0, within1 = 0, within2 = 0;
        for (var i = 0; i < out.length; i++) {
          final d = (out[i] - ref[i]).abs();
          sum += d;
          if (d > worst) worst = d;
          if (d <= 1) within1++;
          if (d <= 2) within2++;
        }
        // interior only (not the outer 16 px)
        var worstMid = 0;
        for (var y = 16; y < h - 16; y++) {
          for (var x = 16; x < w - 16; x++) {
            for (var c = 0; c < 3; c++) {
              final i = (y * w + x) * 3 + c;
              final d = (out[i] - ref[i]).abs();
              if (d > worstMid) worstMid = d;
            }
          }
        }
        final p1 = 100 * within1 / out.length;
        worstIn = math.min(worstIn, p1);
        totalMs += ms;
        count++;
        print(
          '${e.key.padRight(15)} ${w}x$h: ${ms.toString().padLeft(5)} ms (meter $mMs), '
          'peak ${dev.peakBytes >> 20} MB; mean ${(sum / out.length).toStringAsFixed(3)}, '
          'worst $worst (inside $worstMid), within 1: ${p1.toStringAsFixed(2)}%, '
          'within 2: ${(100 * within2 / out.length).toStringAsFixed(2)}%',
        );
        if (Platform.environment['PNG'] == '1') {
          File('${dir.path}/${pi}_${e.key}.png').writeAsBytesSync(
            img.encodePng(img.Image.fromBytes(width: w, height: h, bytes: out.buffer, numChannels: 3)),
          );
        }
      }
      if (prof != null) {
        final keys = prof.keys.toList()..sort((a, b) => prof[b]!.compareTo(prof[a]!));
        print('   ${keys.map((k) => '$k ${prof[k]! ~/ 1000}').join(', ')}');
      } else if (times) {
        final keys = dev.ms.keys.toList()..sort((a, b) => dev.ms[b]!.compareTo(dev.ms[a]!));
        print('   ${keys.map((k) => '$k x${dev.n[k]} ${dev.ms[k]!.round()}').join(', ')}');
      }
    }
  }
  if (mode != 'ref') print('all: $totalMs ms over $count; least within-1: ${worstIn.toStringAsFixed(2)}%');
}
