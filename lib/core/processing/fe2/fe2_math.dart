import 'dart:math' as math;

import 'fe2_pack.dart';

/// Everything the phone tells Film Engine 2 about one photo (the lab's Shot).
class Fe2Shot {
  const Fe2Shot({
    this.ev,
    this.light = 'day',
    this.phone = true,
    this.phoneKeep = 0.3,
    this.glass,
    this.flash = false,
    this.comp = 0,
  });

  /// Scene EV at ISO 100; null = unknown (the camera is taken to have
  /// exposed it as it meant to).
  final double? ev;

  /// Light source: a key of Fe2Pack.lights (day, shade, tungsten, ...), or
  /// what the phone measured as Fe2Light.measured ("2650K/0.004").
  final String light;

  /// A phone photo (multi-frame, tone-mapped) rather than a camera file.
  final bool phone;

  /// Share of the light's cast the phone left in.
  final double phoneKeep;

  /// The Colour filter lens's glass (a key of Fe2Stock.glass), or null.
  final String? glass;

  /// The flash fired: daylight on the subject, exposed as the camera means.
  final bool flash;

  /// The exposure dial, in stops (PhotoJob.exposureComp). The phone has
  /// already exposed the picture that much brighter (or darker); the
  /// camera can only do so within its own range ([Fe2Frame.exposure]).
  final double comp;
}

/// The engine's whole-frame numbers, from the small metering copy.
class Fe2Meter {
  const Fe2Meter({required this.ref, required this.mean, required this.white});

  /// Middle of undo_phone's large-scale brightness (log2).
  final double ref;

  /// The lens's average light (for veiling glare).
  final List<double> mean;

  /// The scanner's brightest highlights (99.5th percentile).
  final double white;

  Map<String, Object> toJson() => {'ref': ref, 'mean': mean, 'white': white};
}

const double log2of10 = 0.30102999566398120; // log10(2): stops -> log10 exposure

double softplus(double u) => u > 0 ? u + math.log(1 + math.exp(-u)) : math.log(1 + math.exp(u));
double sigmoid(double u) => 1 / (1 + math.exp(-u));
double log2(double v) => math.log(v) / math.ln2;
double exp2(double v) => math.pow(2.0, v).toDouble();

