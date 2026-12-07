import 'dart:typed_data';

/// The glass in the Colour filter lens (`LensKind.colorFilter`): five
/// coloured filters, turned on the filter wheel. Each is a grade on the
/// finished picture (after the film's or the camera's own look): a colour
/// mix, saturation, a tint in the shadows and one in the light tones,
/// contrast and a lift of the blacks. Bright, a little unreal, pretty.
///
/// The same numbers everywhere: the viewfinder (shaders/lens.frag, from
/// [uniforms]), the photo ([apply]) and video (a LUT, [cube]).
enum FilterGlass {
  /// Gold: warm amber light, blues held back.
  honey(
    'Honey',
    0xFFE8B13A,
    mix: [1.06, 0.03, 0, 0.02, 0.98, 0, 0, 0, 0.80],
    shadows: [0.03, 0.012, -0.02],
    lights: [0.02, 0.01, -0.03],
    saturation: 1.18,
    contrast: 1.02,
    lift: 0.02,
  ),

  /// Orange light and purple shadows, colour turned up.
  sunset(
    'Sunset',
    0xFFF07A3A,
    mix: [1.1, 0, 0, 0, 0.93, 0, 0, 0, 0.8],
    shadows: [0.05, -0.015, 0.065],
    lights: [0.06, 0.03, -0.04],
    saturation: 1.3,
    contrast: 1.06,
    lift: 0.01,
  ),

  /// A soft pink wash, the blacks lifted pink.
  rose(
    'Rose',
    0xFFF08AAE,
    mix: [1.04, 0, 0, 0, 0.91, 0, 0, 0, 1.0],
    shadows: [0.045, 0, 0.035],
    lights: [0.03, -0.008, 0.004],
    saturation: 1.1,
    contrast: 1,
    lift: 0.03,
  ),

  /// Lavender: violet shadows, cool pastel light, dreamy.
  lilac(
    'Lilac',
    0xFFB79AF0,
    mix: [0.9, 0, 0.06, 0, 0.92, 0.04, 0.05, 0, 1.08],
    shadows: [0.02, -0.015, 0.095],
    lights: [-0.025, 0, 0.05],
    saturation: 0.98,
    contrast: 0.98,
    lift: 0.045,
  ),

  /// Teal: greens and shadows turn aqua, skin stays warm.
  lagoon(
    'Lagoon',
    0xFF3EC8BE,
    mix: [0.86, 0, 0.04, 0, 0.97, 0.03, 0, 0.34, 0.84],
    shadows: [-0.03, 0.035, 0.06],
    lights: [0.05, 0.02, -0.02],
    saturation: 1.15,
    contrast: 1.03,
    lift: 0.02,
  );

  const FilterGlass(
    this.label,
    this.swatch, {
    required this.mix,
    required this.shadows,
    required this.lights,
    required this.saturation,
    required this.contrast,
    required this.lift,
  });

  /// Its name on the wheel.
  final String label;

  /// The glass's colour (ARGB), for the wheel and the lens cap.
  final int swatch;

  /// Colour mix, row by row (R, G, B out of R, G, B in).
  final List<double> mix;

  /// Added to the shadows and to the light tones (sRGB units, by
  /// (1 - luma)² and luma²).
  final List<double> shadows, lights;
  final double saturation, contrast;

  /// Blacks lifted to this (0-1).
  final double lift;

  static const _lr = 0.2126, _lg = 0.7152, _lb = 0.0722;

  /// One pixel (sRGB 0-1) through the glass: (r, g, b), not clamped.
  (double, double, double) grade(double r, double g, double b) {
    final l = _lr * r + _lg * g + _lb * b;
    final s = saturation;
    final r1 = l + (r - l) * s, g1 = l + (g - l) * s, b1 = l + (b - l) * s;
    final m = mix;
    var r2 = m[0] * r1 + m[1] * g1 + m[2] * b1;
    var g2 = m[3] * r1 + m[4] * g1 + m[5] * b1;
    var b2 = m[6] * r1 + m[7] * g1 + m[8] * b1;
    final ds = (1 - l) * (1 - l), dl = l * l;
    r2 += shadows[0] * ds + lights[0] * dl;
    g2 += shadows[1] * ds + lights[1] * dl;
    b2 += shadows[2] * ds + lights[2] * dl;
    final k = 1 - lift;
    return (
      lift + (0.5 + (r2 - 0.5) * contrast) * k,
      lift + (0.5 + (g2 - 0.5) * contrast) * k,
      lift + (0.5 + (b2 - 0.5) * contrast) * k,
    );
  }

  /// The photo: an RGB8 buffer, in place.
  void apply(Uint8List data) {
    const inv = 1 / 255;
    for (var i = 0; i + 2 < data.length; i += 3) {
      final (r, g, b) = grade(data[i] * inv, data[i + 1] * inv, data[i + 2] * inv);
      data[i] = (r * 255 + 0.5).clamp(0, 255).toInt();
      data[i + 1] = (g * 255 + 0.5).clamp(0, 255).toInt();
      data[i + 2] = (b * 255 + 0.5).clamp(0, 255).toInt();
    }
  }

  /// Video: the glass as an [n]³ .cube (sRGB in and out; red fastest).
  String cube([int n = 33]) {
    final out = StringBuffer('TITLE "$label filter"\nLUT_3D_SIZE $n\n');
    for (var bi = 0; bi < n; bi++) {
      for (var gi = 0; gi < n; gi++) {
        for (var ri = 0; ri < n; ri++) {
          final (r, g, b) = grade(ri / (n - 1), gi / (n - 1), bi / (n - 1));
          out.writeln(
            '${r.clamp(0.0, 1.0).toStringAsFixed(5)} '
            '${g.clamp(0.0, 1.0).toStringAsFixed(5)} '
            '${b.clamp(0.0, 1.0).toStringAsFixed(5)}',
          );
        }
      }
    }
    return out.toString();
  }

  /// Near enough as one colour matrix (ColorFilter.matrix: 4x5, offsets in
  /// 0-255), where shader filters aren't supported: the tints averaged.
  List<double> get colorMatrix {
    final s = saturation, k = (1 - lift) * contrast;
    const lw = [_lr, _lg, _lb];
    final out = <double>[];
    for (var r = 0; r < 3; r++) {
      final tint = (shadows[r] + lights[r]) / 3;
      for (var c = 0; c < 3; c++) {
        // the mix's row times the saturation matrix's column
        var v = 0.0;
        for (var j = 0; j < 3; j++) {
          v += mix[r * 3 + j] * ((j == c ? s : 0) + (1 - s) * lw[c]);
        }
        out.add(k * v);
      }
      out
        ..add(0)
        ..add(255 * ((1 - lift) * (contrast * tint + 0.5 * (1 - contrast)) + lift));
    }
    return out..addAll([0, 0, 0, 1, 0]);
  }

  /// shaders/lens.frag's uMixR, uMixG, uMixB, uShadows, uLights (uniforms
  /// 7-26): each mix row with saturation, contrast and lift in its fourth.
  List<double> get uniforms => [
    mix[0], mix[1], mix[2], saturation, //
    mix[3], mix[4], mix[5], contrast, //
    mix[6], mix[7], mix[8], lift, //
    shadows[0], shadows[1], shadows[2], 0, //
    lights[0], lights[1], lights[2], 0,
  ];
}
