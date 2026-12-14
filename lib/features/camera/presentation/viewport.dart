import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/sample_feed.dart';

import '../../../core/theme/note_box.dart';
import '../../../core/monetization/allowance.dart';
import '../../../core/monetization/pro.dart';

import '../../../core/device/permissions.dart';
import '../../../core/device/physical_orientation.dart';
import '../../../core/device/upright.dart';
import '../../../core/processing/cine_strip.dart';
import '../../../core/processing/crop_math.dart';
import '../../../core/processing/photo_pipeline.dart';
import '../../../core/providers.dart';
import '../../../core/settings/settings_repository.dart';
import '../../../core/shaders/live_look_preview.dart';
import '../../../core/theme/retro_theme.dart';
import '../../../core/theme/surfaces.dart';
import '../../../core/utils/pixel_font.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../../core/processing/specials.dart';
import '../application/preview_probe.dart';
import '../application/special_controller.dart';
import '../application/camera_session_controller.dart';
import '../application/camera_ui_state.dart';
import '../application/capture_controller.dart';
import '../application/zoom_controller.dart';
import 'digital_keys.dart';
import 'film_dials.dart';
import 'lens_preview.dart';
import 'turn_fade.dart';
import '../../party/presentation/party_viewfinder.dart';
import 'viewfinder_shut.dart';
import '../../../core/device/camera_control.dart' show CameraFrames;

class _UnitRectTween extends Tween<UnitRect> {
  _UnitRectTween({super.end});

  @override
  UnitRect lerp(double t) {
    final a = begin ?? end!, b = end!;
    double l(double x, double y) => x + (y - x) * t;
    return UnitRect(l(a.left, b.left), l(a.top, b.top), l(a.width, b.width), l(a.height, b.height));
  }
}

/// The viewfinder's layout held while it shuts for a new camera.
@immutable
class HeldLayout {
  const HeldLayout(this.spec, this.local, this.previewAspect);

  final CameraSpec spec;
  final CameraLocalSettings local;
  final double previewAspect;
}

final heldLayoutProvider = NotifierProvider<HeldLayoutNotifier, HeldLayout?>(HeldLayoutNotifier.new);

class HeldLayoutNotifier extends Notifier<HeldLayout?> {
  @override
  HeldLayout? build() => null;

  void hold(HeldLayout? layout) => state = layout;
}

/// The viewfinder: shader-filtered live preview, aspect-ratio mask, burned-in
/// timestamp preview, tap-to-focus and the shutter blink.
///
/// Geometry contract (see CropMath): the preview box always has the preview
/// stream's portrait aspect ratio (never cover-cropped), and the unmasked
/// rect is CropMath.previewMask(...). The export uses CropMath.stillCrop(...)
/// with the same inputs, so the saved frame == what's inside the mask.
class CameraViewport extends ConsumerWidget {
  const CameraViewport({super.key});

  /// The strip's quarter turns (box -> its upright frame, where the holes
  /// are on the left) for the phone held [q] quarter turns: sideways as
  /// held, upright turned so the holes run along the top.
  static int stripTurns(int q) => q.isOdd ? q : (q == 0 ? 1 : 3);

  /// The stream's aspect as last drawn (for [HeldLayout]).
  static double get previewAspectNow => _lastPreviewAspect;

  /// The live viewfinder's own layer, for taking a still of it.
  static final snapKey = GlobalKey(debugLabel: 'viewfinder');

  /// A still shown over the viewfinder while the body is tossed: the look
  /// shaders are ImageFilter.shader filters, and under the toss's 3D
  /// transform only their input moves (the Super 8 strip's sprocket hole
  /// slid about on its own). The rest of the body stays live.
  static final freeze = ValueNotifier<ui.Image?>(null);

  /// The live picture keeps running under [freeze] (which is then a fresh
  /// still of it every frame, taken flat: the viewfinder stays live while
  /// the body turns).
  static final liveUnder = ValueNotifier<bool>(false);

  /// Where the viewfinder's shutter is drawn (the camera screen covers
  /// itself under Settings, and draws the shutter over that picture).
  static final shutKey = GlobalKey(debugLabel: 'viewfinder shut');

  /// The stream's aspect ratio last time a camera was open: while it's
  /// closed (behind a panel, mid-swap) the box keeps its shape, so the still
  /// over it isn't squashed.
  static double _lastPreviewAspect = 16 / 9;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(cameraSessionProvider);
    // A new camera of the same kind (another stock, film <-> movie): the
    // viewfinder keeps the old one's shape and marks until it has shut, and
    // opens on the new (see heldLayoutProvider).
    final held = ref.watch(heldLayoutProvider);
    final liveSpec = ref.watch(activeSpecProvider);
    final liveLocal = ref.watch(activeCameraSettingsProvider);
    final spec = held?.spec ?? liveSpec;
    final local = held?.local ?? liveLocal;
    final palette = RetroPalette.of(context);
    final aspect = spec.aspectLocked ? spec.defaultAspect : local.aspect;
    final controller = session.controller;
    final previewAspect = held != null
        ? held.previewAspect
        : (controller != null && controller.value.previewSize != null)
        ? _lastPreviewAspect = controller.value.aspectRatio
        : _lastPreviewAspect;
    // Super 8's strip turns with the phone: upright, a portrait frame with
    // the sprocket holes along the top; sideways, a landscape frame with
    // them on the viewer's left (the frame itself is shot the way it's held).
    final gate = (spec.film?.gate ?? 0) > 0;
    final turns = gate ? stripTurns(uprightQuarterTurns(ref.watch(physicalOrientationProvider))) : 0;
    final target = CropMath.previewMask(
      previewAspect: previewAspect,
      ratio: aspect,
      acrossShortSide: spec.landscapeOnly,
    );
    final strip = (spec.film?.gate ?? 0) > 0
        ? CineStrip.previewCanvas(boxAspect: previewAspect, turns: turns, pictureAspect: aspect.ratio)
        : null;

