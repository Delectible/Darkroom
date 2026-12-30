import 'dart:convert';

/// Film Engine 2's stock pack (assets/film_engine/fe2.json), baked by the
/// lab (tool/film_lab/bake.py): every stock already compiled, every glass's
/// tables per stock. Plain data, isolate-safe.
class Fe2Pack {
  Fe2Pack._(
    this.json,
    this.source,
    this.grey,
    this.rec709,
    this.lights,
    this.proxy,
    this.tile,
    this.glass,
    this.stocks,
  );

  factory Fe2Pack.parse(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final g = j['glass'] as Map<String, dynamic>;
    return Fe2Pack._(
      text,
      j['source'] as String,
      _d(j['grey']),
      _v(j['rec709']),
      {for (final e in (j['lights'] as Map<String, dynamic>).entries) e.key: _v(e.value)},
      j['proxy'] as int,
      j['tile'] as int,
      Fe2GlassConst(
        edgeFrom: _d(g['edge_from']),
        glow: _d(g['glow']),
        glowFrom: _d(g['glow_from']),
        glowSize: _d(g['glow_size']),
      ),
      {
        for (final e in (j['stocks'] as Map<String, dynamic>).entries)
          e.key: Fe2Stock._(e.value as Map<String, dynamic>),
      },
    );
  }

  static const asset = 'assets/film_engine/fe2.json';

  /// The text it was parsed from (to hand to an isolate).
  final String json;

  /// Hash of the lab source it was baked from.
  final String source;
  final double grey;
  final List<double> rec709;
  final Map<String, List<double>> lights;
  final int proxy;
  final int tile;
  final Fe2GlassConst glass;
  final Map<String, Fe2Stock> stocks;
}

class Fe2GlassConst {
  const Fe2GlassConst({
    required this.edgeFrom,
    required this.glow,
    required this.glowFrom,
    required this.glowSize,
  });
  final double edgeFrom, glow, glowFrom, glowSize;
}

enum Fe2Type { negative, slide, mono, instant }

class Fe2Camera {
  Fe2Camera._(Map<String, dynamic> j)
    : fixed = j['mode'] == 'fixed',
      aperture = _d(j['aperture']),
      slowest = _d(j['slowest']),
      fastest = _d(j['fastest']),
      smallest = _d(j['smallest']),
      bias = _d(j['bias']),
      lensF50 = _d(j['lens_f50']),
      lensF50Edge = _d(j['lens_f50_edge']),
      vignette = _d(j['vignette']),
      glare = _d(j['glare']),
      glow = _d(j['glow']),
      glowMm = _d(j['glow_mm']),
      lateralCa = _d(j['lateral_ca']),
      distortion = _d(j['distortion']);

  final bool fixed;
  final double aperture,
      slowest,
      fastest,
      smallest,
      bias,
      lensF50,
      lensF50Edge,
      vignette,
      glare,
      glow,
      glowMm;
  final double lateralCa, distortion;
}

class Fe2GlassTable {
  Fe2GlassTable._(Map<String, dynamic> j)
    : mid = _v(j['mid']),
      rim = _v(j['rim']),
      glowTint = _v(j['glow_tint']),
      vivid = _d(j['vivid']),
      monoIr = _d(j['mono_ir']),
      monoGlow = _d(j['mono_glow']),
      paperGamma = j['paper_gamma'] == null ? null : _v(j['paper_gamma']),
      paperT0 = j['paper_t0'] == null ? null : _v(j['paper_t0']),
      tone = j['tone'] == null ? null : [for (final t in j['tone'] as List) _v(t)];

  /// Natural logs of what each (spectrum, layer) pair lets through, in the
  /// middle and at the rim (glass.logs).
  final List<double> mid, rim, glowTint;
  final double vivid, monoIr, monoGlow;

  /// Black and white only: the paper grade and its toe, and the toner
  /// (shadow, highlight colours).
  final List<double>? paperGamma, paperT0;
  final List<List<double>>? tone;
}

