// Dev-only: Film Engine 2 prints of one photo for grain checks, at the
// app's real print size (each stock's scan_px on the short side).
//   dart run tool/fe2_grain_sheet.dart photo.jpg out_dir
// env STOCKS (pack ids, default all), SCALES (grain multipliers, default
// 1,0.5,0.3), EV, LIGHT (default day), CROP (100% crop size, 560).
// Writes <stock>_full.jpg (the print at grain 1) and <stock>_crops.jpg (the
// same 100% centre crop at each scale, side by side, labelled).
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:image/image.dart' as img;

void main(List<String> args) {
  final env = Platform.environment;
  final text = File('assets/film_engine/fe2.json').readAsStringSync();
  // SIZES: columns of grain size multipliers (on grain_um) instead of scales
  final sizes = env['SIZES']?.split(',').map(double.parse).toList();
  Fe2Pack packFor(double size) {
    if (size == 1) return Fe2Pack.parse(text);
    final j = jsonDecode(text) as Map<String, dynamic>;
    for (final st in (j['stocks'] as Map).values) {
      st['grain_um'] = [for (final u in st['grain_um'] as List) (u as num) * size];
    }
    return Fe2Pack.parse(jsonEncode(j));
  }

  final pack = packFor(1);
  final stocks = env['STOCKS']?.split(',') ?? pack.stocks.keys.toList();
  final scales = sizes != null
      ? [for (final _ in sizes) 1.0]
      : (env['SCALES'] ?? '1,0.5,0.3').split(',').map(double.parse).toList();
  final ev = env['EV'] == null ? null : double.parse(env['EV']!);
  final light = env['LIGHT'] ?? 'day';
  final cropSize = int.parse(env['CROP'] ?? '560');
  final out = Directory(args[1])..createSync(recursive: true);
  final src = img
      .decodeImage(File(args[0]).readAsBytesSync())!
      .convert(format: img.Format.uint8, numChannels: 3);
  for (final id in stocks) {
    final stock = pack.stocks[id]!;
    final k = stock.scanPx / math.min(src.width, src.height);
    final s = img.copyResize(
      src,
      width: (src.width * k).round(),
      height: (src.height * k).round(),
      interpolation: img.Interpolation.cubic,
    );
    final w = s.width, h = s.height;
    final rgb = s.getBytes(order: img.ChannelOrder.rgb);
    final shot = Fe2Shot(ev: ev, light: light);
    final (meter, _, _, _) = Fe2Cpu.measure(pack, stock, shot, rgb, w, h);
    final cx = (w - cropSize) ~/ 2, cy = (h - cropSize) ~/ 2;
    final row = img.Image(width: scales.length * (cropSize + 8) - 8, height: cropSize + 28);
    img.fill(row, color: img.ColorRgb8(20, 20, 20));
    for (var i = 0; i < scales.length; i++) {
      final t = DateTime.now();
      final pk = packFor(sizes?[i] ?? 1);
      final o = Fe2Cpu.develop(pk, pk.stocks[id]!, shot, rgb, w, h, meter, seed: 7, grainScale: scales[i]);
      final im = img.Image.fromBytes(width: w, height: h, bytes: o.buffer, numChannels: 3);
      if (i == 0) {
        final png = env['PNG'] == '1';
        File('${out.path}/${id}_full.${png ? 'png' : 'jpg'}')
            .writeAsBytesSync(png ? img.encodePng(im) : img.encodeJpg(im, quality: 92));
      }
      final c = img.copyCrop(im, x: cx, y: cy, width: cropSize, height: cropSize);
      img.compositeImage(row, c, dstX: i * (cropSize + 8), dstY: 28);
      img.drawString(
        row,
        sizes == null ? '${stock.name}  grain x${scales[i]}' : '${stock.name}  size x${sizes[i]}',
        font: img.arial24,
        x: i * (cropSize + 8) + 4,
        y: 2,
        color: img.ColorRgb8(240, 240, 240),
      );
      print('$id x${scales[i]}: ${w}x$h in ${DateTime.now().difference(t).inMilliseconds} ms');
    }
    File('${out.path}/${id}_crops.jpg').writeAsBytesSync(img.encodeJpg(row, quality: 92));
  }
}