/// Per-shot values of the chain: exposure, casts, the lab's printer lights,
/// the black point, grain scales (the lab's per-frame scalar maths).
class Fe2Frame {
  Fe2Frame(this.pack, this.stock, this.shot, this.width, this.height, {this.grainScale = 1}) {
    final cam = stock.camera;
    final n = stock.layers;
    short = math.min(width, height);
    pxMm = short / stock.frameMm;
    pxUm = 1000 / pxMm;
    glassTable = shot.glass == null ? null : stock.glass[shot.glass];

    // light_cast
    final cast = shot.flash ? pack.lights['day']! : Fe2Light.cast(pack, shot.light);
    final film = stock.tungsten ? pack.lights['tungsten']! : pack.lights['day']!;
    recorded = [for (var c = 0; c < 3; c++) cast[c] - film[c]];
    castMult = [for (var c = 0; c < 3; c++) exp2(cast[c] * (1 - shot.phoneKeep) - film[c])];

    // exposure
    final g = glassTable;
    glassCast = g == null ? null : [for (var c = 0; c < 3; c++) g.mid[c] / math.ln2];
    if (g == null) {
      glassFactor = 0;
    } else {
      var t = 0.0;
      for (var c = 0; c < 3; c++) {
        t += pack.rec709[c] * math.exp(g.mid[c]);
      }
      glassFactor = -log2(t);
    }
    final iso = log2(stock.iso / 100);
    final lo = log2(cam.aperture * cam.aperture / cam.slowest) - iso;
    double err;
    final ev = shot.ev;
    // The picture comes exposed by the phone (plus the dial's [comp]); err
    // is what the camera adds to that: a fixed camera exposes every scene
    // the same (the dial can't change it), an automatic one meters the
    // scene and the dial within its range (widest aperture at the slowest
    // shutter, smallest at the fastest) and can't go past it.
    if (cam.fixed) {
      err = (ev ?? lo) - glassFactor - lo + cam.bias - shot.comp;
    } else {
      final hi = log2(cam.smallest * cam.smallest / cam.fastest) - iso;
      final set = ev == null ? 0.0 : ev - glassFactor - shot.comp;
      err = ev == null ? cam.bias : set - set.clamp(lo, hi) + cam.bias;
    }
    if (shot.flash) err = cam.bias;
    exposure = err.clamp(-3.0, 5.0);
    exposureMult = exp2(exposure + glassFactor);

    // paper grade (black and white through a glass)
    paperGamma = (stock.isMono ? g?.paperGamma : null) ?? stock.paperGamma;
    paperT0 = (stock.isMono ? g?.paperT0 : null) ?? stock.paperT0;

    // view: printer lights or a slide's scanner nudge, and the frame's black
    final lift = (stock.labExposure * exposure).clamp(-stock.labRange, stock.labRange);
    labLift = lift;
    if (!stock.reversal) {
      final alpha = recorded[0] - recorded[2] > 0 ? stock.labColour : stock.labCool;
      final grey = List<double>.filled(3, 0);
      for (var c = 0; c < 3; c++) {
        var tilt = alpha * recorded[c];
        if (glassCast != null) tilt += stock.labGlass * (glassCast![c] + glassFactor);
        grey[c] = stock.isMono ? pack.grey * exp2(lift) : pack.grey * exp2(lift + tilt);
      }
      final x = exposePixel(grey[0], grey[1], grey[2]);
      printer = [for (var c = 0; c < n; c++) curve(x[c], c)];
      shift = const [0, 0, 0];
      base = 0;
    } else {
      printer = const [0, 0, 0];
      final frac = exposure.abs() > 1e-3 ? lift / exposure : 0.0;
      shift = [for (var c = 0; c < 3; c++) (curve(exposure * log2of10, c) - curve(0, c)) * frac];
      base = stock.dmin.reduce(math.min);
    }
    final unexposed = stock.reversal ? stock.dmax : stock.dmin;
    final black = finish(look([for (var c = 0; c < n; c++) unexposed[c]]));
    final mean = (black[0] + black[1] + black[2]) / 3;
    blackPoint = [for (var c = 0; c < 3; c++) black[c] + stock.blackTint * (mean - black[c])];

    // grain
    grainSigma = grainScale * stock.rms / 1000 * math.sqrt(1810.0 / (pxUm * pxUm));
    grainSizes = [for (final u in stock.grainUm) u / pxUm];
    wf = List<double>.filled(3, 0);
    ws = List<double>.filled(3, 0);
    for (var c = 0; c < n; c++) {
      final p = pops(-stock.toe[c]);
      wf[c] = stock.fastShare / math.max(p.$1, 1e-4);
      ws[c] = (1 - stock.fastShare) / math.max(p.$2, 1e-4);
    }
  }

  final Fe2Pack pack;
  final Fe2Stock stock;
  final Fe2Shot shot;
  final int width, height;

  /// The Grain setting (Weak / Normal / Strong): times the grain's size.
  final double grainScale;
  late final int short;
  late final double pxMm, pxUm;
  late final Fe2GlassTable? glassTable;
  late final List<double> recorded, castMult;
  late final List<double>? glassCast;
  late final double glassFactor, exposure, exposureMult, labLift;
  late final List<double> paperGamma, paperT0, printer, shift, blackPoint;
  late final double base;
  late final double grainSigma;
  late final List<double> grainSizes, wf, ws;

  /// Lens r^2 (1 at the corners) of pixel (x, y).
  double r2(int x, int y) {
    final cy = (height - 1) / 2, cx = (width - 1) / 2;
    return ((y - cy) * (y - cy) + (x - cx) * (x - cx)) / (cy * cy + cx * cx);
  }

