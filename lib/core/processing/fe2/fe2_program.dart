import 'dart:math' as math;

import 'fe2_device.dart';
import 'fe2_math.dart';
import 'fe2_noise.dart';

/// The whole-frame numbers, worked out on the CPU from the metering copy's
/// own passes (Fe2CpuDevice implements it).
abstract class Fe2Measure {
  /// Median of a low-res image's alpha read back at every full-size pixel.
  double median(Fe2Image low, int f, int width, int height);

  /// Mean light of [img] + [glow] x the low-res [glowLow] (rgb).
  List<double> mean(Fe2Image img, Fe2Image? glowLow, int f, double glow);

  /// 99.5th percentile of the scanner's luminance before its white lift.
  double white(Fe2Image v1, Fe2Image v2, double sharpen, List<double> lb);
}

/// What a CPU device does its own way.
abstract class Fe2CpuWays {
  /// A grain field (the noise pass and its Gaussian) in one go, from a
  /// copy of the noise tile blurred once per size.
  Fe2Image grainField(int ox, int oy, double rho, bool mono, double size, int width, int height);

  /// The wide blurs (glows, halation, undo_phone's) from a smaller copy
  /// than the lab's rule (Fe2Program.factor) asks for.
  bool get coarse;
}

/// Film Engine 2's chain, written once for both devices (the lab's
/// engine.chain, pass by pass). [meter] null: this is the metering copy and
/// [measure] works the numbers out as it goes.
class Fe2Program {
  Fe2Program(
    this.d,
    this.f, {
    required this.seed,
    this.meter,
    this.measure,
    this.grain = true,
    this.flat = false,
  }) : assert(meter != null || measure != null),
       assert(!flat || (meter != null && !grain));

  final Fe2Device d;
  final Fe2Frame f;
  final int seed;
  final Fe2Meter? meter;
  final Fe2Measure? measure;
  final bool grain;

  /// Each pixel as if the whole frame were that colour (the viewfinder's
  /// LUT, Fe2Look): no blur (a blur of a flat field is the field), the
  /// frame's middle (no lens shape, vignette or glass rim), no grain.
  final bool flat;

  late final int w = f.width, h = f.height;

  late final bool _coarse = () {
    final Object dv = d;
    return dv is Fe2CpuWays && dv.coarse;
  }();

  /// Shrink factor for a blur of [sigma] px (ops.factor).
  static int factor(double sigma) {
    var k = 1;
    while (sigma / (2 * k) >= 3 && k < 16) {
      k *= 2;
    }
    return k;
  }

  Fe2Image _run(Fe2Kernel k, List<Fe2Image> inputs, List<double> u, int width, int height) {
    assert(u.length + 2 == k.floats, '${k.name}: ${u.length + 2} != ${k.floats}');
    return d.run(k, inputs, u, width, height);
  }

  /// The blur pass's uniforms: direction, then each tap's weight (taps 0 to
  /// 18 from the middle; four channels each, normalised; a sigma under 0.25
  /// leaves its channel alone), then the radius [r]. Worked out once here,
  /// not per pixel on the GPU (an exp per tap per pixel made the full-size
  /// blurs the slowest passes, 50-105 ms each on the Pixel, 2.6.6).
  static List<double> blurUniforms(double dx, double dy, List<double> sigma, int r) {
    final w = List<double>.filled(maxTaps * 4, 0);
    for (var k = 0; k < 4; k++) {
      final s = sigma[k];
      if (s < 0.25) {
        w[k] = 1;
        continue;
      }
      final g = [for (var i = 0; i <= r; i++) math.exp(-i * i / (2 * s * s))];
      var sum = g[0];
      for (var i = 1; i <= r; i++) {
        sum += 2 * g[i];
      }
      for (var i = 0; i <= r; i++) {
        w[i * 4 + k] = g[i] / sum;
      }
    }
    return [dx, dy, ...w, r.toDouble()];
  }

  /// Taps on each side of the middle a blur may have, plus the middle.
  static const maxTaps = 19;

  /// Separable Gaussian, one sigma per channel (all share the radius).
  Fe2Image gauss(Fe2Image img, List<double> sigma) {
    if (flat) return img;
    final top = sigma.reduce(math.max);
    if (top < 0.25) return img;
    final r = (3 * top).ceil();
    final hp = _run(Fe2Kernel.blur, [img], blurUniforms(1, 0, sigma, r), img.width, img.height);
    final vp = _run(Fe2Kernel.blur, [hp], blurUniforms(0, 1, sigma, r), img.width, img.height);
    d.free(hp);
    return vp;
  }

