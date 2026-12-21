import 'dart:math' as math;
import 'dart:typed_data';

import '../film/film_lut.dart';
import 'fe2_cpu.dart';
import 'fe2_cpu_engine.dart';
import 'fe2_math.dart';
import 'fe2_pack.dart';
import 'fe2_program.dart';

/// Film Engine 2's look for the live viewfinder (2.6.8): the engine's own
/// chain, run on every entry of shaders/film.frag's 3D LUT as if the whole
/// frame were that colour (Fe2Program.flat), so the viewfinder shows the
/// print's colour and tone, the Colour filter glass and the light's cast
/// included. What a LUT can't hold stays the viewfinder's own: grain,
/// halation around highlights, the vignette (film.frag, as before).
///
/// The meter: the engine meters each shot (Fe2Meter). The viewfinder is
/// metered for a typical scene ([scene], tuned so its meter sits at the
/// middle of the owner's 20 sample photos'), exposed as the camera means
/// (no EV), like the old engine's viewfinder.
class Fe2Look {
  const Fe2Look._();

  static const size = FilmLut.defaultSize;

  /// The LUT as film.frag's RGBA strip ((size*size) x size, blue slices
  /// side by side; FilmLut.toRgbaStrip's layout).
  static Uint8List strip(Fe2Pack pack, String stockId, {String? glass, String light = 'day'}) {
    final stock = pack.stocks[stockId]!;
    final shot = Fe2Shot(light: light, glass: glass);
    final meter = sceneMeter(pack, stock, shot);
    const n = size, w = n * n, h = n;
    final grid = Float32List(w * h * 4);
    for (var g = 0; g < n; g++) {
      for (var b = 0; b < n; b++) {
        for (var r = 0; r < n; r++) {
          final i = (g * w + b * n + r) * 4;
          grid[i] = LutShaper.decode(r / (n - 1));
          grid[i + 1] = LutShaper.decode(g / (n - 1));
          grid[i + 2] = LutShaper.decode(b / (n - 1));
          grid[i + 3] = 1;
        }
      }
    }
    final dev = Fe2CpuDevice();
    final frame = Fe2Frame(pack, stock, shot, w, h);
    final prog = Fe2Program(dev, frame, seed: 0, meter: meter, grain: false, flat: true);
    final (out, _) = prog.render(dev.linear(grid, w, h), linear: true);
    final rgb = dev.bytes(out);
    final px = Uint8List(w * h * 4);
    for (var i = 0, j = 0; i < rgb.length; i += 3, j += 4) {
      px[j] = rgb[i];
      px[j + 1] = rgb[i + 1];
      px[j + 2] = rgb[i + 2];
      px[j + 3] = 255;
    }
    return px;
  }

  /// The meter of [scene] through [stock] (for [shot]'s light and glass).
  static Fe2Meter sceneMeter(Fe2Pack pack, Fe2Stock stock, Fe2Shot shot) {
    final (rgb, w, h) = scene();
    return Fe2Cpu.measure(pack, stock, shot, rgb, w, h).$1;
  }

  /// film.frag's vignette (uVignette) for [stock]'s camera: the engine
  /// darkens the corners by 2^-vignette (Fe2Kernel.lens); the viewfinder's
  /// own vignette shape, matched at the corners.
  static double vignette(Fe2Stock stock) => 1 - math.pow(2.0, -stock.camera.vignette).toDouble();

  /// Width and height of [scene].
  static const sceneW = 96, sceneH = 64;

  /// A typical scene for the meter (8-bit sRGB): light spread like a photo's
  /// (log-even from deep shadow to near white, a little more in the
  /// shadows and mid-tones), in large flat patches so the meter's blurs
  /// see areas, not stripes, mildly coloured so the glass and the light's
  /// cast meter as they would on a real frame.
  static (Uint8List, int, int) scene() {
    const w = sceneW, h = sceneH, cells = 8;
    final out = Uint8List(w * h * 3);
    final cw = w ~/ cells * 1, ch = h ~/ cells * 1;
    const tints = [
      [1.0, 1.0, 1.0],
      [1.05, 1.0, 0.9],
      [0.92, 1.0, 1.08],
      [1.0, 1.04, 0.94],
    ];
    for (var cy = 0; cy < cells; cy++) {
      for (var cx = 0; cx < cells; cx++) {
        final k = cy * cells + cx;
        // a scrambled order, so bright and dark patches mix
        final q = ((k * 37) % (cells * cells) + 0.5) / (cells * cells);
        final lin = sceneLow * math.pow(sceneHigh / sceneLow, math.pow(q, sceneBias)).toDouble();
        final t = tints[k % tints.length];
        for (var y = cy * ch; y < (cy + 1) * ch; y++) {
          for (var x = cx * cw; x < (cx + 1) * cw; x++) {
            final p = (y * w + x) * 3;
            for (var c = 0; c < 3; c++) {
              final v = (lin * t[c]).clamp(0.0, 1.0);
              final s = v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
              out[p + c] = (s * 255).round().clamp(0, 255);
            }
          }
        }
      }
    }
    return (out, w, h);
  }

  /// The scene's darkest and brightest patches (linear) and the spread
  /// between (over 1: more of it in the darks).
  static const sceneLow = 0.02, sceneHigh = 0.81, sceneBias = 0.8;
}
