import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_shaders/flutter_shaders.dart';

import '../../features/camera/application/lens_controller.dart';
import '../../features/cameras/domain/camera_spec.dart';
import '../processing/fe2/fe2_engine.dart';
import '../processing/fe2/fe2_look.dart';
import '../processing/crop_math.dart';
import '../processing/film/film_profile.dart';
import '../processing/look_spec.dart';
import 'fe2_viewfinder.dart';
import 'shader_library.dart';
import '../diagnostics/speed_tests.dart';
import '../performance/quality.dart';

/// Applies a camera's look shader to [child] (the live camera texture).
///
/// * Impeller: `ImageFilter.shader` — the engine feeds the child's texture
///   straight into the fragment shader on the raster thread. No readbacks,
///   no per-frame `ui.Image` allocations; the UI thread only bumps uniforms.
/// * Skia fallback: `AnimatedSampler` snapshots the child each frame and
///   draws it through the same shader (slower, identical maths).
///
/// Frame budget: grain / noise re-roll at the look's own cadence (24 fps for
/// film, 18 for Super 8, 15 for the VGA phone, 30 for CCD/tape) on a plain
/// Timer rather than a vsync Ticker, which would re-render the whole scene
/// at 90-120 Hz on modern phones for no visible gain.
class LiveLookPreview extends ConsumerStatefulWidget {
  const LiveLookPreview({
    super.key,
    required this.spec,
    required this.crop,
    required this.child,
    this.grain = GrainStrength.normal,
    this.canvas,
    this.turns = 0,
    this.spin = 0,
    this.spinScale = 1,
  });

  final CameraSpec spec;
  final GrainStrength grain;

  /// Unmasked area of the preview (normalised) — keeps vignette, gate and
  /// grain relative to the frame that will actually be exported.
  final UnitRect crop;

  /// Super 8: the full-gate film strip's area of the preview (CineStrip),
  /// and the viewer's quarter turns so the strip stays upright for them.
  final UnitRect? canvas;
  final int turns;

  /// Super 8: the strip swinging round to a new [turns] (radians clockwise
  /// about the box centre, and its scale). Done in the shader so the strip,
  /// its sprocket hole and the picture turn as one.
  final double spin;
  final double spinScale;
  final Widget child;

  @override
  ConsumerState<LiveLookPreview> createState() => _LiveLookPreviewState();
}

class _LiveLookPreviewState extends ConsumerState<LiveLookPreview> {
  Timer? _timer;
  int _frame = 0;
  int _fps = 0;
  final ValueNotifier<double> _time = ValueNotifier<double>(0);

  /// One shader instance per kind, kept until unmount (at most four).
  final Map<ShaderKind, ui.FragmentShader> _shaders = {};

  ShaderKind get _kind => widget.spec.film != null ? ShaderKind.film : widget.spec.look!.kind;

  int get _targetFps {
    final film = widget.spec.film;
    // (Debug > Speed Tests > Grain at 12 fps)
    if (film != null) {
      return film.isCine ? 18 : (SpeedTests.slowGrain.value || Quality.slowGrain.value ? 12 : 24);
    }
    return switch (widget.spec.look!.kind) {
      ShaderKind.jpegPixel => 15,
      _ => 30,
    };
  }