  /// The engine's blur (ops.blur), left at low resolution: the blurred
  /// image and its shrink factor (consumers read it back bilinearly).
  (Fe2Image, int) wide(Fe2Image img, double sigma) {
    if (sigma < 0.25 || flat) return (img, 1);
    var k = factor(sigma);
    var s = sigma / k;
    if (_coarse) {
      // the fast CPU device: half the lab's size again where the blur
      // stays 1.5 px or more there, its width less what the shrink (a
      // box) and the read back (a tent) add themselves
      k = 1;
      while (sigma / (2 * k) >= 1.5 && k < 16) {
        k *= 2;
      }
      s = k == 1 ? sigma : math.sqrt(sigma * sigma - (k * k - 1) / 12 - k * k / 6) / k;
    }
    var low = img;
    if (k > 1) {
      low = _run(
        Fe2Kernel.down,
        [img],
        [k.toDouble(), img.width.toDouble(), img.height.toDouble()],
        (img.width + k - 1) ~/ k,
        (img.height + k - 1) ~/ k,
      );
    }
    final out = gauss(low, [s, s, s, s]);
    if (!identical(low, img) && !identical(out, low)) d.free(low);
    return (out, k);
  }

  void _free(Fe2Image? img, [List<Fe2Image?> keep = const []]) {
    if (img == null) return;
    for (final k in keep) {
      if (identical(k, img)) return;
    }
    d.free(img);
  }

  List<double> _low(Fe2Image low, int k) => [k.toDouble(), low.width.toDouble(), low.height.toDouble()];

