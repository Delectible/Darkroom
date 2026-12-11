import 'dart:math' as math;
import 'dart:typed_data';

/// The glass in the Colour filter lens (`LensKind.colorFilter`): five
/// coloured filters, turned on the filter wheel. It sits in front of the
/// film, like the lens: the film's own look goes on top.
///
/// Like real coloured glass it takes parts of the spectrum away, so each
/// colour in the scene moves its own way (an amber glass turns sand orange
/// and a blue sky grey-gold, not everything one tint). The light is split
/// into seven smooth spectra (white, cyan, magenta, yellow, red, green,
/// blue: Smits' way of turning RGB into light) and each layer of the film
/// takes what the glass lets through of each ([transmission] against the
/// layers' sensitivities, worked out once).
///
/// Then, to taste:
///  * the glass works on the light tones and leaves the shadows clean (its
///    density follows lightness, [lightFrom]..[lightTo]);
///  * towards the corners its colour moves along the spectrum ([shift],
///    like a coated filter seen at an angle) and it gets denser
///    ([edgeDensity], the light's longer path through it): the colour turns
///    from the middle out;
///  * bright parts glow into their surroundings in the glass's colour
///    ([glow], light scattered inside it);
///  * the meter reads through it ([keep]): greys keep about their
///    brightness.
///
/// The same everywhere: the viewfinder (shaders/lens.frag, from
/// [uniforms]), the photo ([apply]) and video (two LUTs mixed by radius,
/// [cube] and [edgeMix], and the glow).
enum FilterGlass {
  /// Amber: sand and skin go gold, skies turn warm.
  honey('Honey', 0xFFE8B13A, shift: -18),

  /// Orange light with pink and lavender in the sky, deeper at the edges.
  sunset('Sunset', 0xFFF07A3A, shift: -26),

  /// Pink: takes out some green, so light tones blush and skies go violet.
  rose('Rose', 0xFFF08AAE, strength: 1.3, shift: -30),

  /// Lavender in the middle, magenta towards the corners.
  lilac('Lilac', 0xFFB79AF0, strength: 1.25, shift: 30),

  /// Teal: cuts red, so skies go aqua, deeper teal at the edges.
  lagoon('Lagoon', 0xFF3EC8BE, shift: 26);

  const FilterGlass(this.label, this.swatch, {this.strength = 1, required this.shift});

  /// Its name on the wheel.
  final String label;

  /// The glass's colour (ARGB), for the wheel and the lens cap.
  final int swatch;

  /// How dense this glass is (times [density]).
  final double strength;

  /// At the corners the glass's colour has moved this many nanometres along
  /// the spectrum (negative: towards red).
  final double shift;

  /// How dense the glasses are on the light tones.
  static const density = 1.35;

  /// Denser at the corners, by this.
  static const edgeDensity = 1.3;

  /// The glass starts working at this lightness (sRGB-like, 0-1) and has its
  /// full density from [lightTo]: below, the shadows keep their colour.
  static const lightFrom = 0.28, lightTo = 0.82;

  /// How much of each colour's own brightness it keeps (0: all the glass's
  /// darkening, 1: none); greys keep theirs.
  static const keep = 0.35;

  /// The edge's glass takes over from this far out (0 the middle, 1 a corner).
  static const edgeFrom = 0.2;

  /// The glow: how strong, from what level (each channel, 0-1), and how wide
  /// (a Gaussian, of the frame's short side).
  static const glow = 0.7, glowFrom = 0.55, glowSize = 0.035;

  /// How much light of [nm] (400-700) gets through, 0-1, in the middle.
  double transmission(double nm) => switch (this) {
    honey => 0.17 + 0.83 * math.pow(((nm - 400) / 300).clamp(0.0, 1.0), 2.1),
    sunset => (0.22 + 0.78 * _sig((nm - 568) / 16) + 0.22 * _gau(nm, 425, 22)).clamp(0.0, 1.0),
    rose => 1 - 0.55 * _gau(nm, 545, 36),
    lilac => (1 - 0.72 * _gau(nm, 570, 42) - 0.15 * _sig((nm - 650) / 12)).clamp(0.0, 1.0),
    lagoon =>
      (1 - 0.42 * _sig((nm - 596) / 16) - 0.1 * _sig((418 - nm) / 8) - 0.12 * _gau(nm, 470, 30)).clamp(
        0.0,
        1.0,
      ),
  };

  static double _sig(double x) => 1 / (1 + math.exp(-x));
  static double _gau(double x, double c, double w) => math.exp(-0.5 * ((x - c) / w) * ((x - c) / w));