    // A new ratio: the frame's edges glide to it (a new camera's happens
    // with the viewfinder shut, so it's not seen).
    return TweenAnimationBuilder<UnitRect>(
      tween: _UnitRectTween(end: target),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOutCubic,
      builder: (context, mask, _) =>
          _build(context, ref, session, spec, local, palette, previewAspect, turns, mask, strip),
    );
  }

  Widget _build(
    BuildContext context,
    WidgetRef ref,
    CameraSessionState session,
    CameraSpec spec,
    CameraLocalSettings local,
    RetroPalette palette,
    double previewAspect,
    int turns,
    UnitRect mask,
    UnitRect? strip,
  ) {
    final controller = session.controller;
    // What the viewer sees unmasked: the strip, or just the frame.
    final shown = strip ?? mask;
    return LayoutBuilder(
      builder: (context, box) {
        // The focusing screen's marks: one size whatever the stream's shape
        // (the 16:9 video picture's short side, the smaller of the two).
        ViewfinderShutter.markSide = math.min(box.maxWidth, box.maxHeight * 9 / 16);
        // The dark screen fills the whole space; the camera's picture is
        // scaled so the frame (what's seen) is as big as the space allows,
        // centred. A new ratio or stock only moves the picture (the frame
        // glides), never the screen's own edges.
        final bw = box.maxWidth, bh = box.maxHeight;
        final portrait = 1 / previewAspect; // width / height of the preview box
        var w = bw, h = w / portrait;
        if (h > bh) {
          h = bh;
          w = h * portrait;
        }
        final fit = math.min(bw / math.max(1.0, shown.width * w), bh / math.max(1.0, shown.height * h));
        w *= fit;
        h *= fit;
        final stream = Rect.fromLTWH(
          bw / 2 - (shown.left + shown.width / 2) * w,
          bh / 2 - (shown.top + shown.height / 2) * h,
          w,
          h,
        );
        final maskRect = Rect.fromLTWH(
          stream.left + shown.left * w,
          stream.top + shown.top * h,
          shown.width * w,
          shown.height * h,
        );

        final radius = BorderRadius.circular(spec.mode == AppMode.film ? 6 : 3);
        return SizedBox(
          width: bw,
          height: bh,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                key: snapKey,
                child: ClipRRect(
                  borderRadius: radius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: palette.screen),
                      // Super 8: when the phone turns, the strip swings round into
                      // its new place instead of jumping.
                      _StripTurn(
                        // (the frame keeps its shape now: only the holes
                        // move, no swing)
                        turns: 0,
                        cameraId: spec.id,
                        strip: maskRect.size,
                        builder: (spin, spinScale) {
                          // The live picture turns inside the shader (strip, hole
                          // and image together); the mask with a matching matrix.
                          final Widget maskLayer = IgnorePointer(
                            child: CustomPaint(
                              painter: _AspectMaskPainter(
                                hole: maskRect,
                                shade: palette.screen.withValues(
                                  alpha: spec.mode == AppMode.film ? 0.93 : 0.86,
                                ),
                                frame: spec.mode == AppMode.film
                                    ? palette.screenInk.withValues(alpha: 0.55)
                                    : palette.screenInk.withValues(alpha: 0.8),
                                brackets: spec.mode == AppMode.digital,
                              ),
                            ),
                          );
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              // Under a held still (swap, panel, picker) the live
                              // picture isn't drawn at all: its look shader is the
                              // most expensive thing on screen.
                              Positioned.fromRect(
                                rect: stream,
                                child: ListenableBuilder(
                                  listenable: Listenable.merge([freeze, liveUnder]),
                                  builder: (context, _) => freeze.value != null && !liveUnder.value
                                      ? const SizedBox.expand()
                                      : session.isReady
                                      ? _FocusablePreview(
                                          film: spec.mode == AppMode.film,
                                          controller: controller!,
                                          child: _ColorFx(
                                            child: LensPreview(
                                              crop: mask,
                                              child: LiveLookPreview(
                                                spec: spec,
                                                grain: local.grain,
                                                crop: mask,
                                                canvas: strip,
                                                turns: turns,
                                                spin: spin,
                                                spinScale: spinScale,
                                                child: GlassPreview(
                                                  crop: mask,
                                                  child: Consumer(
                                                    builder: (context, ref, _) {
                                                      ref.watch(sampleFeedProvider);
                                                      return _RotationCorrectedPreview(
                                                        controller: controller,
                                                      );
                                                    },
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        )
                                      : _Standby(session: session),
                                ),
                              ),
                              if (spin == 0 && spinScale == 1)
                                maskLayer
                              else
                                Transform(
                                  alignment: Alignment.center,
                                  transform: Matrix4.rotationZ(spin)
                                    ..scaleByDouble(spinScale, spinScale, 1, 1),
                                  child: maskLayer,
                                ),
                            ],
                          );
                        },
                      ),
                      Positioned.fromRect(
                        rect: maskRect,
                        // In the user's frame: held sideways, the readouts (and the
                        // date, which is burned into the upright photo) follow.
                        child: IgnorePointer(
                          // (each readout stays where it is and turns to
                          // face the viewer: see _HudOverlay)
                          child: _HudOverlay(spec: spec, timestamp: local.timestamp),
                        ),
                      ),
                      const IgnorePointer(child: _ShutterBlink()),
                    ],
                  ),
                ),
              ),
              // Mic / photos still off after the tour: a small note at the
              // foot of the frame (outside the snapshot), one tap to fix.
              Positioned(
                left: maskRect.left,
                width: maskRect.width,
                bottom: bh - maskRect.bottom + 34,
                child: const Center(child: _PermissionNote()),
              ),
              // While the camera is stopped (a toss, Settings, the picker) the
              // viewfinder shuts over the still it stopped on (see [freeze],
              // viewfinder_shut.dart), and opens again over the live picture.
              ClipRRect(
                key: shutKey,
                borderRadius: radius,
                child: ListenableBuilder(
                  listenable: Listenable.merge([freeze, ViewfinderShutter.waking, ViewfinderShutter.shut]),
                  builder: (context, _) => ViewfinderShut(
                    mode: spec.mode,
                    // (the waking still only while the screen is still
                    // waking: open, it's the live picture's place)
                    still:
                        freeze.value ??
                        (ViewfinderShutter.shut.value > 0 && spec.mode == AppMode.digital
                            ? ViewfinderShutter.waking.value
                            : null),
                  ),
                ),
              ),
              // Film: the zoom ring and exposure scale, in the viewfinder
              // (outside the snapshot, over the shutter).
              if (spec.mode == AppMode.film &&
                  (spec.zoom != null ||
                      spec.exposure != null ||
                      spec.special != null ||
                      spec.lenses.length > 1))
                Positioned.fromRect(
                  rect: maskRect,
                  child: FilmDials(key: ValueKey(spec.id), spec: spec),
                ),
              // Digital: the OSD's lens and FX keys.
              if (spec.mode == AppMode.digital && (spec.special != null || spec.lenses.length > 1))
                Positioned.fromRect(
                  rect: maskRect,
                  child: DigitalKeys(key: ValueKey(spec.id), spec: spec),
                ),
              // "Loading film…": over the frame (outside the snapshot), only
              // when you try to use a camera that's still loading.
              Positioned.fromRect(
                rect: maskRect,
                child: const IgnorePointer(child: _CameraNoteView()),
              ),
              // Darkroom Party Roll: the yellow edge and the event's chip
              // (or Rejoin, stepped out), outside the snapshot.
              Positioned.fromRect(rect: maskRect, child: const PartyViewfinderMark()),
            ],
          ),
        );
      },
    );
  }
}

