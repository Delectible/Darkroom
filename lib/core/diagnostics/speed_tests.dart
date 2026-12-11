import 'package:flutter/widgets.dart';

/// Win98 Help > Debug > Speed Tests: switches that each take one costly
/// piece of drawing away (or change how it's done), to measure what it
/// costs on a phone. While one is on, the Performance Report labels the
/// frames with it ("idle camera [no look]"), so one recording compares the
/// two. They reset when the app restarts.
///
/// Measured and dropped (Pixel 9 Pro): the CRT bulge, Darkroom 98's scan
/// lines, glass, colour filter and rounded screen (no change: it redraws at
/// 117 fps), halation (small; off on low RAM anyway); Quick Launch became
/// the normal launch.
class SpeedTests {
  SpeedTests._();

  /// The 3D body's edges smoothed by a cheap filter (FXAA) instead of
  /// multisampling (MSAA). Always so on low-RAM phones.
  static final cheapEdges = ValueNotifier<bool>(false);

  /// The 3D body drawn at 70% of its size (then scaled up).
  static final small3d = ValueNotifier<bool>(false);

  /// The viewfinder without its film / digital look (the plain feed).
  static final noLook = ValueNotifier<bool>(false);

  /// The film grain moves 12 times a second instead of 24 (each move is a
  /// redraw of the viewfinder, on top of the camera's 30).
  static final slowGrain = ValueNotifier<bool>(false);

  /// Swipes keep the viewfinder live (the camera's stream running under
  /// the moving body) instead of the usual still. On a Pixel the running
  /// camera holds the screen at 60 Hz (107 fps swiping with it stopped);
  /// on a slow tablet it cost most frames (30 fps against 84).
  static final liveSwipe = ValueNotifier<bool>(false);

  /// The camera asked for 60 (or 30) frames a second instead of the
  /// plugin's default (15-30 on the Pixel 9 Pro, where Android then holds
  /// the app to 30-60 Hz while the camera runs: adb, 2.5.21). The camera
  /// reopens when one flips.
  static final cam60 = ValueNotifier<bool>(false);
  static final cam30 = ValueNotifier<bool>(false);

  /// Swipes without the hanging strap (its rope is simulated every frame).
  static final noStrap = ValueNotifier<bool>(false);

  /// The strap redrawn every other frame (still simulated every frame).
  static final strapHalf = ValueNotifier<bool>(false);

  /// Swipes without the 3D models (the face, shadow and strap still move):
  /// what the 3D costs, at the full refresh rate (drawn bodies run at 60).
  static final no3d = ValueNotifier<bool>(false);

  /// The 3D library's own pacing (re-show the last 3D frame while the GPU
  /// is a frame behind) instead of always rendering. Keys may slip on the
  /// body; tells whether the GPU is the limit.
  static final pace3d = ValueNotifier<bool>(false);

  /// The 3D frame drawn straight from the library's texture, without our
  /// copy of it (one GPU copy a frame less).
  static final noCopy = ValueNotifier<bool>(false);

  /// The 3D model rendered every other frame (the last one re-shown between).
  static final half3d = ValueNotifier<bool>(false);

  /// Swipes without the face's widgets (labels, LCD, viewfinder) over the model.
  static final noFace = ValueNotifier<bool>(false);

  /// Swipes without the soft shadow on the desk under each body.
  static final noDeskShadow = ValueNotifier<bool>(false);

  /// The 3D model's size times this (1 = as usual; 3D 70% multiplies too).
  static final scale3d = ValueNotifier<double>(1);

  // ---- the corkboard (each takes one thing off every print, or the board)

  /// The dog-ears drawn live with their blurs, as before 2.5.14.
  static final oldEars = ValueNotifier<bool>(false);

  /// No dog-ears at all (nor the corner cut away under them).
  static final noEars = ValueNotifier<bool>(false);

  /// The dog-ear drawn, the print's corner not cut away under it.
  static final noCornerClip = ValueNotifier<bool>(false);

  /// Prints as plain sheets: no bow, light, yellowing, thumbprint or wandering edge.
  static final noWear = ValueNotifier<bool>(false);

  /// Aged paper without its yellowing (a multiply blend over each print).
  static final noYellowing = ValueNotifier<bool>(false);

  /// Aged paper without its thumbprint (11 thin arcs) and worn corners.
  static final noThumbprint = ValueNotifier<bool>(false);

  /// The sheet's wandering outline not clipped (the paper drawn square).
  static final noSheetClip = ValueNotifier<bool>(false);

  /// No shadows under prints, instants and reels.
  static final noPrintShadows = ValueNotifier<bool>(false);

  /// Prints hang straight (no tilt).
  static final noTilt = ValueNotifier<bool>(false);

  /// No glossy sheen over the pictures.
  static final noSheen = ValueNotifier<bool>(false);

  /// No pins.
  static final noPins = ValueNotifier<bool>(false);

  /// Pictures as flat paper colour (no photo images).
  static final noPhotos = ValueNotifier<bool>(false);

  /// The cork as a flat colour (no texture tiles).
  static final flatCork = ValueNotifier<bool>(false);

  /// No wooden frame round the board.
  static final noWoodFrame = ValueNotifier<bool>(false);

  /// No darkroom strip and Party Roll panel at the top (trays that rock).
  static final noStrips = ValueNotifier<bool>(false);