  /// The film's three layers' sensitivity to [nm] (red with a little blue).
  static double _layer(int c, double nm) => switch (c) {
    0 => _gau(nm, 600, 36) + 0.08 * _gau(nm, 445, 20),
    1 => _gau(nm, 545, 38),
    _ => _gau(nm, 452, 28),
  };

  /// The seven smooth spectra: white, cyan, magenta, yellow, red, green, blue.
  static double _spectrum(int k, double nm) {
    final noRed = _sig((585 - nm) / 14), noBlue = _sig((nm - 492) / 12);
    return switch (k) {
      0 => 1,
      1 => noRed,
      2 => 1 - noBlue * noRed,
      3 => noBlue,
      4 => 1 - noRed,
      5 => noBlue * noRed,
      _ => 1 - noBlue,
    };
  }

  /// The (spectrum, layer) pairs that carry light, in the shader's order:
  /// white r g b, cyan g b, magenta r b, yellow r g, red r, green g, blue b.
  static const _pairs = [
    (0, 0), (0, 1), (0, 2), (1, 1), (1, 2), (2, 0), (2, 2), (3, 0), (3, 1), (4, 0), (5, 1), (6, 2), //
  ];

  /// What each pair lets through, as logs (times [scale]: the density), the
  /// glass moved [shiftNm] along the spectrum.
  List<double> _logs(double shiftNm, double scale) {
    final out = <double>[];
    for (final (k, c) in _pairs) {
      var through = 0.0, all = 0.0;
      for (var nm = 400.0; nm <= 700; nm += 10) {
        final s = _layer(c, nm) * _spectrum(k, nm);
        through += s * transmission(nm + shiftNm);
        all += s;
      }
      out.add(scale * math.log(math.max(1e-4, through / all)));
    }
    return out;
  }

  static final List<List<double>> _tables = [
    for (final g in values) ...[
      g._logs(0, density * g.strength),
      g._logs(g.shift, density * g.strength * edgeDensity),
    ],
  ];

  /// The middle's glass at full density: 12 log transmissions (see _pairs).
  List<double> get middle => _tables[index * 2];

  /// The corners' glass.
  List<double> get edge => _tables[index * 2 + 1];

  /// The glow's colour: white light through the middle's glass, brightest
  /// channel 1.
  (double, double, double) get tint {
    final t = middle;
    final r = math.exp(t[0]), g = math.exp(t[1]), b = math.exp(t[2]);
    final m = math.max(r, math.max(g, b));
    return (r / m, g / m, b / m);
  }