/// A short note over the viewfinder ("Putting in SD card…"): a dark box in
/// the camera's style that fades in, stays a moment and fades out. Shown
/// only when you try to use a camera that's still loading, so a camera left
/// alone never shows it.
class CameraNote {
  CameraNote._();

  static final text = ValueNotifier<String?>(null);
  static int _serial = 0;

  /// Takes it down now (what it was waiting for is done).
  static void hide() {
    _serial++;
    text.value = null;
  }

  /// Shows [note] (again: it stays a moment longer).
  static void show(String note) {
    text.value = note;
    final me = ++_serial;
    Future<void>.delayed(const Duration(milliseconds: 1700), () {
      if (me == _serial) text.value = null;
    });
  }
}

class _CameraNoteView extends StatefulWidget {
  const _CameraNoteView();

  @override
  State<_CameraNoteView> createState() => _CameraNoteViewState();
}

class _CameraNoteViewState extends State<_CameraNoteView> {
  /// Kept while it fades out.
  String _last = '';

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: CameraNote.text,
    builder: (context, note, _) {
      if (note != null) _last = note;
      return AnimatedOpacity(
        opacity: note == null ? 0 : 1,
        duration: Duration(milliseconds: note == null ? 420 : 180),
        curve: Curves.easeOut,
        // (well in from the frame's edges, like the app's other messages)
        child: Consumer(
          builder: (context, ref, _) {
            // (turned to read upright, as the readouts are)
            final q = uprightQuarterTurns(ref.watch(uprightOrientationProvider));
            return LayoutBuilder(
              builder: (context, box) {
                final across = q.isOdd ? box.maxHeight : box.maxWidth;
                return Center(
                  child: TurnFade(
                    quarterTurns: q,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: math.min(300, across * 0.72)),
                      child: NoteBox(text: _last),
                    ),
                  ),
                );
              },
            );
          },
        ),
      );
    },
  );
}