  // ---- Darkroom 98

  /// The CRT's picture flat (no bulge shader over the whole screen).
  static final noBulge = ValueNotifier<bool>(false);

  /// No resolution pixel blocks (a shader over the whole screen).
  static final noPixels = ValueNotifier<bool>(false);

  /// No colour / brightness / contrast filter (a layer over the whole screen).
  static final noColour = ValueNotifier<bool>(false);

  /// No scan lines (hundreds of thin bars drawn every frame).
  static final noScanLines = ValueNotifier<bool>(false);

  /// No glass (the sheen and dark rim picture over the screen).
  static final noGlass = ValueNotifier<bool>(false);

  /// The screen's rounded corners not clipped.
  static final noScreenClip = ValueNotifier<bool>(false);

  /// No monitor bezel, tube rim or knobs.
  static final noBezel = ValueNotifier<bool>(false);

  /// Pixel icons drawn square by square (up to 256 each, every frame), as
  /// before 2.5.15, instead of from a small picture made once.
  static final oldIcons = ValueNotifier<bool>(false);

  /// Prints' paper shading drawn live in four layers (a multiply blend
  /// among them), as before 2.5.15, instead of one kept picture.
  static final oldPaper = ValueNotifier<bool>(false);

  /// No pixel icons at all.
  static final noIcons = ValueNotifier<bool>(false);

  /// No file thumbnails (flat squares).
  static final noThumbs = ValueNotifier<bool>(false);

  /// The switches, by their label in the report.
  static final Map<String, ValueNotifier<bool>> _named = {
    'cheap edges': cheapEdges,
    '3D 70%': small3d,
    'no look': noLook,
    'slow grain': slowGrain,
    'live vf': liveSwipe,
    'no strap': noStrap,
    'strap half rate': strapHalf,
    'no 3D': no3d,
    'pace 3D': pace3d,
    'no copy': noCopy,
    '3D half rate': half3d,
    'no face': noFace,
    'no desk shadow': noDeskShadow,
    'camera 60 fps': cam60,
    'camera 30 fps': cam30,
    ..._drawing,
  };

  /// Switches read while building or painting: flipping one redraws the
  /// whole app from scratch (as a hot reload does), so they take at once.
  static final Map<String, ValueNotifier<bool>> _drawing = {
    'old ears': oldEars,
    'no ears': noEars,
    'no corner clip': noCornerClip,
    'no wear': noWear,
    'no yellowing': noYellowing,
    'no thumbprint': noThumbprint,
    'no sheet clip': noSheetClip,
    'no shadows': noPrintShadows,
    'no tilt': noTilt,
    'no sheen': noSheen,
    'no pins': noPins,
    'no photos': noPhotos,
    'flat cork': flatCork,
    'no frame': noWoodFrame,
    'no strips': noStrips,
    'no bulge': noBulge,
    'no pixels': noPixels,
    'no colour': noColour,
    'no scan lines': noScanLines,
    'no glass': noGlass,
    'no screen clip': noScreenClip,
    'no bezel': noBezel,
    'old icons': oldIcons,
    'old paper': oldPaper,
    'no icons': noIcons,
    'no thumbs': noThumbs,
  };

  static bool _listening = false;

  /// Starts redrawing everything when a drawing switch flips (called once
  /// before any is used).
  static void watch() {
    if (_listening) return;
    _listening = true;
    Listenable.merge(_drawing.values.toList()).addListener(_redrawAll);
  }

  static void _redrawAll() {
    final binding = WidgetsBinding.instance;
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    binding.rootElement?.visitChildren(mark);
    for (final v in binding.renderViews) {
      v.reassemble();
    }
    binding.scheduleFrame();
  }

  /// Every switch.
  static Iterable<ValueNotifier<bool>> get all => _named.values;

  static void allOff() {
    for (final f in all) {
      f.value = false;
    }
    scale3d.value = 1;
  }

  /// The switch called [name] (its label in the report), or null.
  static ValueNotifier<bool>? byName(String name) => _named[name];

  /// Sets a switch or a number by its label ("3D scale" takes a number):
  /// false if there's none of that name or the value is the wrong kind.
  static bool set(String name, Object? value) {
    if (name == '3D scale') {
      if (value is! num || value <= 0.1 || value > 2) return false;
      scale3d.value = value.toDouble();
      return true;
    }
    final f = _named[name];
    if (f == null || value is! bool) return false;
    f.value = value;
    return true;
  }

  /// [flag]'s label in the report.
  static String nameOf(ValueNotifier<bool> flag) => _named.entries.firstWhere((e) => e.value == flag).key;

  /// Any switch flipped.
  static final Listenable changed = Listenable.merge([..._named.values, scale3d]);

  /// For the report's header.
  static String get summary {
    final t = tag.trim();
    return 'Speed tests on: ${t.isEmpty ? 'none' : t.substring(1, t.length - 1)}';
  }

  /// The switches that are on, for labels ("" when none).
  static String get tag {
    final on = [
      for (final MapEntry(key: name, value: v) in _named.entries)
        if (v.value) name,
      if (scale3d.value != 1) '3D scale ${scale3d.value}',
    ];
    return on.isEmpty ? '' : ' [${on.join(', ')}]';
  }
}