  /// Light -> log10 exposure of each layer, relative to grey (one pixel).
  List<double> exposePixel(double r, double g, double b) => exposeWith(stock, pack.grey, r, g, b);

  static double _fold(double e) => 0.5 * (e + math.sqrt(e * e + 1e-6));

  static List<double> exposeWith(Fe2Stock st, double grey, double r, double g, double b) {
    if (st.isMono) {
      final e = _fold(st.monoWeights[0] * r + st.monoWeights[1] * g + st.monoWeights[2] * b);
      final x = _log10(math.max(e, 1e-6) / grey);
      return [x, x, x];
    }
    final m = st.matrix;
    final x = <double>[
      for (var c = 0; c < 3; c++)
        _log10(math.max(_fold(m[c][0] * r + m[c][1] * g + m[c][2] * b), 1e-6) / grey),
    ];
    if (st.interimage == 0) return x;
    final t = (st.toe[0] + st.toe[1] + st.toe[2]) / 3;
    final n = _median3(x[0], x[1], x[2]);
    final w = sigmoid((n - t - 0.9) / 0.35) / sigmoid((-t - 0.9) / 0.35);
    for (var c = 0; c < 3; c++) {
      x[c] = n + (1 + st.interimage * w) * (x[c] - n);
    }
    final a = st.inhibit;
    final y = [x[0], x[1], x[2]];
    for (var c = 0; c < 3; c++) {
      var s = 0.0;
      for (var j = 0; j < 3; j++) {
        final gap = y[j] - y[c];
        if (gap > 0) s += gap * a[c][j];
      }
      x[c] = y[c] - w * s;
    }
    return x;
  }

  static double _median3(double a, double b, double c) =>
      math.max(math.min(a, b), math.min(math.max(a, b), c));
  static double _log10(double v) => math.log(v) / math.ln10;

  /// Density of layer c at log exposure x.
  double curve(double x, int c) {
    final s = stock;
    final rise =
        s.toeSoft * softplus((x - s.toe[c]) / s.toeSoft) -
        s.shoulderSoft * softplus((x - s.shoulder[c]) / s.shoulderSoft);
    if (!s.reversal) return s.dmin[c] + s.gamma[c] * rise;
    return math.max(s.dmax[c] - s.gamma[c] * rise, s.dmin[c]);
  }

  /// Print density above paper white for channel c at print log exposure x.
  double paperAbove(double x, int c) {
    final g = paperGamma[c];
    final span = (stock.paperDmax - stock.paperDmin) / g;
    final t0 = paperT0[c];
    final wt = stock.paperToe, ws = stock.paperShoulder;
    return g * (wt * softplus((x - t0) / wt) - ws * softplus((x - t0 - span) / ws));
  }

  /// Layer densities -> density above white of the viewed picture (before dyes).
  List<double> look(List<double> d) {
    final n = stock.layers;
    if (!stock.reversal) return [for (var c = 0; c < n; c++) paperAbove(-(d[c] - printer[c]), c)];
    return [for (var c = 0; c < n; c++) d[c] - shift[c] - base];
  }

  /// Dyes and tint: viewed densities -> display density (r, g, b).
  List<double> finish(List<double> dv) {
    final t = stock.tint;
    if (stock.isMono) return [dv[0] + t[0], dv[0] + t[1], dv[0] + t[2]];
    final m = dyesNormalised;
    return [for (var c = 0; c < 3; c++) m[c][0] * dv[0] + m[c][1] * dv[1] + m[c][2] * dv[2] + t[c]];
  }

  late final List<List<double>> dyesNormalised = [
    for (final r in stock.dyes) [for (final v in r) v / (r[0] + r[1] + r[2])],
  ];