/// Swings the Super 8 viewfinder round when the phone is turned: the new
/// layout starts rotated back to where the old one was (and scaled to its
/// size), then turns and grows into place, so the strip follows the phone
/// instead of snapping. The turn is drawn by film.frag (`uSpin`): a Flutter
/// transform round an ImageFilter.shader only turns its input, which left
/// the shader-drawn sprocket hole behind.
class _StripTurn extends StatefulWidget {
  const _StripTurn({required this.turns, required this.cameraId, required this.strip, required this.builder});

  final int turns;
  final String cameraId;

  /// The strip's size on screen in this layout.
  final Size strip;

  /// Builds the viewfinder turned by (radians clockwise, scale).
  final Widget Function(double spin, double scale) builder;

  @override
  State<_StripTurn> createState() => _StripTurnState();
}

class _StripTurnState extends State<_StripTurn> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  double _fromAngle = 0, _fromScale = 1;

  @override
  void didUpdateWidget(_StripTurn old) {
    super.didUpdateWidget(old);
    if (old.turns == widget.turns || old.cameraId != widget.cameraId) return;
    final delta = (widget.turns - old.turns) % 4; // clockwise quarter turns
    _fromAngle = -(delta == 3 ? -1 : delta) * math.pi / 2;
    final o = old.strip, n = widget.strip;
    _fromScale = delta.isOdd && n.width > 0 && n.height > 0
        ? math.min(o.width / n.height, o.height / n.width).clamp(0.3, 3.0)
        : 1.0;
    _a.forward(from: 0);
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _a,
    builder: (context, _) {
      if (_a.value >= 1) return widget.builder(0, 1);
      final t = Curves.easeInOutCubic.transform(_a.value);
      return widget.builder(_fromAngle * (1 - t), _fromScale + (1 - _fromScale) * t);
    },
  );
}

/// The digital cameras' colour mode (FX), over the viewfinder as it will be
/// in the photo (Specials.colorFx).
class _ColorFx extends ConsumerWidget {
  const _ColorFx({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matrix = Specials.colorMatrix(ref.watch(activeColorFxProvider));
    // (one widget either way: switching the mode doesn't rebuild the picture)
    return ColorFiltered(
      colorFilter: matrix == null
          ? const ColorFilter.mode(Color(0x00000000), BlendMode.dst)
          : ColorFilter.matrix(matrix),
      child: child,
    );
  }
}

/// Rotation contract with camera_android_camerax for a portrait-locked UI.
///
/// The plugin's buildPreview() *subtracts* the quarter turns it assumes the
/// stock CameraPreview widget pre-applied, computed from the **live** device
/// orientation stream (even when capture orientation is locked). We apply
/// exactly that pre-rotation from the same live value so the two cancel out
/// (net rotation == display rotation == 0), but unlike CameraPreview we never
/// flip the box to landscape, which would squash the image in a UI that does
/// not rotate. iOS needs nothing: capture orientation is locked to portrait,
/// so its preview buffer stays portrait.
class _RotationCorrectedPreview extends StatelessWidget {
  const _RotationCorrectedPreview({required this.controller});

  final CameraController controller;

  static int _turns(DeviceOrientation o) => switch (o) {
    DeviceOrientation.portraitUp => 0,
    DeviceOrientation.landscapeRight => 1,
    DeviceOrientation.portraitDown => 2,
    DeviceOrientation.landscapeLeft => 3,
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CameraValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        if (!value.isInitialized) return const SizedBox.shrink();
        // (its own layer, so the probe can read the raw frames)
        // (Debug > Sample Viewfinder: a chosen picture instead of the feed)
        final sample = ProviderScope.containerOf(context, listen: false).read(sampleFeedProvider);
        if (sample != null) {
          return RepaintBoundary(
            key: PreviewProbe.key,
            child: Image.file(File(sample), fit: BoxFit.cover, gaplessPlayback: true),
          );
        }
        final preview = RepaintBoundary(key: PreviewProbe.key, child: controller.buildPreview());
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
          // iPhone frames come portrait (the capture orientation is locked);
          // if a phone sends them landscape anyway, turn them upright here
          // instead of squashing them into the portrait frame.
          return ValueListenableBuilder<bool?>(
            valueListenable: CameraFrames.portrait,
            builder: (context, portrait, _) =>
                portrait == false ? RotatedBox(quarterTurns: 1, child: preview) : preview,
          );
        }
        if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return preview;
        return RotatedBox(quarterTurns: _turns(value.deviceOrientation), child: preview);
      },
    );
  }
}

class _FocusablePreview extends StatefulWidget {
  const _FocusablePreview({required this.controller, required this.child, required this.film});

  final CameraController controller;
  final Widget child;

  /// Film: the focusing screen's microprism ring tightening to a dot;
  /// digital: AF brackets that snap in and go green when focus locks.
  final bool film;

  @override
  State<_FocusablePreview> createState() => _FocusablePreviewState();
}

class _FocusablePreviewState extends State<_FocusablePreview> with SingleTickerProviderStateMixin {
  Offset? _point;

  // The mark's clock: it holds (hunting) until the camera says focus is done,
  // then locks and fades.
  late final _tick = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  final _since = Stopwatch();
  double? _lockedAt;
  bool _ok = false;
  int _serial = 0;