class Fe2Stock {
  Fe2Stock._(Map<String, dynamic> j)
    : id = j['id'] as String,
      name = j['name'] as String,
      type = Fe2Type.values.byName(j['type'] as String),
      iso = _d(j['iso']),
      tungsten = j['balance'] == 'tungsten',
      frameMm = _d(j['frame_mm']),
      scanPx = (j['scan_px'] as num).toInt(),
      matrix = _m(j['matrix']),
      monoWeights = _v(j['mono_weights']),
      interimage = _d(j['interimage']),
      inhibit = _m(j['inhibit']),
      gamma = _v(j['gamma']),
      toe = _v(j['toe']),
      toeSoft = _d(j['toe_soft']),
      shoulder = _v(j['shoulder']),
      shoulderSoft = _d(j['shoulder_soft']),
      dmin = _v(j['dmin']),
      dmax = _v(j['dmax']),
      rms = _d(j['rms']),
      grainUm = _v(j['grain_um']),
      fastShare = _d(j['fast_share']),
      fastUntil = _d(j['fast_until']),
      grainShared = _d(j['grain_shared']),
      grainLayers = _v(j['grain_layers']),
      clump = _d(j['clump']),
      mottle = _d(j['mottle']),
      f50 = _v(j['f50']),
      adjacency = _d(j['adjacency']),
      adjacencyUm = _d(j['adjacency_um']),
      halation = _v(j['halation']),
      halationUm = _d(j['halation_um']),
      halationAll = _d(j['halation_all']),
      halationFrom = _v(j['halation_from']),
      halationReach = _v(j['halation_reach']),
      labExposure = _d(j['lab_exposure']),
      labColour = _d(j['lab_colour']),
      labCool = _d(j['lab_cool']),
      labRange = _d(j['lab_range']),
      labGlass = _d(j['lab_glass']),
      paperGamma = _v(j['paper_gamma']),
      paperT0 = _v(j['paper_t0']),
      printGrey = _d(j['print_grey']),
      paperDmin = _d(j['paper_dmin']),
      paperDmax = _d(j['paper_dmax']),
      paperToe = _d(j['paper_toe']),
      paperShoulder = _d(j['paper_shoulder']),
      dyes = _m(j['dyes']),
      mid = _d(j['mid']),
      scanF50 = _d(j['scan_f50']),
      scanSharpen = _d(j['scan_sharpen']),
      scanBlack = _d(j['scan_black']),
      scanWhite = _d(j['scan_white']),
      blackTint = _d(j['black_tint']),
      tint = _v(j['tint']),
      camera = Fe2Camera._(j['camera'] as Map<String, dynamic>),
      glass = {
        for (final e in (j['glass'] as Map<String, dynamic>).entries)
          e.key: Fe2GlassTable._(e.value as Map<String, dynamic>),
      };

  final String id, name;
  final Fe2Type type;
  final double iso;
  final bool tungsten;
  final double frameMm;
  final int scanPx;
  final List<List<double>> matrix, inhibit, dyes;
  final List<double> monoWeights, gamma, toe, shoulder, dmin, dmax, grainUm, grainLayers, f50, halation;
  final List<double> paperGamma, paperT0, tint;
  final double interimage, toeSoft, shoulderSoft, rms, fastShare, fastUntil, grainShared, clump, mottle;
  final double adjacency, adjacencyUm, halationUm, labExposure, labColour, labCool, labRange, labGlass;

  /// The red glow's source: [halationAll] of the ordinary light and all of
  /// the bright light (past [halationFrom]); its three widths.
  final double halationAll;
  final List<double> halationFrom, halationReach;
  final double printGrey, paperDmin, paperDmax, paperToe, paperShoulder, mid;
  final double scanF50, scanSharpen, scanBlack, scanWhite, blackTint;
  final Fe2Camera camera;
  final Map<String, Fe2GlassTable> glass;

  bool get isMono => type == Fe2Type.mono;

  /// Slide and instant film: the picture is the film (density falls with light).
  bool get reversal => type == Fe2Type.slide || type == Fe2Type.instant;

  /// Layers: 1 for black and white, else 3.
  int get layers => isMono ? 1 : 3;
}

double _d(Object? v) => (v! as num).toDouble();
List<double> _v(Object? v) => [for (final x in v! as List) _d(x)];
List<List<double>> _m(Object? v) => [for (final r in v! as List) _v(r)];
