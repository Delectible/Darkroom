// Dev-only: how close the viewfinder's Film Engine 2 look (Fe2Look, a LUT)
// comes to the engine's real render, on sample photos.
//   dart run tool/fe2_look_check.dart photo1.jpg photo2.jpg ...
// env STOCKS (pack ids, default all), GLASS, LIGHT, SHORT (render size, 480),
// OWN=1 (also the LUT metered on each photo itself: what the scene meter
// costs), SHEET=out.jpg (real | viewfinder pairs).
// Prints, per stock: block means (16x16) apart in 8-bit levels: mean and
// 95th percentile, and the average shift per channel (viewfinder - real).
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_look.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/fe2/fe2_program.dart';
import 'package:darkroom/core/processing/film/film_lut.dart';
import 'package:image/image.dart' as img;

void main(List<String> args) {
  final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());
  final env = Platform.environment;
  final stocks = (env['STOCKS']?.split(',') ?? pack.stocks.keys.toList());
  final glass = env['GLASS'];
  final light = env['LIGHT'] ?? 'day';
  final short = int.parse(env['SHORT'] ?? '480');
  final own = env['OWN'] == '1';
  final photos = <(Uint8List, int, int)>[];
  for (final p in args) {
    var s = img.decodeImage(File(p).readAsBytesSync())!;
    s = s.convert(format: img.Format.uint8, numChannels: 3);
    final k = short / math.min(s.width, s.height);
    s = img.copyResize(s, width: (s.width * k).round(), height: (s.height * k).round());
    photos.add((s.getBytes(order: img.ChannelOrder.rgb), s.width, s.height));
  }
  final sheetRows = <img.Image>[];
  for (final id in stocks) {
    final stock = pack.stocks[id]!;
    final shot = Fe2Shot(light: light, glass: glass);
    final strip = Fe2Look.strip(pack, id, glass: glass, light: light);
    final sm = Fe2Look.sceneMeter(pack, stock, shot);
    final diffs = <double>[], ownDiffs = <double>[];
    final shift = [0.0, 0.0, 0.0];
    final refs = <double>[], whites = <double>[];
    var blocks = 0;
    for (final (rgb, w, h) in photos) {
      final (meter, _, _, _) = Fe2Cpu.measure(pack, stock, shot, rgb, w, h);
      refs.add(meter.ref);
      whites.add(meter.white);
      final real = Fe2Cpu.develop(pack, stock, shot, rgb, w, h, meter, seed: 7);
      final view = apply(strip, rgb, w, h, Fe2Look.vignette(stock));
      final (d, s) = compare(real, view, w, h);
      diffs.addAll(d);
      for (var c = 0; c < 3; c++) {
        shift[c] += s[c] * d.length;
      }
      blocks += d.length;
      if (own) {
        final ownStrip = stripWithMeter(pack, id, shot, meter);
        ownDiffs.addAll(compare(real, apply(ownStrip, rgb, w, h, Fe2Look.vignette(stock)), w, h).$1);
      }
      if (env['SHEET'] != null) {
        final a = img.Image.fromBytes(width: w, height: h, bytes: real.buffer, numChannels: 3);
        final b = img.Image.fromBytes(width: w, height: h, bytes: view.buffer, numChannels: 3);
        final row = img.Image(width: w * 2 + 4, height: h);
        img.compositeImage(row, a);
        img.compositeImage(row, b, dstX: w + 4);
        sheetRows.add(img.copyResize(row, width: 640));
      }
    }
    String st(List<double> v) {
      final s = [...v]..sort();
      return 'mean ${(v.reduce((a, b) => a + b) / v.length).toStringAsFixed(1)}, '
          'p95 ${s[(s.length * 0.95).floor()].toStringAsFixed(1)}';
    }

    refs.sort();
    whites.sort();
    print(
      '$id: ${st(diffs)}; shift ${[for (final v in shift) (v / blocks).toStringAsFixed(1)].join('/')}'
      '${own ? '; own meter: ${st(ownDiffs)}' : ''}'
      '; meter ref ${sm.ref.toStringAsFixed(2)} (photos ${refs[refs.length ~/ 2].toStringAsFixed(2)}), '
      'white ${sm.white.toStringAsFixed(3)} (${whites[whites.length ~/ 2].toStringAsFixed(3)})',
    );
  }
  final out = env['SHEET'];
  if (out != null && sheetRows.isNotEmpty) {
    final hh = sheetRows.fold<int>(0, (a, r) => a + r.height + 4);
    final sheet = img.Image(width: 640, height: hh);
    var y = 0;
    for (final r in sheetRows) {
      img.compositeImage(sheet, r, dstY: y);
      y += r.height + 4;
    }
    File(out).writeAsBytesSync(img.encodeJpg(sheet, quality: 88));
  }
}