  /// The camera never answering: the mark gives up after this.
  static const _giveUp = Duration(milliseconds: 1500);

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  double get _now => _since.elapsedMicroseconds / 1e6;

  void _lock(int serial, {required bool ok}) {
    if (!mounted || serial != _serial || _lockedAt != null) return;
    // (the snap-in plays out first)
    _lockedAt = math.max(_now, 0.22);
    _ok = ok;
  }

  Future<void> _onTap(TapUpDetails d, BoxConstraints box) async {
    final c = widget.controller;
    if (!c.value.isInitialized) return;
    final n = Offset(
      (d.localPosition.dx / box.maxWidth).clamp(0.0, 1.0),
      (d.localPosition.dy / box.maxHeight).clamp(0.0, 1.0),
    );
    final me = ++_serial;
    setState(() => _point = d.localPosition);
    _lockedAt = null;
    _since
      ..reset()
      ..start();
    _tick.repeat();
    unawaited(Future<void>.delayed(_giveUp, () => _lock(me, ok: false)));
    try {
      if (c.value.focusPointSupported) await c.setFocusPoint(n);
      if (c.value.exposurePointSupported) await c.setExposurePoint(n);
      _lock(me, ok: c.value.focusPointSupported);
    } on CameraException {
      _lock(me, ok: false); // not supported on this lens
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = RetroPalette.of(context).screenInk;
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _onTap(d, box),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (_point != null)
              IgnorePointer(
                child: CustomPaint(
                  painter: _FocusMark(
                    repaint: _tick,
                    at: _point!,
                    film: widget.film,
                    ink: ink,
                    now: () => _now,
                    lockedAt: () => _lockedAt,
                    ok: () => _ok,
                    done: () {
                      if (_tick.isAnimating) _tick.stop();
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FocusMark extends CustomPainter {
  _FocusMark({
    required Listenable repaint,
    required this.at,
    required this.film,
    required this.ink,
    required this.now,
    required this.lockedAt,
    required this.ok,
    required this.done,
  }) : super(repaint: repaint);

  final Offset at;
  final bool film;
  final Color ink;
  final double Function() now;
  final double? Function() lockedAt;
  final bool Function() ok;
  final void Function() done;

  static const _amber = Color(0xFFE0A43C);
  static const _lock = Color(0xFF78DC6E);
  static double _ease(double v) => 1 - math.pow(1 - v.clamp(0.0, 1.0), 3).toDouble();

  @override
  void paint(Canvas canvas, Size size) {
    final s = now();
    final l = lockedAt();
    final since = l == null ? null : s - l; // seconds since it locked
    if (since != null && since > 1.15) {
      // (after this frame: nothing more to draw)
      WidgetsBinding.instance.addPostFrameCallback((_) => done());
      return;
    }
    final fade = since == null ? 1.0 : (since > 0.75 ? (1 - (since - 0.75) / 0.4).clamp(0.0, 1.0) : 1.0);
    if (film) {
      // shimmering while it hunts, tightening to a dot once sharp
      final p = since == null ? 0.0 : _ease(since / 0.4);
      final r = 26 - 15 * p;
      final intro = _ease(s / 0.2);
      const n = 28;
      for (var i = 0; i < n; i++) {
        final ang = s * 2.5 + i * math.pi * 2 / n;
        final shimmer = 0.35 + 0.65 * (math.sin(ang * 3 + s * 9)).abs() * (1 - p);
        final d = Offset(math.cos(ang), math.sin(ang));
        canvas.drawLine(
          at + d * (r - 3),
          at + d * r,
          Paint()
            ..color = ink.withValues(alpha: intro * fade * (0.35 + 0.5 * shimmer))
            ..strokeWidth = 1.2
            ..strokeCap = StrokeCap.round,
        );
      }
      if (ok()) canvas.drawCircle(at, 2.4, Paint()..color = _amber.withValues(alpha: fade * p));
      return;
    }
    // brackets: snap in, hold while it hunts; on lock blink once and go
    // green (white if it couldn't focus), then fade
    if (since != null && since > 0.05 && since < 0.17) return;
    final half = 30 * (1 + 0.5 * (1 - _ease(s / 0.18)));
    const arm = 10.0;
    final color = (since != null && ok() ? _lock : ink).withValues(alpha: fade);
    final shade = Paint()
      ..color = const Color(0xFF000000).withValues(alpha: 0.45 * fade)
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final q in const [Offset(-1, -1), Offset(1, -1), Offset(-1, 1), Offset(1, 1)]) {
      final c = at + q * half;
      final path = Path()
        ..moveTo(c.dx - q.dx * arm, c.dy)
        ..lineTo(c.dx, c.dy)
        ..lineTo(c.dx, c.dy - q.dy * arm);
      canvas
        ..drawPath(path, shade)
        ..drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(_FocusMark old) => old.at != at || old.film != film || old.ink != ink;
}

class _Standby extends ConsumerWidget {
  const _Standby({required this.session});

  final CameraSessionState session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = RetroPalette.of(context);
    final (label, action) = switch (session.status) {
      SessionStatus.permissionDenied => (
        'Darkroom needs the camera to take pictures. Nothing leaves your phone.',
        'Allow camera',
      ),
      SessionStatus.error => (session.message ?? 'Camera error', 'Retry'),
      SessionStatus.noCamera => ('No camera on this device', null),
      _ => ('', null),
    };
    // Starting: nothing (the viewfinder is shut over it until the picture
    // is live; a spinner would only keep redrawing under it).
    if (action == null && label.isEmpty) return const SizedBox.expand();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.screenInk),
            ),
            if (action != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () async {
                  // Denied: ask again, or (once the phone won't ask) open
                  // the app's settings page; coming back reopens it.
                  if (session.status == SessionStatus.permissionDenied) {
                    await ref.read(missingPermissionsProvider.notifier).fix(Perm.camera);
                  }
                  ref.read(cameraSessionProvider.notifier).retry();
                },
                style: OutlinedButton.styleFrom(foregroundColor: palette.screenInk),
                child: Text(action),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Mic is off · Allow": the permissions the camera can live without but
/// shouldn't, still missing after the first-run tour. Tap: ask again, or
/// the app's settings page once the phone won't ask.
class _PermissionNote extends ConsumerWidget {
  const _PermissionNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final missing = ref.watch(missingPermissionsProvider);
    final mic = missing.contains(Perm.microphone), photos = missing.contains(Perm.photos);
    if (!mic && !photos) return const SizedBox.shrink();
    final ready = ref.watch(cameraSessionProvider.select((s) => s.isReady));
    final onboarded = ref.read(sharedPrefsProvider).getBool(PrefKeys.onboarded) ?? false;
    if (!onboarded || !ready) return const SizedBox.shrink();
    final what = mic && photos
        ? 'Mic and photos are off'
        : mic
        ? 'Mic is off: videos are silent'
        : "Photos are off: can't save";
    return Semantics(
      button: true,
      label: '$what. Allow',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          final n = ref.read(missingPermissionsProvider.notifier);
          if (mic && !await n.fix(Perm.microphone)) return;
          if (photos) await n.fix(Perm.photos);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xCC1B1B1B),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x55FFFFFF), width: 0.6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                mic ? Icons.mic_off_rounded : Icons.photo_library_outlined,
                size: 13,
                color: const Color(0xFFFFC857),
              ),
              const SizedBox(width: 6),
              Text(what, style: const TextStyle(color: Color(0xFFEDEDED), fontSize: 11.5)),
              const SizedBox(width: 8),
              const Text(
                'Allow',
                style: TextStyle(color: Color(0xFFFFC857), fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AspectMaskPainter extends CustomPainter {
  _AspectMaskPainter({required this.hole, required this.shade, required this.frame, required this.brackets});

  final Rect hole;
  final Color shade;
  final Color frame;
  final bool brackets;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(hole);
    canvas.drawPath(path, Paint()..color = shade);
    final line = Paint()
      ..color = frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    if (!brackets) {
      // Rangefinder-style bright-line frame.
      canvas.drawRect(hole.deflate(6), line);
      final c = hole.center;
      canvas.drawCircle(c, 10, line..strokeWidth = 1);
      return;
    }
    final l = math.min(hole.width, hole.height) * 0.08;
    final r = hole.deflate(8);
    for (final (corner, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawLine(corner, corner + Offset(l * dx, 0), line);
      canvas.drawLine(corner, corner + Offset(0, l * dy), line);
    }
  }

  @override
  bool shouldRepaint(_AspectMaskPainter old) =>
      old.hole != hole || old.shade != shade || old.frame != frame || old.brackets != brackets;
}

/// Frames already exposed on the current roll / pack of [FilmRoll].
final _filmFrameProvider = FutureProvider.family<int, FilmRoll>((ref, roll) async {
  ref.watch(filmItemsProvider); // re-read after every capture
  final v = await ref.read(appDatabaseProvider).getValue('counter.${roll.counter}');
  return (int.tryParse(v ?? '') ?? 0) % roll.frames;
});

/// Film-body counters: the next frame on the roll, or the footage left in a
/// Super 8 cartridge (it counts down while recording).
class _FilmCounter extends ConsumerWidget {
  const _FilmCounter({required this.spec, required this.color});

  final CameraSpec spec;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capture = ref.watch(captureControllerProvider);
    final pro = ref.watch(proProvider);
    final today = ref.watch(allowanceProvider).at(AllowanceNotifier.now());
    final blocked = pro ? null : today.check(spec);
    // Another stock's roll is in the camera (today's or yesterday's).
    final elsewhere = !pro && today.stock != null && today.stock != spec.id && blocked != Blocked.outOfFilm;
    String text;
    if (spec.recordsVideo) {
      final elapsed = capture.isRecording ? DateTime.now().difference(capture.recordingSince!).inSeconds : 0;
      if (capture.isRecording) ref.watch(secondTickerProvider);
      // 50 ft cartridge, 4 seconds per foot at 18 fps (the free version's
      // daily cartridge is shorter).
      final length = pro ? spec.videoMaxSeconds : today.left(spec);
      final feet = ((length - elapsed) / 4).ceil().clamp(0, 50);
      text = blocked == Blocked.proOnly ? 'PRO' : (elsewhere ? 'NOT LOADED' : '$feet FT');
    } else if (!pro) {
      final left = today.left(spec);
      text = switch (blocked) {
        Blocked.outOfFilm => 'NO FILM',
        Blocked.proOnly => 'PRO',
        _ when elsewhere => 'NOT LOADED',
        _ => spec.roll.countsDown ? '$left LEFT' : 'FRAME ${Allowance.sizeOf(spec) - left + 1}',
      };
    } else {
      final roll = spec.roll;
      final shots = ref.watch(_filmFrameProvider(roll)).value ?? 0;
      text = roll.countsDown ? '${roll.frames - shots} LEFT' : 'FRAME ${shots + 1}';
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      // (lined up on their left, as the counter is pinned: centred, the new
      // word shifted over once the old, longer one had gone)
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
      transitionBuilder: (c, a) => ClipRect(
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.9), end: Offset.zero).animate(a),
          child: FadeTransition(opacity: a, child: c),
        ),
      ),
      child: Text(
        text,
        key: ValueKey(text),
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 2),
      ),
    );
  }
}

/// In-frame readouts: REC timer, LCD status line, frame counter, timestamp
/// preview.
class _HudOverlay extends ConsumerWidget {
  const _HudOverlay({required this.spec, required this.timestamp});

  final CameraSpec spec;
  final bool timestamp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = RetroPalette.of(context);
    final capture = ref.watch(captureControllerProvider);
    final flash = ref.watch(activeFlashProvider);
    final digital = spec.mode == AppMode.digital;
    // Held sideways (or upside down) every readout keeps its place in the
    // frame and turns to read upright, as the dials and keys do: laid out
    // again for the viewer, they moved into the controls' corners.
    final q = uprightQuarterTurns(ref.watch(uprightOrientationProvider));
    // (blending round as the phone turns)
    Widget turn(Widget w, [Alignment at = Alignment.center]) =>
        TurnFade(quarterTurns: q, alignment: at, child: w);

    return LayoutBuilder(
      builder: (context, box) {
        final short = math.min(box.maxWidth, box.maxHeight);
        return Stack(
          children: [
            if (digital)
              Positioned(
                left: 12,
                top: 10,
                child: turn(
                  PixelText(
                    '${switch (flash) {
                      FlashSetting.auto => 'FLASH A',
                      FlashSetting.on => 'FLASH *',
                      FlashSetting.off => 'FLASH -',
                    }}  ${spec.badge}',
                    dot: 1.6,
                    color: palette.screenInk,
                  ),
                  Alignment.topLeft,
                ),
              ),
            if (!digital)
              Positioned(
                left: 12,
                bottom: 10,
                child: turn(
                  _FilmCounter(spec: spec, color: palette.screenInk.withValues(alpha: 0.85)),
                  Alignment.bottomLeft,
                ),
              ),
            // Film (Super 8) just runs its footage counter down: no REC badge.
            if (capture.isRecording && digital)
              Positioned(
                right: 12,
                top: 10,
                child: turn(
                  _RecTimer(since: capture.recordingSince!, color: palette.danger),
                  Alignment.topRight,
                ),
              ),
            // The zoom bar where the tape puts it: centred a little below the
            // top of the picture as it's held, so sideways it runs along the
            // frame's upper long edge (it sat on the portrait top, which held
            // sideways is a side), as long as the tape's (42% of the width).
            if (digital && spec.zoom != null)
              _zoomAt(
                box,
                q,
                turn(
                  _ZoomIndicator(
                    bar: spec.recordsVideo,
                    short: short,
                    track: (q.isOdd ? box.maxHeight : box.maxWidth) * 0.42,
                  ),
                ),
              ),
            if (timestamp && spec.supportsTimestamp)
              Positioned(
                right: spec.timestampStyle == TimestampStyle.phone ? 4 : box.maxWidth * 0.05,
                bottom: spec.timestampStyle == TimestampStyle.phone ? 4 : box.maxHeight * 0.05,
                child: turn(
                  _TimestampPreview(style: spec.timestampStyle, short: short),
                  Alignment.bottomRight,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// [child] centred along the edge that's the top of the picture as held
/// ([q] quarter turns), 12% of the picture's height in from it.
Widget _zoomAt(BoxConstraints box, int q, Widget child) {
  final inset = (q.isOdd ? box.maxWidth : box.maxHeight) * 0.12;
  final c = Center(child: child);
  return switch (q % 4) {
    1 => Positioned(top: 0, bottom: 0, right: inset, child: c),
    2 => Positioned(left: 0, right: 0, bottom: inset, child: c),
    3 => Positioned(top: 0, bottom: 0, left: inset, child: c),
    _ => Positioned(left: 0, right: 0, top: inset, child: c),
  };
}

/// Shows while the zoom motor runs and briefly after: a sliding W-T bar on
/// the camcorder's OSD, a plain "2.4X" readout on the stills cameras.
class _ZoomIndicator extends ConsumerStatefulWidget {
  const _ZoomIndicator({required this.bar, required this.short, required this.track});

  final bool bar;
  final double short;

  /// The W-T track's length.
  final double track;

  @override
  ConsumerState<_ZoomIndicator> createState() => _ZoomIndicatorState();
}

class _ZoomIndicatorState extends ConsumerState<_ZoomIndicator> {
  Timer? _hide;
  bool _visible = false;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ZoomState>(zoomProvider, (prev, next) {
      if (next.changedAt == prev?.changedAt) return;
      _hide?.cancel();
      if (!_visible) setState(() => _visible = true);
      if (next.direction == 0) {
        _hide = Timer(const Duration(milliseconds: 1500), () {
          if (mounted) setState(() => _visible = false);
        });
      }
    });
    final zoom = ref.watch(zoomProvider);
    final dot = math.max(1.2, widget.short / 170);
    return AnimatedOpacity(
      opacity: _visible && zoom.canZoom ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: widget.bar
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PixelText('W', dot: dot, color: Colors.white, shadow: Colors.black),
                SizedBox(width: dot * 3),
                CustomPaint(
                  size: Size(widget.track, dot * 7),
                  painter: _ZoomBarPainter(fraction: zoom.fraction, dot: dot),
                ),
                SizedBox(width: dot * 3),
                PixelText('T', dot: dot, color: Colors.white, shadow: Colors.black),
              ],
            )
          : PixelText(
              '${zoom.level.toStringAsFixed(1)}X',
              dot: dot,
              color: Colors.white,
              shadow: Colors.black,
            ),
    );
  }
}

/// Camcorder OSD zoom track: tick marks and a solid slider block.
class _ZoomBarPainter extends CustomPainter {
  _ZoomBarPainter({required this.fraction, required this.dot});

  final double fraction;
  final double dot;

  @override
  void paint(Canvas canvas, Size size) {
    void draw(Offset o, Color c) {
      final p = Paint()..color = c;
      final midY = size.height / 2;
      canvas.drawRect(Rect.fromLTWH(o.dx, midY - dot / 2 + o.dy, size.width, dot), p);
      const ticks = 10;
      for (var i = 0; i <= ticks; i++) {
        final x = (size.width - dot) * i / ticks;
        final h = i == 0 || i == ticks ? size.height : size.height * 0.55;
        canvas.drawRect(Rect.fromLTWH(x + o.dx, midY - h / 2 + o.dy, dot, h), p);
      }
      final bx = (size.width - dot * 3) * fraction.clamp(0.0, 1.0);
      canvas.drawRect(Rect.fromLTWH(bx + o.dx, o.dy, dot * 3, size.height), p);
    }

    draw(Offset(dot * 0.7, dot * 0.7), Colors.black);
    draw(Offset.zero, Colors.white);
  }

  @override
  bool shouldRepaint(_ZoomBarPainter old) => old.fraction != fraction || old.dot != dot;
}

class _TimestampPreview extends ConsumerWidget {
  const _TimestampPreview({required this.style, required this.short});

  final TimestampStyle style;
  final double short;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Ticks once a second so the camcorder OSD clock runs live.
    final now = ref.watch(secondTickerProvider).value ?? DateTime.now();
    return switch (style) {
      TimestampStyle.ledDate => PixelText(
        TimestampFormat.ledDate(now),
        dot: math.max(1, short / 170),
        color: const Color(0xFFFF9C30),
        glow: const Color(0xFFFF5000),
      ),
      TimestampStyle.phone => PixelText(
        TimestampFormat.phone(now),
        dot: math.max(1, short / 220),
        color: Colors.white,
        shadow: Colors.black87,
      ),
      TimestampStyle.camcorderOsd => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final line in TimestampFormat.camcorder(now)) ...[
            PixelText(line, dot: math.max(1, short / 150), color: Colors.white, shadow: Colors.black),
            SizedBox(height: math.max(1, short / 150) * 3),
          ],
        ],
      ),
      TimestampStyle.none => const SizedBox.shrink(),
    };
  }
}

class _RecTimer extends StatefulWidget {
  const _RecTimer({required this.since, required this.color});

  final DateTime since;
  final Color color;

  @override
  State<_RecTimer> createState() => _RecTimerState();
}

class _RecTimerState extends State<_RecTimer> {
  late final Timer _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = DateTime.now().difference(widget.since);
    final blink = DateTime.now().millisecond < 500;
    final mm = d.inMinutes.toString().padLeft(2, '0');
    final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: blink ? 1 : 0.2,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 6),
        PixelText('REC $mm:$ss', dot: 1.8, color: Colors.white, shadow: Colors.black),
      ],
    );
  }
}

/// Instant shutter feedback: a white pop when the flash fires, otherwise a
/// fast blackout like a leaf shutter. Triggered by the shutter counter, i.e.
/// on the tap itself, not when the capture returns.
class _ShutterBlink extends ConsumerStatefulWidget {
  const _ShutterBlink();

  @override
  ConsumerState<_ShutterBlink> createState() => _ShutterBlinkState();
}

class _ShutterBlinkState extends ConsumerState<_ShutterBlink> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  bool _white = false;

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CaptureState>(captureControllerProvider, (prev, next) {
      if (prev != null && next.shutterCount != prev.shutterCount) {
        _white = next.flashFired;
        _a.forward(from: 0);
      }
    });
    return AnimatedBuilder(
      animation: _a,
      builder: (context, _) {
        final v = _a.isAnimating ? (1 - (2 * _a.value - 1).abs()) : 0.0;
        if (v <= 0) return const SizedBox.shrink();
        return ColoredBox(color: (_white ? Colors.white : Colors.black).withValues(alpha: v * 0.9));
      },
    );
  }
}
