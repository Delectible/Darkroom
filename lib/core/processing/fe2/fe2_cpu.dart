import 'dart:io' show sleep;
import 'dart:math' as math;
import 'dart:typed_data';

import 'fe2_device.dart';
import 'fe2_noise.dart';
import 'fe2_program.dart';

class Fe2CpuImage implements Fe2Image {
  Fe2CpuImage(this.width, this.height, this.data);

  @override
  final int width;
  @override
  final int height;

  /// RGBA floats, row by row.
  Float32List data;
}

/// Film Engine 2 on the CPU: every pass as plain Dart, the same maths as
/// the shaders (shaders/fe2/*.frag). The fallback when the GPU can't, the
/// metering copy, and the reference the GPU is tested against.
class Fe2CpuDevice implements Fe2Device, Fe2Measure, Fe2CpuWays {
  Fe2CpuDevice({this.rest = 0});

  /// Rests this fraction of each pass's time after it (in an isolate), so a
  /// develop while the app is open never pins a core.
  final double rest;

  @override
  bool get coarse => false;

  /// Peak bytes of images alive at once (Development Stats).
  int peakBytes = 0;
  int _bytes = 0;

  Fe2CpuImage _alloc(int w, int h) {
    _bytes += w * h * 16;
    peakBytes = math.max(peakBytes, _bytes);
    return Fe2CpuImage(w, h, Float32List(w * h * 4));
  }

  /// The developed frame's 8-bit sRGB source (RGB bytes).
  Fe2Image source(Uint8List rgb, int width, int height) {
    final img = _alloc(width, height);
    final o = img.data;
    for (var i = 0, j = 0; i < width * height; i++, j += 3) {
      o[i * 4] = rgb[j] / 255;
      o[i * 4 + 1] = rgb[j + 1] / 255;
      o[i * 4 + 2] = rgb[j + 2] / 255;
      o[i * 4 + 3] = 1;
    }
    return img;
  }

  /// A linear-light image (the metering copy).
  Fe2CpuImage linear(Float32List rgba, int width, int height) {
    _bytes += width * height * 16;
    peakBytes = math.max(peakBytes, _bytes);
    return Fe2CpuImage(width, height, rgba);
  }

  Fe2CpuImage? _tile;

  @override
  Fe2Image get tile => _tile ??= Fe2CpuImage(Fe2Noise.tile, Fe2Noise.tile, Fe2Noise.tileData());

  @override
  void free(Fe2Image image) {
    final i = image as Fe2CpuImage;
    if (identical(i, _tile)) return;
    _bytes -= i.width * i.height * 16;
    i.data = Float32List(0);
  }

  /// RGB bytes of an 8-bit result (the scan pass).
  Uint8List bytes(Fe2Image image) {
    final d = (image as Fe2CpuImage).data;
    final n = image.width * image.height;
    final out = Uint8List(n * 3);
    for (var i = 0; i < n; i++) {
      out[i * 3] = (d[i * 4] * 255).round();
      out[i * 3 + 1] = (d[i * 4 + 1] * 255).round();
      out[i * 3 + 2] = (d[i * 4 + 2] * 255).round();
    }
    return out;
  }