  /// How far the edge's glass has taken over at [radius] (0 the middle, 1 a
  /// corner of the frame, by the frame's own proportions).
  static double edgeMix(double radius) {
    final x = ((radius - edgeFrom) / (1 - edgeFrom)).clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  /// One pixel (sRGB 0-1) through the middle's glass, or the [atEdge] one;
  /// no glow.
  (double, double, double) grade(double r, double g, double b, {bool atEdge = false}) =>
      _through(r, g, b, atEdge ? edge : middle);

  static double _linear(double c) => c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  static double _srgb(double c) {
    c = c.clamp(0.0, 1.0);
    return c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
  }

  /// The glass ([t]: 12 log transmissions) on one sRGB pixel. The same as
  /// lens.frag's glassCore.
  static (double, double, double) _through(double sr, double sg, double sb, List<double> t) {
    final r = _linear(sr), g = _linear(sg), b = _linear(sb);
    final y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    final s = ((math.pow(y, 1 / 2.2) - lightFrom) / (lightTo - lightFrom)).clamp(0.0, 1.0);
    // the density: none in the shadows, full on the light tones
    final d = s * s * (3 - 2 * s);
    double e(int i) => math.exp(d * t[i]);
    final wr = e(0), wg = e(1), wb = e(2);
    // the pixel as white + one of cyan/magenta/yellow + one of red/green/blue
    final m = math.min(math.min(r, g), b);
    var or = m * wr, og = m * wg, ob = m * wb;
    if (r <= g && r <= b) {
      final k = math.min(g, b) - r;
      og += k * e(3);
      ob += k * e(4);
      if (g <= b) {
        ob += (b - g) * e(11);
      } else {
        og += (g - b) * e(10);
      }
    } else if (g <= r && g <= b) {
      final k = math.min(r, b) - g;
      or += k * e(5);
      ob += k * e(6);
      if (r <= b) {
        ob += (b - r) * e(11);
      } else {
        or += (r - b) * e(9);
      }
    } else {
      final k = math.min(r, g) - b;
      or += k * e(7);
      og += k * e(8);
      if (r <= g) {
        og += (g - r) * e(10);
      } else {
        or += (r - g) * e(9);
      }
    }
    // the meter through the glass: greys keep their brightness, colours
    // keep [keep] of their own
    final yo = math.max(1e-4, 0.2126 * or + 0.7152 * og + 0.0722 * ob);
    final yw = 0.2126 * wr + 0.7152 * wg + 0.0722 * wb;
    final k = math.pow((y / yo).clamp(0.4, 2.5), keep) * math.pow(yw, keep - 1);
    return (_srgb(or * k), _srgb(og * k), _srgb(ob * k));
  }

  /// The glass as an [n]³ table (sRGB in and out, red fastest; 0-1).
  static Float32List _table(List<double> t, int n) {
    final out = Float32List(n * n * n * 3);
    var o = 0;
    for (var bi = 0; bi < n; bi++) {
      for (var gi = 0; gi < n; gi++) {
        for (var ri = 0; ri < n; ri++) {
          final (r, g, b) = _through(ri / (n - 1), gi / (n - 1), bi / (n - 1), t);
          out[o++] = r;
          out[o++] = g;
          out[o++] = b;
        }
      }
    }
    return out;
  }

  /// Video: the middle's (or the [atEdge]) glass as an [n]³ .cube (sRGB in
  /// and out; red fastest).
  String cube({bool atEdge = false, int n = 33}) {
    final t = _table(atEdge ? edge : middle, n);
    final out = StringBuffer('TITLE "$label filter"\nLUT_3D_SIZE $n\n');
    for (var i = 0; i < t.length; i += 3) {
      out.writeln('${t[i].toStringAsFixed(5)} ${t[i + 1].toStringAsFixed(5)} ${t[i + 2].toStringAsFixed(5)}');
    }
    return out.toString();
  }

  /// The photo: a [w]x[h] RGB8 buffer, in place. The two glasses as tables
  /// mixed by radius, then the glow.
  void apply(Uint8List data, int w, int h) {
    const n = 33;
    final mid = _table(middle, n), rim = _table(edge, n);
    final (glowMap, gw, gh, f) = _glowMap(data, w, h);
    final tints = [tint.$1, tint.$2, tint.$3];
    // a byte's place in the tables
    final at = Int32List(256), fr = Float32List(256);
    for (var v = 0; v < 256; v++) {
      final x = v * (n - 1) / 255;
      at[v] = math.min(x.floor(), n - 2);
      fr[v] = x - at[v];
    }
    final aspect = w / h, norm = math.sqrt(0.25 * aspect * aspect + 0.25);
    final c1 = Float64List(3), c2 = Float64List(3);
    void look(Float32List lut, int r, int g, int b, Float64List into) {
      final fx = fr[r], fy = fr[g], fz = fr[b];
      final i0 = ((at[b] * n + at[g]) * n + at[r]) * 3;
      const dx = 3, dy = n * 3, dz = n * n * 3;
      for (var c = 0; c < 3; c++) {
        final i = i0 + c;
        final c00 = lut[i] + (lut[i + dx] - lut[i]) * fx;
        final c10 = lut[i + dy] + (lut[i + dy + dx] - lut[i + dy]) * fx;
        final c01 = lut[i + dz] + (lut[i + dz + dx] - lut[i + dz]) * fx;
        final c11 = lut[i + dz + dy] + (lut[i + dz + dy + dx] - lut[i + dz + dy]) * fx;
        final lo = c00 + (c10 - c00) * fy, hi = c01 + (c11 - c01) * fy;
        into[c] = lo + (hi - lo) * fz;
      }
    }

    final gx0 = Int32List(w), gx1 = Int32List(w), gwx = Float32List(w);
    for (var x = 0; x < w; x++) {
      final gx = ((x + 0.5) / f - 0.5).clamp(0.0, gw - 1.0);
      gx0[x] = math.min(gx.floor(), math.max(0, gw - 2));
      gx1[x] = math.min(gx0[x] + 1, gw - 1);
      gwx[x] = gx - gx0[x];
    }
    for (var y = 0; y < h; y++) {
      final dy = (y + 0.5) / h - 0.5;
      final gy = ((y + 0.5) / f - 0.5).clamp(0.0, gh - 1.0);
      final y0 = math.min(gy.floor(), math.max(0, gh - 2)), y1 = math.min(y0 + 1, gh - 1);
      final wy = gy - y0;
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 3;
        final r = data[i], g = data[i + 1], b = data[i + 2];
        final dx = ((x + 0.5) / w - 0.5) * aspect;
        final s = edgeMix(math.sqrt(dx * dx + dy * dy) / norm);
        look(mid, r, g, b, c1);
        if (s > 0) {
          look(rim, r, g, b, c2);
          for (var c = 0; c < 3; c++) {
            c1[c] += (c2[c] - c1[c]) * s;
          }
        }
        // the glow, from the small blurred map
        final x0 = gx0[x], x1 = gx1[x], wx = gwx[x];
        for (var c = 0; c < 3; c++) {
          final a = glowMap[(y0 * gw + x0) * 3 + c], bb = glowMap[(y0 * gw + x1) * 3 + c];
          final cc = glowMap[(y1 * gw + x0) * 3 + c], dd = glowMap[(y1 * gw + x1) * 3 + c];
          final top = a + (bb - a) * wx, bot = cc + (dd - cc) * wx;
          final gl = (top + (bot - top) * wy) * glow * tints[c];
          final v = 1 - (1 - c1[c]) * (1 - gl);
          data[i + c] = (v * 255 + 0.5).clamp(0, 255).toInt();
        }
      }
    }
  }

