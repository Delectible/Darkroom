// Dev-only: N Film Engine 2 CPU prints at once in isolates (as the app
// runs them), timing each and the main isolate's worst stall (a 4 ms timer:
// what the screen would feel).
//   dart run tool/fe2_load_check.dart photo.jpg [N]
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:darkroom/core/processing/fe2/fe2_cpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:image/image.dart' as img;

Future<void> main(List<String> args) async {
  final text = File('assets/film_engine/fe2.json').readAsStringSync();
  final n = args.length > 1 ? int.parse(args[1]) : 1;
  var s = img.decodeImage(File(args[0]).readAsBytesSync())!.convert(format: img.Format.uint8, numChannels: 3);
  final k = 2000 / math.min(s.width, s.height);
  s = img.copyResize(s, width: (s.width * k).round(), height: (s.height * k).round());
  final rgb = s.getBytes(order: img.ChannelOrder.rgb);
  final w = s.width, h = s.height;
  var worst = 0, last = DateTime.now().microsecondsSinceEpoch;
  final tick = Timer.periodic(const Duration(milliseconds: 4), (_) {
    final now = DateTime.now().microsecondsSinceEpoch;
    worst = math.max(worst, now - last);
    last = now;
  });
  final t0 = DateTime.now();
  final stocks = ['soft400', 'summer200', 'neon800t', 'sunny100'];
  final times = await Future.wait([
    for (var i = 0; i < n; i++)
      Isolate.run(() {
        final t = DateTime.now();
        final pack = Fe2Pack.parse(text);
        final st = pack.stocks[stocks[i % 4]]!;
        const shot = Fe2Shot(ev: 12, light: 'day');
        final (meter, _, _, _) = Fe2Cpu.measure(pack, st, shot, rgb, w, h);
        Fe2Cpu.develop(pack, st, shot, Uint8List.fromList(rgb), w, h, meter, seed: 7, device: Fe2CpuDevice());
        return DateTime.now().difference(t).inMilliseconds;
      }),
  ]);
  tick.cancel();
  print(
    '$n at once, ${w}x$h: each ${times.join(', ')} ms; all ${DateTime.now().difference(t0).inMilliseconds} ms; '
    'main isolate worst stall ${worst ~/ 1000} ms',
  );
}