  @override
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    final t = rest > 0 ? (Stopwatch()..start()) : null;
    final out = _pass(kernel, inputs, uniforms, width, height);
    if (t != null) sleep(Duration(microseconds: (t.elapsedMicroseconds * rest).round()));
    return out;
  }

  Fe2Image _pass(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    final ins = [for (final i in inputs) i as Fe2CpuImage];
    final out = _alloc(width, height);
    final u = Float64List.fromList(uniforms);
    switch (kernel) {
      case Fe2Kernel.prep:
        _prep(out, ins[0], u);
      case Fe2Kernel.down:
        _down(out, ins[0], u);
      case Fe2Kernel.blur:
        _blur(out, ins[0], u);
      case Fe2Kernel.undo:
        _undo(out, ins, u);
      case Fe2Kernel.light:
        _light(out, ins, u);
      case Fe2Kernel.glow:
        _glow(out, ins, u);
      case Fe2Kernel.soft:
        _soft(out, ins, u);
      case Fe2Kernel.lens:
        _lens(out, ins[0], u);
      case Fe2Kernel.lens2:
        _lens2(out, ins, u);
      case Fe2Kernel.spill:
        _spill(out, ins[0], u);
      case Fe2Kernel.halation:
        _halation(out, ins, u);
      case Fe2Kernel.sharp:
        _sharp(out, ins, u);
      case Fe2Kernel.expose:
        _expose(out, ins[0], u);
      case Fe2Kernel.noise:
        _noise(out, ins[0], u);
      case Fe2Kernel.develop:
        _develop(out, ins, u);
      case Fe2Kernel.view:
        _view(out, ins, u);
      case Fe2Kernel.scan:
        _scan(out, ins, u);
      case Fe2Kernel.peek:
        _peek(out, ins[0], u);
    }
    return out;
  }

  // ------------------------------------------------------------------ helpers

  static const _rec = [0.2126, 0.7152, 0.0722];

  static double _smooth(double v, double lo, double hi) {
    final t = ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static double _srgbToLin(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  static double _sig(double u) => 1 / (1 + math.exp(-u));

  static double _softplus(double u) => u > 0 ? u + math.log(1 + math.exp(-u)) : math.log(1 + math.exp(u));

  /// Bilinear read of a low-res image (factor f) at full-size pixel
  /// centres: per-axis indices and weights (ops.up).
  static (Int32List, Int32List, Float64List) _axis(int n, int f, int ln) {
    final i0 = Int32List(n), i1 = Int32List(n);
    final fr = Float64List(n);
    for (var x = 0; x < n; x++) {
      final u = ((x + 0.5) / f - 0.5).clamp(0.0, (ln - 1).toDouble());
      final x0 = ln > 1 ? math.min(u.floor(), ln - 2) : 0;
      i0[x] = x0;
      i1[x] = math.min(x0 + 1, ln - 1);
      fr[x] = u - x0;
    }
    return (i0, i1, fr);
  }

  /// Reads a low-res image back at full size into a new RGBA buffer.
  static Float32List _up(Fe2CpuImage low, int f, int w, int h) {
    if (f == 1 && low.width == w && low.height == h) return low.data;
    final (x0, x1, fx) = _axis(w, f, low.width);
    final (y0, y1, fy) = _axis(h, f, low.height);
    final s = low.data, lw = low.width;
    final out = Float32List(w * h * 4);
    for (var y = 0; y < h; y++) {
      final ra = y0[y] * lw, rb = y1[y] * lw;
      final wy = fy[y];
      for (var x = 0; x < w; x++) {
        final wx = fx[x];
        final a = (ra + x0[x]) * 4, b = (ra + x1[x]) * 4, c = (rb + x0[x]) * 4, d = (rb + x1[x]) * 4;
        final o = (y * w + x) * 4;
        for (var k = 0; k < 4; k++) {
          final top = s[a + k] * (1 - wx) + s[b + k] * wx;
          final bot = s[c + k] * (1 - wx) + s[d + k] * wx;
          out[o + k] = top * (1 - wy) + bot * wy;
        }
      }
    }
    return out;
  }

  static Float32List _upU(Fe2CpuImage low, Float64List u, int at, int w, int h) =>
      _up(low, u[at].toInt(), w, h);

  // ------------------------------------------------------------------ kernels

  void _peek(Fe2CpuImage out, Fe2CpuImage src, Float64List u) {
    final a = u[0] > 0.5;
    final s = src.data, o = out.data;
    for (var i = 0; i < o.length; i += 4) {
      for (var c = 0; c < 3; c++) {
        o[i + c] = a ? s[i + 3] : s[i + c];
      }
      o[i + 3] = 1;
    }
  }

  void _prep(Fe2CpuImage out, Fe2CpuImage src, Float64List u) {
    final linear = u[0] > 0.5;
    final s = src.data, o = out.data;
    final n = out.width * out.height;
    for (var i = 0; i < n * 4; i += 4) {
      var r = s[i], g = s[i + 1], b = s[i + 2];
      if (!linear) {
        r = _srgbToLin(r);
        g = _srgbToLin(g);
        b = _srgbToLin(b);
      }
      o[i] = r;
      o[i + 1] = g;
      o[i + 2] = b;
      o[i + 3] = _smooth(_rec[0] * r + _rec[1] * g + _rec[2] * b, 0.90, 0.99);
    }
  }

  void _down(Fe2CpuImage out, Fe2CpuImage src, Float64List u) {
    final f = u[0].toInt();
    final sw = src.width, sh = src.height, s = src.data, o = out.data;
    final inv = 1 / (f * f);
    for (var y = 0; y < out.height; y++) {
      for (var x = 0; x < out.width; x++) {
        var r = 0.0, g = 0.0, b = 0.0, a = 0.0;
        for (var j = 0; j < f; j++) {
          final yy = (y * f + j < sh ? y * f + j : sh - 1) * sw;
          for (var i = 0; i < f; i++) {
            final p = (yy + (x * f + i < sw ? x * f + i : sw - 1)) * 4;
            r += s[p];
            g += s[p + 1];
            b += s[p + 2];
            a += s[p + 3];
          }
        }
        final q = (y * out.width + x) * 4;
        o[q] = r * inv;
        o[q + 1] = g * inv;
        o[q + 2] = b * inv;
        o[q + 3] = a * inv;
      }
    }
  }

  void _blur(Fe2CpuImage out, Fe2CpuImage src, Float64List u) {
    final dx = u[0].toInt();
    final r = u[78].toInt();
    // each tap's weight from the middle out (the blur is symmetric: a pair
    // of taps the same distance either side shares one multiply)
    final w0 = Float64List(r + 1), w1 = Float64List(r + 1), w2 = Float64List(r + 1), w3 = Float64List(r + 1);
    for (var i = 0; i <= r; i++) {
      w0[i] = u[2 + i * 4];
      w1[i] = u[3 + i * 4];
      w2[i] = u[4 + i * 4];
      w3[i] = u[5 + i * 4];
    }
    final w = src.width, h = src.height, sd = src.data, o = out.data;
    // a tap's step in floats, and how far along the blur's line a pixel is
    // (taps clamp only within r of an edge)
    final step = dx == 1 ? 4 : w * 4;
    final len = dx == 1 ? w : h;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final at = dx == 1 ? x : y;
        final q = (y * w + x) * 4;
        var a0 = sd[q] * w0[0], a1 = sd[q + 1] * w1[0], a2 = sd[q + 2] * w2[0], a3 = sd[q + 3] * w3[0];
        if (at >= r && at < len - r) {
          var lo = q, hi = q;
          for (var i = 1; i <= r; i++) {
            lo -= step;
            hi += step;
            a0 += (sd[lo] + sd[hi]) * w0[i];
            a1 += (sd[lo + 1] + sd[hi + 1]) * w1[i];
            a2 += (sd[lo + 2] + sd[hi + 2]) * w2[i];
            a3 += (sd[lo + 3] + sd[hi + 3]) * w3[i];
          }
        } else {
          for (var i = 1; i <= r; i++) {
            final tl = at - i < 0 ? 0 : at - i;
            final th = at + i > len - 1 ? len - 1 : at + i;
            final lo = q + (tl - at) * step, hi = q + (th - at) * step;
            a0 += (sd[lo] + sd[hi]) * w0[i];
            a1 += (sd[lo + 1] + sd[hi + 1]) * w1[i];
            a2 += (sd[lo + 2] + sd[hi + 2]) * w2[i];
            a3 += (sd[lo + 3] + sd[hi + 3]) * w3[i];
          }
        }
        o[q] = a0;
        o[q + 1] = a1;
        o[q + 2] = a2;
        o[q + 3] = a3;
      }
    }
  }

  void _undo(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final a = ins[0].data;
    final core = _upU(ins[1], u, 0, w, h);
    final soft = _upU(ins[2], u, 3, w, h);
    final o = out.data;
    for (var i = 0; i < w * h * 4; i += 4) {
      final r = a[i], g = a[i + 1], b = a[i + 2];
      final y = _rec[0] * r + _rec[1] * g + _rec[2] * b;
      final c = _smooth(y, 0.72, 0.98);
      final cl = a[i + 3], co = core[i + 3];
      final gain = 1 + 1.2 * c * c + 5.0 * cl * co * co;
      final sr = soft[i], sg = soft[i + 1], sb = soft[i + 2];
      final mx = math.max(sr, math.max(sg, sb)), mn = math.min(sr, math.min(sg, sb));
      final sat = (mx - mn) / math.max(mx, 1e-4);
      final orr = r * gain * (1 + 0.7 * _smooth(sr, 0.86, 0.99) * _smooth(r, 0.45, 0.8) * sat);
      final og = g * gain * (1 + 0.7 * _smooth(sg, 0.86, 0.99) * _smooth(g, 0.45, 0.8) * sat);
      final ob = b * gain * (1 + 0.7 * _smooth(sb, 0.86, 0.99) * _smooth(b, 0.45, 0.8) * sat);
      o[i] = orr;
      o[i + 1] = og;
      o[i + 2] = ob;
      o[i + 3] = math.log(math.max(_rec[0] * orr + _rec[1] * og + _rec[2] * ob, 1e-4)) / math.ln2;
    }
  }

  /// glass.through: white + one secondary + one primary, each through its pair.
  static void _through(double r, double g, double b, Float64List e, int at, List<double> out) {
    final m = math.min(math.min(r, g), b);
    var orr = m * e[at], og = m * e[at + 1], ob = m * e[at + 2];
    final rmin = r <= g && r <= b;
    final gmin = !rmin && g <= b;
    final bmin = !rmin && !gmin;
    final second = rmin ? math.min(g, b) : (gmin ? math.min(r, b) : math.min(r, g));
    final k = second - m;
    orr += k * (gmin ? e[at + 5] : (bmin ? e[at + 7] : 0));
    og += k * (rmin ? e[at + 3] : (bmin ? e[at + 8] : 0));
    ob += k * (rmin ? e[at + 4] : (gmin ? e[at + 6] : 0));
    final top = math.max(math.max(r, g), b);
    final p = top - second;
    final isR = r >= g && r >= b;
    final isG = !isR && g >= b;
    final isB = !isR && !isG;
    orr += p * (isR ? e[at + 9] : 0);
    og += p * (isG ? e[at + 10] : 0);
    ob += p * (isB ? e[at + 11] : 0);
    out[0] = orr;
    out[1] = og;
    out[2] = ob;
  }

  void _light(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final b = ins[0].data;
    final phone = u[3] > 0.5, ref = u[4];
    final mr = u[5], mg = u[6], mb = u[7];
    final glass = u[8] > 0.5, mono = u[9] > 0.5, vivid = u[10], ir = u[11];
    final edgeFrom = u[12], glowFrom = u[13];
    final base = phone ? _upU(ins[1], u, 0, w, h) : null;
    final o = out.data;
    final t1 = [0.0, 0.0, 0.0], t2 = [0.0, 0.0, 0.0];
    final cy = (h - 1) / 2, cx = (w - 1) / 2;
    final den = cy * cy + cx * cx;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        var k = 1.0;
        if (phone) k = math.pow(2.0, 0.28 * (base![i + 3] - ref)).toDouble();
        final r = b[i] * k * mr, g = b[i + 1] * k * mg, bb = b[i + 2] * k * mb;
        if (!glass) {
          o[i] = r;
          o[i + 1] = g;
          o[i + 2] = bb;
          o[i + 3] = 0;
          continue;
        }
        final rad = math.sqrt(((y - cy) * (y - cy) + (x - cx) * (x - cx)) / den);
        final xm = ((rad - edgeFrom) / (1 - edgeFrom)).clamp(0.0, 1.0);
        final mix = xm * xm * (3 - 2 * xm);
        _through(r, g, bb, u, 14, t1);
        _through(r, g, bb, u, 26, t2);
        var orr = t1[0] * (1 - mix) + t2[0] * mix;
        var og = t1[1] * (1 - mix) + t2[1] * mix;
        var ob = t1[2] * (1 - mix) + t2[2] * mix;
        if (mono && ir > 0) {
          final leaf = math.max(g - math.max(r, bb), 0.0) / (g + 1e-4);
          final add = ir * leaf * g * u[15];
          orr += add;
          og += add;
          ob += add;
        }
        if (!mono && vivid > 0) {
          final yy = _rec[0] * orr + _rec[1] * og + _rec[2] * ob;
          orr = math.max(yy + (orr - yy) * (1 + vivid), 0.0);
          og = math.max(yy + (og - yy) * (1 + vivid), 0.0);
          ob = math.max(yy + (ob - yy) * (1 + vivid), 0.0);
        }
        o[i] = orr;
        o[i + 1] = og;
        o[i + 2] = ob;
        o[i + 3] = math.max(math.max(math.max(r, g), bb) - glowFrom, 0.0);
      }
    }
  }

  void _glow(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final c = ins[0].data, br = _upU(ins[1], u, 0, w, h), o = out.data;
    for (var i = 0; i < w * h * 4; i += 4) {
      final a = br[i + 3];
      o[i] = c[i] + a * u[3];
      o[i + 1] = c[i + 1] + a * u[4];
      o[i + 2] = c[i + 2] + a * u[5];
      o[i + 3] = 0;
    }
  }

  void _soft(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final dd = ins[0].data, s = _upU(ins[1], u, 0, w, h), o = out.data;
    final mg = u[3];
    for (var i = 0; i < w * h * 4; i += 4) {
      for (var k = 0; k < 3; k++) {
        o[i + k] = dd[i + k] + mg * math.max(s[i + k] - dd[i + k], 0.0) + 0.25 * mg * s[i + k];
      }
    }
  }

  /// Bilinear sample of channel k at (x, y), edge clamp (ops.remap).
  static double _sample(Float32List d, int w, int h, double x, double y, int k) {
    x = x.clamp(0.0, (w - 1).toDouble());
    y = y.clamp(0.0, (h - 1).toDouble());
    final x0 = math.min(x.floor(), w - 2), y0 = math.min(y.floor(), h - 2);
    final fx = x - x0, fy = y - y0;
    final p = (y0 * w + x0) * 4 + k;
    final a = d[p] * (1 - fx) + d[p + 4] * fx;
    final b = d[p + w * 4] * (1 - fx) + d[p + w * 4 + 4] * fx;
    return a * (1 - fy) + b * fy;
  }

  void _lens(Fe2CpuImage out, Fe2CpuImage src, Float64List u) {
    final w = out.width, h = out.height;
    final dist = u[0], ca = u[1], vig = u[2];
    final s = src.data, o = out.data;
    final cy = (h - 1) / 2, cx = (w - 1) / 2;
    final den = cy * cy + cx * cx;
    final remap = dist != 0 || ca != 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final r2 = ((y - cy) * (y - cy) + (x - cx) * (x - cx)) / den;
        final v = math.pow(2.0, -vig * r2).toDouble();
        for (var c = 0; c < 3; c++) {
          double val;
          if (remap) {
            final k = (1 + dist * r2) / (1 + dist) + (c == 0 ? ca : (c == 2 ? -ca : 0.0));
            val = _sample(s, w, h, cx + (x - cx) * k, cy + (y - cy) * k, c);
          } else {
            val = s[i + c];
          }
          o[i + c] = val * v;
        }
      }
    }
  }

  void _lens2(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final f = ins[0].data;
    final glow = u[3], glare = u[4], mult = u[8];
    final gl = glow > 0 ? _upU(ins[1], u, 0, w, h) : null;
    final o = out.data;
    for (var i = 0; i < w * h * 4; i += 4) {
      for (var k = 0; k < 3; k++) {
        final v = f[i + k] + (gl == null ? 0 : glow * gl[i + k]);
        o[i + k] = (v * (1 - glare) + glare * u[5 + k]) * mult;
      }
    }
  }

  void _spill(Fe2CpuImage out, Fe2CpuImage a, Float64List u) {
    final d = a.data, o = out.data;
    final all = u[0];
    for (var i = 0; i < d.length; i += 4) {
      final m = all + (1 - all) * _smooth(math.max(d[i], math.max(d[i + 1], d[i + 2])), u[1], u[2]);
      o[i] = d[i] * m;
      o[i + 1] = d[i + 1] * m;
      o[i + 2] = d[i + 2] * m;
    }
  }

  void _halation(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final g = ins[0].data;
    final h1 = _upU(ins[1], u, 0, w, h), h2 = _upU(ins[2], u, 3, w, h), h3 = _upU(ins[3], u, 6, w, h);
    final o = out.data;
    for (var i = 0; i < w * h * 4; i += 4) {
      for (var k = 0; k < 3; k++) {
        o[i + k] = g[i + k] + (h1[i + k] + 0.5 * h2[i + k] + 0.25 * h3[i + k]) / 1.75 * u[9 + k];
      }
    }
  }

  void _sharp(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final c1 = ins[0].data, c2 = ins[1].data, e1 = ins[2].data, e2 = ins[3].data;
    final edge = u[0] > 0.5;
    final o = out.data;
    final cy = (h - 1) / 2, cx = (w - 1) / 2;
    final den = cy * cy + cx * cx;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final e = edge ? (((y - cy) * (y - cy) + (x - cx) * (x - cx)) / den).clamp(0.0, 1.0) : 0.0;
        for (var k = 0; k < 3; k++) {
          final c = 0.38 * c1[i + k] + 0.62 * c2[i + k];
          o[i + k] = edge ? c * (1 - e) + (0.38 * e1[i + k] + 0.62 * e2[i + k]) * e : c;
        }
      }
    }
  }

  void _expose(Fe2CpuImage out, Fe2CpuImage src, Float64List u) {
    final s = src.data, o = out.data;
    final mono = u[0] > 0.5;
    final ii = u[13], t = u[14], w0 = u[15];
    final x = Float64List(3), y = Float64List(3);
    for (var i = 0; i < out.width * out.height * 4; i += 4) {
      final r = s[i], g = s[i + 1], b = s[i + 2];
      if (mono) {
        var e = u[1] * r + u[2] * g + u[3] * b;
        e = 0.5 * (e + math.sqrt(e * e + 1e-6));
        final v = math.log(math.max(e, 1e-6) / 0.18) / math.ln10;
        o[i] = v;
        o[i + 1] = v;
        o[i + 2] = v;
        continue;
      }
      for (var c = 0; c < 3; c++) {
        var e = u[4 + c * 3] * r + u[5 + c * 3] * g + u[6 + c * 3] * b;
        e = 0.5 * (e + math.sqrt(e * e + 1e-6));
        x[c] = math.log(math.max(e, 1e-6) / 0.18) / math.ln10;
      }
      if (ii != 0) {
        final n = math.max(math.min(x[0], x[1]), math.min(math.max(x[0], x[1]), x[2]));
        final wv = _sig((n - t - 0.9) / 0.35) / w0;
        for (var c = 0; c < 3; c++) {
          y[c] = n + (1 + ii * wv) * (x[c] - n);
        }
        for (var c = 0; c < 3; c++) {
          var acc = 0.0;
          for (var j = 0; j < 3; j++) {
            final gap = y[j] - y[c];
            if (gap > 0) acc += gap * u[16 + c * 3 + j];
          }
          x[c] = y[c] - wv * acc;
        }
      }
      o[i] = x[0];
      o[i + 1] = x[1];
      o[i + 2] = x[2];
    }
  }

  void _noise(Fe2CpuImage out, Fe2CpuImage tile, Float64List u) {
    final ox = u[0].toInt(), oy = u[1].toInt();
    final rho = u[2], mono = u[3] > 0.5;
    final a = math.sqrt(rho), b = math.sqrt(1 - rho);
    final t = tile.data, o = out.data;
    const m = Fe2Noise.tile - 1;
    for (var y = 0; y < out.height; y++) {
      final row = ((y + oy) & m) * Fe2Noise.tile;
      for (var x = 0; x < out.width; x++) {
        final p = (row + ((x + ox) & m)) * 4;
        final q = (y * out.width + x) * 4;
        final s = t[p];
        if (mono) {
          o[q] = s;
          o[q + 1] = s;
          o[q + 2] = s;
        } else {
          o[q] = a * s + b * t[p + 1];
          o[q + 1] = a * s + b * t[p + 2];
          o[q + 2] = a * s + b * t[p + 3];
        }
        o[q + 3] = s;
      }
    }
  }

  /// A grain field: the noise pass and its Gaussian (Fe2Program's
  /// noise, then gauss) in one, from a copy of the noise tile blurred once
  /// per size (around the tile's wrap, cached per isolate), read at the
  /// field's offset. The blur and the shared/own mix are both linear, so
  /// this is the same field, but a 1024 x 1024 blur instead of a full-size
  /// one; only the outermost few pixels differ (no clamping at the frame's
  /// edge). The GPU keeps the two passes.
  @override
  Fe2Image grainField(int ox, int oy, double rho, bool mono, double size, int width, int height) {
    final bt = blurredTile(size);
    final out = _alloc(width, height);
    final a = math.sqrt(rho), b = math.sqrt(1 - rho);
    final o = out.data;
    const m = Fe2Noise.tile - 1;
    for (var y = 0; y < height; y++) {
      final row = ((y + oy) & m) * Fe2Noise.tile;
      for (var x = 0; x < width; x++) {
        final p = (row + ((x + ox) & m)) * 4;
        final q = (y * width + x) * 4;
        final s = bt[p];
        if (mono) {
          o[q] = s;
          o[q + 1] = s;
          o[q + 2] = s;
        } else {
          o[q] = a * s + b * bt[p + 1];
          o[q + 1] = a * s + b * bt[p + 2];
          o[q + 2] = a * s + b * bt[p + 3];
        }
        o[q + 3] = s;
      }
    }
    return out;
  }

  static final _blurredTiles = <int, Float32List>{};

  /// The noise tile under a Gaussian of [size] px (cached per isolate).
  static Float32List blurredTile(double size) =>
      _blurredTiles[(size * 1e4).round()] ??= _blurTile(size, (3 * size).ceil());

  static Float32List _blurTile(double size, int r) {
    final u = Fe2Program.blurUniforms(1, 0, [size, size, size, size], r);
    final wt = Float64List(r + 1);
    for (var i = 0; i <= r; i++) {
      wt[i] = u[2 + i * 4];
    }
    const n = Fe2Noise.tile, m = n - 1;
    final src = Fe2Noise.tileData();
    final mid = Float32List(n * n * 4), out = Float32List(n * n * 4);
    for (var pass = 0; pass < 2; pass++) {
      final from = pass == 0 ? src : mid, to = pass == 0 ? mid : out;
      for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
          final q = (y * n + x) * 4;
          var a0 = from[q] * wt[0],
              a1 = from[q + 1] * wt[0],
              a2 = from[q + 2] * wt[0],
              a3 = from[q + 3] * wt[0];
          for (var i = 1; i <= r; i++) {
            final int lo, hi;
            if (pass == 0) {
              lo = (y * n + ((x - i) & m)) * 4;
              hi = (y * n + ((x + i) & m)) * 4;
            } else {
              lo = (((y - i) & m) * n + x) * 4;
              hi = (((y + i) & m) * n + x) * 4;
            }
            final wi = wt[i];
            a0 += (from[lo] + from[hi]) * wi;
            a1 += (from[lo + 1] + from[hi + 1]) * wi;
            a2 += (from[lo + 2] + from[hi + 2]) * wi;
            a3 += (from[lo + 3] + from[hi + 3]) * wi;
          }
          to[q] = a0;
          to[q + 1] = a1;
          to[q + 2] = a2;
          to[q + 3] = a3;
        }
      }
    }
    return out;
  }

  void _develop(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final x = ins[0].data, nf = ins[1].data, ns = ins[2].data;
    final rev = u[0] > 0.5, mono = u[1] > 0.5;
    final wt = u[17], ws = u[18];
    final grain = u[19] > 0.5;
    final fastUntil = u[29], clump = u[30], invF = u[31], invS = u[32], mottle = u[33];
    final cn = 1 / math.sqrt(1 + 2 * clump * clump);
    final mot = mottle > 0 ? _upU(ins[3], u, 34, w, h) : null;
    final invM = u[37];
    final o = out.data;
    final n = mono ? 1 : 3;
    for (var i = 0; i < w * h * 4; i += 4) {
      for (var c = 0; c < n; c++) {
        final xv = x[i + c];
        final gm = u[2 + c], toe = u[5 + c], sh = u[8 + c], dmin = u[11 + c], dmax = u[14 + c];
        final rise = wt * _softplus((xv - toe) / wt) - ws * _softplus((xv - sh) / ws);
        var d = rev ? math.max(dmax - gm * rise, dmin) : dmin + gm * rise;
        if (grain) {
          final uu = xv - toe;
          var pf = _sig((uu - 0.1) / 0.25);
          var ps = _sig((uu - fastUntil - 0.6) / 0.35);
          var lift = 1.0;
          if (rev) {
            pf = 1 - pf;
            ps = 1 - ps;
          } else {
            final l = 1 + 2.5 * _sig((0.85 - uu) / 0.22) * _sig((uu - 0.3) / 0.12);
            lift = l * l;
          }
          final gf = pf * (1 - 0.9 * pf) * lift, gs = ps * (1 - 0.9 * ps);
          final zf = nf[i + c] * invF;
          var zs = ns[i + c] * invS;
          if (clump > 0) zs = (zs + clump * (zs * zs - 1)) * cn;
          d += u[20 + c] * (math.sqrt(u[23 + c] * gf) * zf + math.sqrt(u[26 + c] * gs) * zs);
        }
        if (mot != null) d += mottle * mot[i] * invM;
        o[i + c] = d;
      }
      if (mono) {
        o[i + 1] = o[i];
        o[i + 2] = o[i];
      }
    }
  }

  void _view(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final dn = ins[0].data, db = ins[1].data, o = out.data;
    final adj = u[0], neg = u[1] > 0.5, mono = u[2] > 0.5;
    final wt = u[15], ws = u[16];
    final dv = Float64List(3);
    final n = mono ? 1 : 3;
    for (var i = 0; i < out.width * out.height * 4; i += 4) {
      for (var c = 0; c < n; c++) {
        final d = dn[i + c] + adj * (dn[i + c] - db[i + c]);
        if (neg) {
          final xp = -(d - u[3 + c]) - u[9 + c];
          dv[c] = u[6 + c] * (wt * _softplus(xp / wt) - ws * _softplus((xp - u[12 + c]) / ws));
        } else {
          dv[c] = d - u[17 + c] - u[20];
        }
      }
      if (mono) {
        o[i] = dv[0] + u[30];
        o[i + 1] = dv[0] + u[31];
        o[i + 2] = dv[0] + u[32];
      } else {
        for (var c = 0; c < 3; c++) {
          o[i + c] = u[21 + c * 3] * dv[0] + u[22 + c * 3] * dv[1] + u[23 + c * 3] * dv[2] + u[30 + c];
        }
      }
    }
  }

  /// The scanner's linear light before its white lift and black floor.
  static double _scanned(Float32List v1, Float32List v2, int i, double k, double lb) {
    final d = v1[i] + k * (v1[i] - v2[i]);
    final l = math.pow(10.0, -d).toDouble();
    return math.max((l - lb) / (1 - lb), 0.0);
  }

  void _scan(Fe2CpuImage out, List<Fe2CpuImage> ins, Float64List u) {
    final w = out.width, h = out.height;
    final v1 = ins[0].data, v2 = ins[1].data, t = ins[2].data;
    final k = u[0], gain = u[4], sb = u[5], tone = u[6] > 0.5;
    final ox = u[13].toInt(), oy = u[14].toInt();
    final o = out.data;
    const m = Fe2Noise.tile - 1;
    final lin = Float64List(3);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        for (var c = 0; c < 3; c++) {
          lin[c] = sb + (1 - sb) * (_scanned(v1, v2, i + c, k, u[1 + c]) * gain);
        }
        if (tone) {
          final yy = _rec[0] * lin[0] + _rec[1] * lin[1] + _rec[2] * lin[2];
          final wv = math.sqrt(yy.clamp(0.0, 1.0));
          final col = [for (var c = 0; c < 3; c++) u[7 + c] * (1 - wv) + u[10 + c] * wv];
          final cy = _rec[0] * col[0] + _rec[1] * col[1] + _rec[2] * col[2];
          for (var c = 0; c < 3; c++) {
            lin[c] = yy * col[c] / cy;
          }
        }
        final p = ((((y + oy) & m) * Fe2Noise.tile) + ((x + ox) & m)) * 4;
        for (var c = 0; c < 3; c++) {
          final v = lin[c].clamp(0.0, 1.0);
          final s = v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
          final z = t[p + c] * 64.0;
          final q = ((s * 255 + (z - z.floorToDouble())).floorToDouble()).clamp(0.0, 255.0);
          o[i + c] = q / 255;
        }
        o[i + 3] = 1;
      }
    }
  }

  // ------------------------------------------------------------------ meter

  @override
  double median(Fe2Image low, int f, int width, int height) {
    final up = _up(low as Fe2CpuImage, f, width, height);
    final v = Float64List(width * height);
    for (var i = 0; i < v.length; i++) {
      v[i] = up[i * 4 + 3];
    }
    return _percentile(v, 50);
  }

  @override
  List<double> mean(Fe2Image img, Fe2Image? glowLow, int f, double glow) {
    final im = img as Fe2CpuImage;
    final gl = glowLow == null ? null : _up(glowLow as Fe2CpuImage, f, im.width, im.height);
    final s = [0.0, 0.0, 0.0];
    final n = im.width * im.height;
    for (var i = 0; i < n * 4; i += 4) {
      for (var k = 0; k < 3; k++) {
        // (float32, as the lab sums the float32 image)
        s[k] += _f32(im.data[i + k] + (gl == null ? 0.0 : _f32(glow * gl[i + k])));
      }
    }
    return [for (final v in s) v / n];
  }

  static final _f = Float32List(1);
  static double _f32(double v) => (_f..[0] = v)[0];

  @override
  double white(Fe2Image v1, Fe2Image v2, double sharpen, List<double> lb) {
    final a = (v1 as Fe2CpuImage).data, b = (v2 as Fe2CpuImage).data;
    final n = v1.width * v1.height;
    final y = Float64List(n);
    for (var i = 0; i < n; i++) {
      var s = 0.0;
      for (var c = 0; c < 3; c++) {
        s += _rec[c] * _f32(_scanned(a, b, i * 4 + c, sharpen, lb[c]));
      }
      y[i] = s;
    }
    return _percentile(y, 99.5);
  }

  /// numpy's default (linear) percentile.
  static double _percentile(Float64List v, double q) {
    final s = Float64List.fromList(v)..sort();
    final pos = q / 100 * (s.length - 1);
    final lo = pos.floor();
    final hi = math.min(lo + 1, s.length - 1);
    return s[lo] + (s[hi] - s[lo]) * (pos - lo);
  }
}