/// The LUT metered on a given meter (as Fe2Look.strip, for the OWN check).
Uint8List stripWithMeter(Fe2Pack pack, String id, Fe2Shot shot, Fe2Meter meter) {
  const n = Fe2Look.size, w = n * n, h = n;
  final grid = Float32List(w * h * 4);
  for (var g = 0; g < n; g++) {
    for (var b = 0; b < n; b++) {
      for (var r = 0; r < n; r++) {
        final i = (g * w + b * n + r) * 4;
        grid[i] = LutShaper.decode(r / (n - 1));
        grid[i + 1] = LutShaper.decode(g / (n - 1));
        grid[i + 2] = LutShaper.decode(b / (n - 1));
      }
    }
  }
  final dev = Fe2CpuDevice();
  final frame = Fe2Frame(pack, pack.stocks[id]!, shot, w, h);
  final (out, _) = Fe2Program(
    dev,
    frame,
    seed: 0,
    meter: meter,
    grain: false,
    flat: true,
  ).render(dev.linear(grid, w, h), linear: true);
  final rgb = dev.bytes(out);
  final px = Uint8List(w * h * 4);
  for (var i = 0, j = 0; i < rgb.length; i += 3, j += 4) {
    px[j] = rgb[i];
    px[j + 1] = rgb[i + 1];
    px[j + 2] = rgb[i + 2];
  }
  return px;
}

/// The viewfinder's sums (film.frag: sRGB -> linear -> vignette -> shaper
/// -> LUT).
Uint8List apply(Uint8List strip, Uint8List rgb, int iw, int ih, double vig) {
  const n = Fe2Look.size, w = n * n;
  final out = Uint8List(rgb.length);
  double lin(int v) {
    final s = v / 255;
    return s <= 0.04045 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  final linear = [for (var v = 0; v < 256; v++) lin(v)];
  double at(int r, int g, int b, int c) => strip[(g * w + b * n + r) * 4 + c].toDouble();
  double sm(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  for (var p = 0; p < rgb.length; p += 3) {
    final px = (p ~/ 3) % iw, py = (p ~/ 3) ~/ iw;
    final ux = ((px + 0.5) / iw - 0.5) * 2, uy = ((py + 0.5) / ih - 0.5) * 2;
    final rad = math.sqrt(ux * ux + uy * uy) * 0.70710678;
    final v = 1 - vig * sm(0.30, 1.0, rad);
    final r = LutShaper.encode(linear[rgb[p]] * v) * (n - 1);
    final g = LutShaper.encode(linear[rgb[p + 1]] * v) * (n - 1);
    final b = LutShaper.encode(linear[rgb[p + 2]] * v) * (n - 1);
    final r0 = r.floor().clamp(0, n - 2), g0 = g.floor().clamp(0, n - 2), b0 = b.floor().clamp(0, n - 2);
    final fr = r - r0, fg = g - g0, fb = b - b0;
    for (var c = 0; c < 3; c++) {
      var v = 0.0;
      for (var k = 0; k < 8; k++) {
        final dr = k & 1, dg = (k >> 1) & 1, db = (k >> 2) & 1;
        final wgt = (dr == 1 ? fr : 1 - fr) * (dg == 1 ? fg : 1 - fg) * (db == 1 ? fb : 1 - fb);
        v += wgt * at(r0 + dr, g0 + dg, b0 + db, c);
      }
      out[p + c] = v.round().clamp(0, 255);
    }
  }
  return out;
}

/// 16x16 block means apart (sRGB levels, worst channel), and the average
/// shift per channel (b - a).
(List<double>, List<double>) compare(Uint8List a, Uint8List b, int w, int h) {
  const s = 16;
  final out = <double>[];
  final shift = [0.0, 0.0, 0.0];
  for (var by = 0; by + s <= h; by += s) {
    for (var bx = 0; bx + s <= w; bx += s) {
      final m = [0.0, 0.0, 0.0];
      for (var y = by; y < by + s; y++) {
        for (var x = bx; x < bx + s; x++) {
          final p = (y * w + x) * 3;
          for (var c = 0; c < 3; c++) {
            m[c] += b[p + c] - a[p + c].toDouble();
          }
        }
      }
      var worst = 0.0;
      for (var c = 0; c < 3; c++) {
        final v = m[c] / (s * s);
        shift[c] += v;
        worst = math.max(worst, v.abs());
      }
      out.add(worst);
    }
  }
  return (out, [for (final v in shift) v / out.length]);
}