  /// Runs the chain on [src] (8-bit, or linear for the metering copy).
  /// Returns the final 8-bit picture and the meter it used.
  (Fe2Image, Fe2Meter) render(Fe2Image src, {bool linear = false}) {
    final st = f.stock, cam = st.camera, pack = f.pack, short = f.short;
    final g = f.glassTable;
    var ref = meter?.ref ?? 0.0;
    var mean = meter?.mean ?? const [0.0, 0.0, 0.0];

    // undo_phone
    final a = _run(Fe2Kernel.prep, [src], [linear ? 1 : 0], w, h);
    final (core, kc) = wide(a, short * 0.004);
    final (soft, ks) = wide(a, short * 0.012);
    final b = _run(Fe2Kernel.undo, [a, core, soft], [..._low(core, kc), ..._low(soft, ks)], w, h);
    _free(core, [a]);
    _free(soft, [a]);
    _free(a);
    var base = b;
    var kb = 1;
    if (f.shot.phone) {
      (base, kb) = wide(b, short * 0.04);
      if (meter == null) ref = measure!.median(base, kb, w, h);
    }

    // light cast, the glass
    final c = _run(
      Fe2Kernel.light,
      [b, base],
      [
        ..._low(base, kb),
        f.shot.phone ? 1 : 0,
        ref,
        ...f.castMult,
        g == null ? 0 : 1,
        st.isMono ? 1 : 0,
        g?.vivid ?? 0,
        g?.monoIr ?? 0,
        pack.glass.edgeFrom,
        pack.glass.glowFrom,
        for (var i = 0; i < 12; i++) g == null ? 1 : math.exp(g.mid[i]),
        for (var i = 0; i < 12; i++) g == null ? 1 : math.exp((flat ? g.mid : g.rim)[i]),
      ],
      w,
      h,
    );
    _free(base, [b]);
    _free(b);
    var e = c;
    if (g != null) {
      final (bright, kg) = wide(c, pack.glass.glowSize * short);
      final dd = _run(
        Fe2Kernel.glow,
        [c, bright],
        [..._low(bright, kg), for (var i = 0; i < 3; i++) pack.glass.glow * g.glowTint[i]],
        w,
        h,
      );
      _free(bright, [c]);
      _free(c);
      e = dd;
      if (st.isMono && g.monoGlow > 0) {
        final (sl, km) = wide(dd, 0.015 * short);
        e = _run(Fe2Kernel.soft, [dd, sl], [..._low(sl, km), g.monoGlow], w, h);
        _free(sl, [dd]);
        _free(dd);
      }
    }

    // lens
    final lf = _run(
      Fe2Kernel.lens,
      [e],
      flat ? [0, 0, 0] : [cam.distortion, cam.lateralCa, cam.vignette],
      w,
      h,
    );
    _free(e);
    Fe2Image? glowL;
    var kgl = 1;
    if (cam.glow > 0) (glowL, kgl) = wide(lf, cam.glowMm * f.pxMm);
    if (meter == null) mean = measure!.mean(lf, glowL, kgl, cam.glow);
    final lg = _run(
      Fe2Kernel.lens2,
      [lf, glowL ?? lf],
      [
        ...(glowL == null ? [1.0, w.toDouble(), h.toDouble()] : _low(glowL, kgl)),
        cam.glow,
        cam.glare,
        ...mean,
        f.exposureMult,
      ],
      w,
      h,
    );
    _free(glowL, [lf]);
    _free(lf);

    // halation
    var hh = lg;
    final hal = st.isMono ? [st.halation[0], st.halation[0], st.halation[0]] : st.halation;
    if (hal.any((v) => v != 0)) {
      final s = st.halationUm / 1000 * f.pxMm;
      final src = st.halationAll < 1
          ? _run(Fe2Kernel.spill, [lg], [st.halationAll, ...st.halationFrom], w, h)
          : lg;
      final (h1, k1) = wide(src, st.halationReach[0] * s);
      final (h2, k2) = wide(src, st.halationReach[1] * s);
      final (h3, k3) = wide(src, st.halationReach[2] * s);
      if (![h1, h2, h3].any((x) => identical(x, src))) _free(src, [lg]);
      hh = _run(
        Fe2Kernel.halation,
        [lg, h1, h2, h3],
        [..._low(h1, k1), ..._low(h2, k2), ..._low(h3, k3), ...hal],
        w,
        h,
      );
      for (final x in {h1, h2, h3}) {
        _free(x, [lg]);
      }
      _free(lg);
    }

    // sharpness
    List<List<double>> sig(double lensF50) {
      final s1 = <double>[], s2 = <double>[];
      for (var ch = 0; ch < 3; ch++) {
        final fFilm = st.f50[math.min(ch, st.f50.length - 1)];
        final fc = 1 / math.sqrt(1 / (fFilm * fFilm) + 1 / (lensF50 * lensF50));
        s1.add(0.085 / fc * f.pxMm);
        s2.add(0.26 / fc * f.pxMm);
      }
      return [
        [...s1, 0],
        [...s2, 0],
      ];
    }

    final edge = cam.lensF50Edge < cam.lensF50;
    final sc = sig(cam.lensF50);
    final c1 = gauss(hh, sc[0]), c2 = gauss(hh, sc[1]);
    Fe2Image e1 = c1, e2 = c2;
    if (edge) {
      final se = sig(cam.lensF50Edge);
      e1 = gauss(hh, se[0]);
      e2 = gauss(hh, se[1]);
    }
    final ii = _run(Fe2Kernel.sharp, [c1, c2, e1, e2], [edge ? 1 : 0], w, h);
    for (final x in {c1, c2, e1, e2}) {
      _free(x, [hh]);
    }
    _free(hh);

    // the emulsion
    final t = (st.toe[0] + st.toe[st.toe.length > 1 ? 1 : 0] + st.toe[st.toe.length > 2 ? 2 : 0]) / 3;
    final x = _run(
      Fe2Kernel.expose,
      [ii],
      [
        st.isMono ? 1 : 0,
        ...st.monoWeights,
        for (final r in st.matrix) ...r,
        st.isMono ? 0 : st.interimage,
        t,
        sigmoid((-t - 0.9) / 0.35),
        for (final r in st.inhibit) ...r,
      ],
      w,
      h,
    );
    _free(ii);
    final n = st.layers;
    Fe2Image? nf, ns, mot;
    var kmot = 1;
    final withGrain = grain && st.rms > 0;
    if (withGrain) {
      Fe2Image field(int k, double size) {
        final (ox, oy) = Fe2Noise.offset(seed, k);
        final Object cpu = d;
        if (cpu is Fe2CpuWays && size >= 0.25) {
          return cpu.grainField(ox, oy, st.grainShared, n == 1, size, w, h);
        }
        final z = _run(
          Fe2Kernel.noise,
          [d.tile],
          [ox.toDouble(), oy.toDouble(), st.grainShared, n == 1 ? 1 : 0],
          w,
          h,
        );
        final out = gauss(z, [size, size, size, size]);
        if (!identical(out, z)) d.free(z);
        return out;
      }

      nf = field(0, f.grainSizes[0]);
      ns = field(1, f.grainSizes[1]);
      if (st.mottle > 0) {
        final (ox, oy) = Fe2Noise.offset(seed, 2);
        final lw = (w + 15) ~/ 16, lh = (h + 15) ~/ 16;
        final z = _run(Fe2Kernel.noise, [d.tile], [ox.toDouble(), oy.toDouble(), 1, 1], lw, lh);
        mot = gauss(z, const [3, 3, 3, 3]);
        if (!identical(mot, z)) d.free(z);
        kmot = 16;
      }
    }
    double inv(double size) => 1 / _noiseStd(size);
    final dn = _run(
      Fe2Kernel.develop,
      [x, nf ?? x, ns ?? x, mot ?? x],
      [
        st.reversal ? 1 : 0,
        st.isMono ? 1 : 0,
        for (var ch = 0; ch < 3; ch++) st.gamma[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) st.toe[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) st.shoulder[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) st.dmin[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) st.dmax[math.min(ch, n - 1)],
        st.toeSoft,
        st.shoulderSoft,
        withGrain ? 1 : 0,
        for (var ch = 0; ch < 3; ch++) f.grainSigma * (n > 1 ? st.grainLayers[ch] : 1.0),
        for (var ch = 0; ch < 3; ch++) f.wf[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) f.ws[math.min(ch, n - 1)],
        st.fastUntil,
        st.clump,
        inv(f.grainSizes[0]),
        inv(f.grainSizes[1]),
        mot == null ? 0 : st.mottle,
        kmot.toDouble(),
        (mot ?? x).width.toDouble(),
        (mot ?? x).height.toDouble(),
        inv(3),
      ],
      w,
      h,
    );
    for (final z in [nf, ns, mot]) {
      _free(z);
    }
    _free(x);

    // adjacency, print or view
    var db = dn;
    if (st.adjacency > 0) {
      final s = st.adjacencyUm / f.pxUm;
      db = gauss(dn, [s, s, s, s]);
    }
    final dyes = f.dyesNormalised;
    final v = _run(
      Fe2Kernel.view,
      [dn, db],
      [
        identical(db, dn) ? 0 : st.adjacency,
        st.reversal ? 0 : 1,
        st.isMono ? 1 : 0,
        for (var ch = 0; ch < 3; ch++) f.printer[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) f.paperGamma[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) f.paperT0[math.min(ch, n - 1)],
        for (var ch = 0; ch < 3; ch++) (st.paperDmax - st.paperDmin) / f.paperGamma[math.min(ch, n - 1)],
        st.paperToe,
        st.paperShoulder,
        ...f.shift,
        f.base,
        for (final r in dyes) ...r,
        ...st.tint,
      ],
      w,
      h,
    );
    _free(db, [dn]);
    _free(dn);

    // the scanner
    final v1 = gauss(v, List.filled(4, 0.1874 / st.scanF50));
    if (!identical(v1, v)) d.free(v);
    final v2 = st.scanSharpen > 0 ? gauss(v1, const [1.2, 1.2, 1.2, 1.2]) : v1;
    final lb = [for (final b in f.blackPoint) math.pow(10.0, -b).toDouble()];
    var white = meter?.white ?? 0.0;
    if (meter == null && st.scanWhite > 0) white = measure!.white(v1, v2, st.scanSharpen, lb);
    final tone = st.isMono ? g?.tone : null;
    final (dx, dy) = Fe2Noise.offset(seed, 3);
    final out = _run(
      Fe2Kernel.scan,
      [v1, v2, d.tile],
      [
        st.scanSharpen,
        ...lb,
        f.whiteGain(white),
        st.scanBlack,
        tone == null ? 0 : 1,
        ...(tone?[0] ?? const [1.0, 1.0, 1.0]),
        ...(tone?[1] ?? const [1.0, 1.0, 1.0]),
        dx.toDouble(),
        dy.toDouble(),
      ],
      w,
      h,
    );
    _free(v2, [v1]);
    _free(v1);
    return (out, meter ?? Fe2Meter(ref: ref, mean: mean, white: white));
  }

  static double _noiseStd(double sigma) {
    if (sigma < 0.25) return 1;
    final r = (3 * sigma).ceil();
    final k = [for (var i = -r; i <= r; i++) math.exp(-i * i / (2 * sigma * sigma))];
    final s = k.reduce((a, b) => a + b);
    var q = 0.0;
    for (final v in k) {
      q += (v / s) * (v / s);
    }
    return q;
  }
}