  /// How developed the fast and slow grain populations are at u above the toe.
  (double, double) pops(double u) {
    var pf = sigmoid((u - 0.1) / 0.25);
    var ps = sigmoid((u - stock.fastUntil - 0.6) / 0.35);
    var lift = 1.0;
    if (stock.reversal) {
      pf = 1 - pf;
      ps = 1 - ps;
    } else {
      final l = 1 + 2.5 * sigmoid((0.85 - u) / 0.22) * sigmoid((u - 0.3) / 0.12);
      lift = l * l;
    }
    return (pf * (1 - 0.9 * pf) * lift, ps * (1 - 0.9 * ps));
  }

  /// The scanner's lift of a frame whose highlights print grey.
  double whiteGain(double white) =>
      stock.scanWhite == 0 ? 1.0 : (stock.scanWhite / math.max(white, 1e-4)).clamp(1.0, 1.26);
}

/// The light a shot was taken in, as a cast in stops (r, g, b) from
/// daylight. A named light (Fe2Pack.lights) is used as it is; a measured
/// one ("2650K/0.004": kelvin, then Duv, + green) is placed between the
/// named lights by its colour temperature (in mired, how the eye and film
/// see warmth), so a reading near a boundary doesn't jump from one light to
/// the next (2.6.8: 2390 K and 2410 K were "fire" and "tungsten").
class Fe2Light {
  const Fe2Light._();

  /// Each named light's colour temperature, warm to cool.
  static const anchors = [
    ('fire', 2000.0),
    ('tungsten', 2850.0),
    ('mixed', 4000.0),
    ('day', 5500.0),
    ('overcast', 6500.0),
    ('shade', 7500.0),
  ];

  /// A measured light, for PhotoJob.light.
  static String measured(double kelvin, double duv) => '${kelvin.round()}K/${duv.toStringAsFixed(3)}';

  /// (kelvin, Duv) of a measured light, or null for a named one.
  static (double, double)? parse(String light) {
    final m = RegExp(r'^(\d+(?:\.\d+)?)K/(-?\d+(?:\.\d+)?)$').firstMatch(light);
    if (m == null) return null;
    final k = double.parse(m[1]!), d = double.parse(m[2]!);
    return k > 0 && k.isFinite && d.isFinite ? (k, d) : null;
  }

  /// The nearest named light (for notes and the Debug window).
  static String name(String light) {
    final r = parse(light);
    if (r == null) return light;
    final (k, duv) = r;
    if (k < 2400) return 'fire';
    if (k < 3300) return 'tungsten';
    if (k < 4600) return duv > 0.006 ? 'fluorescent' : 'mixed';
    if (k < 6300) return duv > 0.008 ? 'fluorescent' : 'day';
    return k < 7600 ? 'overcast' : 'shade';
  }

  /// How green a measured light must be to start looking fluorescent, and
  /// fully so (Duv; only Android's reading gives it).
  static const greenFrom = 0.004, greenFull = 0.010;

  static List<double> cast(Fe2Pack pack, String light) {
    final r = parse(light);
    if (r == null) return pack.lights[light] ?? pack.lights['day']!;
    final (k, duv) = r;
    final m = 1e6 / k;
    List<double> at(String n) => pack.lights[n]!;
    var out = at(anchors.first.$1);
    if (m <= 1e6 / anchors.last.$2) {
      out = at(anchors.last.$1);
    } else {
      for (var i = 0; i < anchors.length - 1; i++) {
        final m0 = 1e6 / anchors[i].$2, m1 = 1e6 / anchors[i + 1].$2;
        if (m <= m0 && m >= m1) {
          final t = (m0 - m) / (m0 - m1);
          final a = at(anchors[i].$1), b = at(anchors[i + 1].$1);
          out = [for (var c = 0; c < 3; c++) a[c] + (b[c] - a[c]) * t];
          break;
        }
      }
    }
    // a green cast: tube or LED lighting, between mixed and day light
    if (k >= 3300 && k < 6300 && duv > greenFrom) {
      final t = ((duv - greenFrom) / (greenFull - greenFrom)).clamp(0.0, 1.0);
      final f = at('fluorescent');
      out = [for (var c = 0; c < 3; c++) out[c] + (f[c] - out[c]) * t];
    }
    return out;
  }
}