  /// The glow's light: each channel above [glowFrom], averaged down (about
  /// 200 px on the short side) and blurred ([glowSize]); with its size and
  /// the step down.
  static (Float32List, int, int, int) _glowMap(Uint8List data, int w, int h) {
    final f = math.max(1, math.min(w, h) ~/ 200);
    final gw = (w + f - 1) ~/ f, gh = (h + f - 1) ~/ f;
    final lift = Float32List(256);
    for (var v = 0; v < 256; v++) {
      lift[v] = ((v / 255 - glowFrom) / (1 - glowFrom)).clamp(0.0, 1.0);
    }
    final sum = Float32List(gw * gh * 3), count = Int32List(gw * gh);
    for (var y = 0; y < h; y++) {
      final row = (y ~/ f) * gw;
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 3, o = row + x ~/ f;
        sum[o * 3] += lift[data[i]];
        sum[o * 3 + 1] += lift[data[i + 1]];
        sum[o * 3 + 2] += lift[data[i + 2]];
        count[o]++;
      }
    }
    for (var o = 0; o < gw * gh; o++) {
      final k = count[o] == 0 ? 0.0 : 1 / count[o];
      sum[o * 3] *= k;
      sum[o * 3 + 1] *= k;
      sum[o * 3 + 2] *= k;
    }
    // a Gaussian, across then down
    final sigma = glowSize * math.min(w, h) / f;
    final rad = math.max(1, (sigma * 3).ceil());
    final kern = Float32List(rad * 2 + 1);
    var total = 0.0;
    for (var i = -rad; i <= rad; i++) {
      kern[i + rad] = math.exp(-0.5 * i * i / (sigma * sigma));
      total += kern[i + rad];
    }
    for (var i = 0; i < kern.length; i++) {
      kern[i] /= total;
    }
    final tmp = Float32List(sum.length);
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        for (var c = 0; c < 3; c++) {
          var v = 0.0;
          for (var k = -rad; k <= rad; k++) {
            v += sum[(y * gw + (x + k).clamp(0, gw - 1)) * 3 + c] * kern[k + rad];
          }
          tmp[(y * gw + x) * 3 + c] = v;
        }
      }
    }
    for (var y = 0; y < gh; y++) {
      for (var x = 0; x < gw; x++) {
        for (var c = 0; c < 3; c++) {
          var v = 0.0;
          for (var k = -rad; k <= rad; k++) {
            v += tmp[((y + k).clamp(0, gh - 1) * gw + x) * 3 + c] * kern[k + rad];
          }
          sum[(y * gw + x) * 3 + c] = v;
        }
      }
    }
    return (sum, gw, gh, f);
  }

  /// Near enough as one colour matrix (ColorFilter.matrix: 4x5), where shader
  /// filters aren't supported: the middle's glass on a light grey.
  List<double> get colorMatrix {
    final (r, g, b) = grade(0.75, 0.75, 0.75);
    return [r / 0.75, 0, 0, 0, 0, 0, g / 0.75, 0, 0, 0, 0, 0, b / 0.75, 0, 0, 0, 0, 0, 1, 0];
  }

  /// shaders/lens.frag's uGlassA-C, uEdgeA-C and uTint (uniforms 7-34).
  List<double> get uniforms {
    final (r, g, b) = tint;
    return [...middle, ...edge, r, g, b, 0];
  }
}