  void _syncTimer() {
    final fps = _targetFps;
    if (fps == _fps && _timer != null) return;
    _fps = fps;
    _timer?.cancel();
    _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) {
      _frame++;
      _time.value = _frame / _fps;
    });
  }

  // Film Engine 2: its look as a LUT (Fe2Look), for the stock, glass and
  // light; the last one shows while the next builds (the old engine's LUT
  // until the first is ready).
  ui.Image? _fe2Lut;
  Fe2ViewKey? _fe2Shown, _fe2Wanted;
  double _fe2Vignette = 0;
  bool _holdingLight = false;

  void _syncLight(bool fe2) {
    if (fe2 == _holdingLight) return;
    _holdingLight = fe2;
    fe2 ? Fe2LiveLight.hold() : Fe2LiveLight.release();
  }

  void _want(Fe2ViewKey key) {
    if (key == _fe2Wanted) return;
    _fe2Wanted = key;
    unawaited(
      Fe2ViewLuts.get(key).then(
        (img) {
          if (!mounted || key != _fe2Wanted) return img.dispose();
          final old = _fe2Lut;
          setState(() {
            _fe2Lut = img;
            _fe2Shown = key;
          });
          // (after the frame that stops drawing with it)
          if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        },
        onError: (Object _) {
          if (key == _fe2Wanted) _fe2Wanted = _fe2Shown;
        },
      ),
    );
    unawaited(
      Fe2Engine.pack().then((p) {
        final s = p.stocks[key.stock];
        if (s != null && mounted) _fe2Vignette = Fe2Look.vignette(s);
      }, onError: (Object _) {}),
    );
  }

  @override
  void initState() {
    super.initState();
    _syncTimer();
    SpeedTests.slowGrain.addListener(_syncTimer);
    Quality.slowGrain.addListener(_syncTimer);
    Fe2LiveLight.light.addListener(_lightChanged);
    Fe2Engine.changed.addListener(_lightChanged);
  }

  void _lightChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(LiveLookPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  @override
  void dispose() {
    SpeedTests.slowGrain.removeListener(_syncTimer);
    Quality.slowGrain.removeListener(_syncTimer);
    Fe2LiveLight.light.removeListener(_lightChanged);
    Fe2Engine.changed.removeListener(_lightChanged);
    _syncLight(false);
    _fe2Lut?.dispose();
    _timer?.cancel();
    _time.dispose();
    for (final s in _shaders.values) {
      s.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    // Debug > Speed Tests > No Viewfinder Look: the plain feed.
    valueListenable: SpeedTests.noLook,
    builder: (context, off, _) => off ? RepaintBoundary(child: widget.child) : _look(context),
  );

  Widget _look(BuildContext context) {
    final programs = ref.watch(shaderProgramsProvider).value;
    final child = RepaintBoundary(child: widget.child);
    if (programs == null) return child;
    final kind = _kind;
    final shader = _shaders.putIfAbsent(kind, () => programs.looks[kind]!.fragmentShader());

    // Film needs its LUT + the grain tile; show the plain feed for the few
    // milliseconds they take to build.
    final film = widget.spec.film;
    ui.Image? lut, grain;
    double? vignette;
    if (film != null) {
      // Film Engine 2's look (its colour filter glass is in the LUT:
      // GlassPreview leaves the picture plain)
      final glass = ref.watch(filmLensProvider) == LensKind.colorFilter
          ? ref.watch(filterGlassProvider)
          : null;
      final key = Fe2ViewKey.of(widget.spec.id, glass?.name, Fe2LiveLight.light.value);
      _syncLight(key != null);
      if (key != null) _want(key);
      final fe2 = key != null && _fe2Shown?.stock == key.stock ? _fe2Lut : null;
      if (fe2 != null) vignette = _fe2Vignette;
      lut = fe2 ?? ref.watch(filmLutImageProvider(widget.spec.id)).value;
      grain = ref.watch(grainImageProvider).value;
      if (lut == null || grain == null) return child;
    }

    void setUniforms(double t, ui.Size? size) {
      if (film != null) {
        FilmUniforms.apply(
          shader,
          film,
          time: t,
          crop: widget.crop,
          grain: widget.grain,
          fps: _fps.toDouble(),
          lut: lut!,
          grainImage: grain!,
          size: size,
          canvas: widget.canvas,
          turns: widget.turns,
          spin: widget.spin,
          spinScale: widget.spinScale,
          vignette: vignette,
        );
      } else {
        LookUniforms.apply(shader, widget.spec.look!, time: t, crop: widget.crop, size: size);
      }
    }

    if (ui.ImageFilter.isShaderFilterSupported) {
      return ValueListenableBuilder<double>(
        valueListenable: _time,
        child: child,
        builder: (context, t, child) {
          setUniforms(t, null);
          // A fresh filter object per frame: the native filter snapshots the
          // uniforms, so equality changes and the layer re-renders.
          return ImageFiltered(imageFilter: ui.ImageFilter.shader(shader), child: child);
        },
      );
    }

    // Skia: the camera texture updating does not repaint Flutter widgets, so
    // rebuild every tick (a new builder closure makes AnimatedSampler
    // re-snapshot the child).
    return ValueListenableBuilder<double>(
      valueListenable: _time,
      child: child,
      builder: (context, t, child) => AnimatedSampler((image, size, canvas) {
        setUniforms(t, size);
        shader.setImageSampler(0, image);
        canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
      }, child: child!),
    );
  }
}
