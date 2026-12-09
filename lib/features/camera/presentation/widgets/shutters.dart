import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/audio/sfx.dart';
import '../../../../core/diagnostics/perf_recorder.dart';
import '../../../../core/monetization/allowance.dart';
import '../../../cameras/domain/camera_spec.dart';
import '../../application/camera_ui_state.dart';
import '../../application/capture_controller.dart';
import '../body_swap.dart' show BodyYaw;
import '../photo_body.dart';
import '../viewfinder_shut.dart';
import '../../../../core/device/haptics.dart';
import '../../../settings/application/settings_controllers.dart';

/// Bumped every time the shutter fires (on-screen button or volume key), so
/// the button can play its stroke and sound either way.
class ShutterPulse extends Notifier<int> {
  @override
  int build() => 0;

  void fire() => state++;
}

final shutterPulseProvider = NotifierProvider<ShutterPulse, int>(ShutterPulse.new);

/// A press that came too soon (the last shot still being taken): the
/// button bumps, nothing fires.
final shutterBlockedProvider = NotifierProvider<ShutterPulse, int>(ShutterPulse.new);

/// A film camera's wind-on: the lever's stroke, before the next frame.
const _filmWind = Duration(milliseconds: 650);
DateTime? _lastFired;

/// Whether a recording was running when the shutter last fired (so the
/// button cues a stop rather than a start).
bool _pulseRecording = false;

/// Fires the shutter: the button's stroke and sound, then the capture.
void pressShutter(WidgetRef ref) {
  // The camera is still starting (its viewfinder shut): a note, no shot.
  if (ViewfinderShutter.cameraOff && !ref.read(captureControllerProvider).isRecording) {
    Haptics.cue('shutter.cameraOff');
    ViewfinderShutter.noteOff?.call();
    return;
  }
  // Free version out of film / battery: nothing fires, the screen explains.
  if (!ref.read(captureControllerProvider).isRecording) {
    final why = ref.read(allowanceProvider.notifier).check(ref.read(activeSpecProvider));
    if (why != null) {
      Haptics.cue('shutter.limit');
      ref.read(limitHitProvider.notifier).hit(why);
      return;
    }
  }
  // Only as fast as the camera really shoots: while the last shot is still
  // being taken (or, on film, the lever winding on), a press doesn't fire.
  // It isn't ignored either: a dull tick and a little bump of the button
  // (no shutter sound, no stroke), so it never feels like a photo was taken.
  final cap = ref.read(captureControllerProvider);
  final spec = ref.read(activeSpecProvider);
  if (!spec.recordsVideo && cap.countdown == null) {
    final winding =
        spec.mode == AppMode.film && _lastFired != null && DateTime.now().difference(_lastFired!) < _filmWind;
    if (cap.busy || winding) {
      Haptics.cue('shutter.blocked');
      ref.read(shutterBlockedProvider.notifier).fire();
      return;
    }
    _lastFired = DateTime.now();
  }
  PerfRecorder.mark('shutter');
  _pulseRecording = cap.isRecording;
  ref.read(shutterPulseProvider.notifier).fire();
  unawaited(ref.read(captureControllerProvider.notifier).shutter());
}

enum _Kind { digital, film, run }

/// The body's release: a compact's square shutter key (digital), a chrome
/// release in the hub of a film-advance lever that swings on every frame
/// (film), or a red cine RUN button in a lock collar (Super 8). Switching
/// bodies swaps them with a little pop.
class ShutterButton extends ConsumerStatefulWidget {
  const ShutterButton({super.key, this.hubOf});

  /// On the 3D face: where a camera's shutter sits from the button's centre
  /// (the film release is off to one side of the RUN button's place); each
  /// face is set back by it.
  final Offset Function(CameraSpec spec)? hubOf;

  @override
  ConsumerState<ShutterButton> createState() => _ShutterButtonState();
}

class _ShutterButtonState extends ConsumerState<ShutterButton> with TickerProviderStateMixin {
  bool _down = false;

  /// One stroke of the mechanism (lever swing, key travel), 0..1.
  late final AnimationController _stroke = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );

  /// A press too soon: a quick sideways bump of the button.
  late final AnimationController _bump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  @override
  void initState() {
    super.initState();
    for (final s in [Sfx.shutterDigital, Sfx.shutterFilm, Sfx.shutterRun]) {
      unawaited(s.preload());
    }
  }

  /// Sprite sets already decoded (per kind).
  final _cached = <String>{};

  /// Every frame of the body's shutter decoded up front: presses and swaps
  /// never wait on one.
  void _precache(String kind, double span) {
    if (!_cached.add(kind)) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    for (final name in _SpriteShutter.framesOf(kind)) {
      unawaited(precacheImage(_SpriteShutter.provider(name, span, dpr), context));
    }
  }

  @override
  void dispose() {
    _stroke.dispose();
    _bump.dispose();
    super.dispose();
  }

  _Kind _kind(CameraSpec spec) {
    if (spec.mode == AppMode.film) return spec.recordsVideo ? _Kind.run : _Kind.film;
    return _Kind.digital;
  }

  /// The shutter fired: its sound and haptic together (Haptics.cue: the
  /// haptic waits for the sound to start), then the stroke.
  void _fired() {
    final spec = ref.read(activeSpecProvider);
    final kind = _kind(spec);
    final sound = switch (kind) {
      _Kind.digital => Sfx.shutterDigital,
      _Kind.film => Sfx.shutterFilm,
      _Kind.run => Sfx.shutterRun,
    };
    final cue = spec.recordsVideo
        ? (_pulseRecording ? 'record.stop' : 'record.start')
        : (kind == _Kind.film ? 'shutter.film' : 'shutter.digital');
    Haptics.cue(cue, sound: sound, variant: spec.id);
    _stroke.duration = Duration(milliseconds: kind == _Kind.film ? 650 : 220);
    unawaited(_stroke.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(shutterPulseProvider, (_, _) => _fired());
    ref.listen(shutterBlockedProvider, (_, _) => unawaited(_bump.forward(from: 0)));
    final spec = ref.watch(activeSpecProvider);
    final recording = ref.watch(captureControllerProvider).isRecording;
    final kind = _kind(spec);
    final video = spec.recordsVideo;
    final turn = ref.watch(globalSettingsProvider.select((s) => s.controls3d));
    final art = ref.watch(photoBodyProvider(spec.mode));
    switch (kind) {
      case _Kind.digital:
        _precache(video ? 'digitalrec' : 'digital', 96);
      case _Kind.film:
        _precache('film', 138);
      case _Kind.run:
        _precache('run', 108);
    }

    final Widget plain = AnimatedBuilder(
      animation: _stroke,
      builder: (context, _) {
        final t = _stroke.isAnimating ? _stroke.value : 0.0;
        return Transform.translate(
          offset: -(widget.hubOf?.call(spec) ?? Offset.zero),
          child: switch (kind) {
            _Kind.digital => _SpriteShutter(
              kind: video ? 'digitalrec' : 'digital',
              box: const Size(92, 78),
              art: art,
              turns: turn,
              span: 96,
              pressed: _down || (t > 0 && t < 0.6),
              lamp: video
                  ? _Lamp(
                      Offset.zero,
                      0.09,
                      const Color(0xFFFF3B30),
                      lit: recording,
                      height: BodyArt.topOf('rec'),
                      offLens: art == null,
                    )
                  : null,
            ),
            _Kind.film => _SpriteShutter(
              kind: 'film',
              box: const Size(108, 86),
              art: art,
              turns: turn,
              span: 138,
              hub: const Offset(0.6, 0.52),
              // held in through the start of the shot, so a tap (or a volume
              // key) visibly pushes the release in before the lever swings
              pressed: _down || (t > 0 && t < 0.3),
              lever: _leverAngle(t),
            ),
            _Kind.run => _SpriteShutter(
              kind: 'run',
              box: const Size(86, 86),
              art: art,
              turns: turn,
              span: 108,
              pressed: _down || recording,
              lamp: _Lamp(const Offset(0.36, -0.36), 0.05, const Color(0xFFFF453A), lit: recording),
            ),
          },
        );
      },
    );

    // (a press too soon: two quick shakes, settling)
    final Widget face = AnimatedBuilder(
      key: ValueKey(kind),
      animation: _bump,
      child: plain,
      builder: (context, child) {
        final t = _bump.value;
        final dx = _bump.isAnimating ? math.sin(t * math.pi * 4) * (1 - t) * 3.5 : 0.0;
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );

    return Semantics(
      button: true,
      label: video ? (recording ? 'Stop recording' : 'Start recording') : 'Take photo',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) {
          setState(() => _down = false);
          pressShutter(ref);
        },
        child: SizedBox(
          width: 104,
          height: 86,
          child: Center(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutBack,
              switchOutCurve: Curves.easeIn,
              // (the live model swaps its own shutter: one sinks, the other
              // rises; only its lamp fades here)
              // With the live model the face sits under its 3D pose, and an
              // opacity layer would flatten it (the lamp jumped sideways as it
              // faded): fade the lamp's own ink instead.
              transitionBuilder: (child, a) => art != null
                  ? AnimatedBuilder(
                      animation: a,
                      child: child,
                      builder: (_, child) => _LampFade(fade: a.value, child: child!),
                    )
                  : FadeTransition(
                      opacity: a,
                      child: ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(a), child: child),
                    ),
              child: face,
            ),
          ),
        ),
      ),
    );
  }
}

/// The advance lever's turn (radians, clockwise from parked) during a
/// stroke [t]: swings out, then springs home.
double _leverAngle(double t) {
  final swing = t <= 0
      ? 0.0
      : t < 0.45
      ? Curves.easeOut.transform(t / 0.45)
      : 1 - Curves.easeInOutBack.transform(((t - 0.45) / 0.55).clamp(0.0, 1.0));
  return 0.18 + swing * 0.95;
}

/// A recording lamp over the sprite: [at] relative to the hub in sprite
/// spans, [radius] in spans; [lit] while recording (it fades on and off,
/// and is a dark lens when off). [height]: how high it stands off the
/// body, design dp (the live 3D model: on top of the key).
class _Lamp {
  const _Lamp(this.at, this.radius, this.color, {required this.lit, this.height = 0, this.offLens = true});

  final Offset at;
  final double radius;
  final Color color;
  final bool lit;
  final double height;

  /// Draw a dark lens when off (false: the model has its own red dot).
  final bool offLens;
}

/// A shutter drawn from path-traced turntable frames
/// (tool/render/items/shutter.js): the whole button seen with the body
/// turned -48..48 degrees in 12 degree steps. While the body tips during a
/// swap the frame for its angle is shown (neighbours cross-fade), so the
/// button turns as a solid object. The frames already show the button
/// foreshortened, and the body's transform squeezes it again, so the
/// sprite is stretched back by 1/cos(yaw).
///
/// Film's advance-lever stroke (the body is still then) uses the separate
/// base / lever / cap layers, so the lever can swing.
class _SpriteShutter extends StatelessWidget {
  const _SpriteShutter({
    required this.kind,
    required this.box,
    required this.span,
    required this.pressed,
    this.hub = const Offset(0.5, 0.5),
    this.turns = true,
    this.art,
    this.lever,
    this.lamp,
  });

  /// film | run | digital | digitalrec
  final String kind;

  /// Layout size of the button.
  final Size box;

  /// Size of the (square) sprites on screen.
  final double span;

  /// Where the sprites' centre sits in [box] (fractions).
  final Offset hub;
  final bool pressed;

  /// Follow the body's yaw (setting "3D controls"); false keeps it face-on.
  final bool turns;

  /// The photoreal body's art: its own renders of the shutter, in the
  /// body's light (null: the turntable frames in assets/shutters).
  final BodyArt? art;

  /// Film: the lever's turn from parked, radians clockwise; null or parked
  /// when it isn't moving.
  final double? lever;
  final _Lamp? lamp;

  static const step = 12, maxAngle = 48;

  /// Turntable frames in use (false: draw the buttons flat from base / lever
  /// / cap layers; only film's layers are still shipped, for its stroke).
  static const turntable = true;

  static String _base(String kind) => kind == 'digitalrec' ? 'digital-base' : '$kind-base';

  /// Parked lever (matches the renders).
  static const leverRest = 0.18;

  static String asset(String name) => 'assets/shutters/shutter_$name.webp';

  /// Every picture [kind] can show.
  static List<String> framesOf(String kind) => [
    if (turntable) ...[
      for (var a = -maxAngle; a <= maxAngle; a += step) '$kind-all-a$a',
      '$kind-all-down-a0',
    ],
    if (!turntable || kind == 'film') ...[_base(kind), '$kind-cap', '$kind-cap-down'],
    if (kind == 'film') 'film-lever',
  ];

  /// Decoded at the size it's drawn (crisp, and a fraction of the memory).
  static ImageProvider provider(String name, double span, double dpr) =>
      ResizeImage(AssetImage(asset(name)), width: (span * dpr).round(), policy: ResizeImagePolicy.fit);

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final c = Offset(box.width * hub.dx, box.height * hub.dy);
    final yaw = turns ? BodyYaw.of(context) : 0.0;
    Widget sprite(String name, {double opacity = 1, double angle = 0, bool sunk = false}) {
      Widget img = Image(
        image: provider(name, span, dpr),
        width: span,
        height: span,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      );
      if (sunk) {
        // Pressed in: a touch smaller (further away) and in its own shade.
        img = Transform.scale(
          scale: 0.97,
          child: ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              0.86, 0, 0, 0, 0, //
              0, 0.86, 0, 0, 0, //
              0, 0, 0.86, 0, 0, //
              0, 0, 0, 1, 0,
            ]),
            child: img,
          ),
        );
      }
      if (angle != 0) img = Transform.rotate(angle: angle, child: img);
      if (opacity < 1) img = Opacity(opacity: opacity, child: img);
      return Positioned(left: c.dx - span / 2, top: c.dy - span / 2, width: span, height: span, child: img);
    }

    final List<Widget> layers;
    final stroke = lever != null && (lever! - leverRest).abs() > 1e-3;
    final mode = kind == 'film' || kind == 'run' ? AppMode.film : AppMode.digital;
    final art = this.art;
    if (art != null) {
      BodyPart part(String n) => art.part(mode, n)!;
      Widget at(Widget w, BodyPart p) => Positioned(
        left: c.dx - p.canvas.width / 2,
        top: c.dy - p.canvas.height / 2,
        width: p.canvas.width,
        height: p.canvas.height,
        child: w,
      );
      final st = pressed ? 'down' : 'up';
      final name = switch (kind) {
        'film' => 'shutter',
        'run' => 'run',
        'digitalrec' => 'rec',
        _ => 'shutter',
      };
      layers = stroke
          ? [
              // The lever swings under the release's collar.
              at(
                Transform.rotate(angle: lever! - leverRest, child: BodySprite(part('lever'))),
                part('lever'),
              ),
              at(BodySprite(part('release'), state: st), part('release')),
            ]
          : [at(BodySprite(part(name), state: st), part(name))];
    } else if (stroke || !turntable) {
      layers = [
        sprite(_base(kind)),
        if (lever != null) sprite('film-lever', angle: lever! - leverRest),
        sprite(pressed ? '$kind-cap-down' : '$kind-cap', sunk: pressed),
      ];
    } else if (pressed || yaw == 0) {
      layers = [sprite(pressed ? '$kind-all-down-a0' : '$kind-all-a0', sunk: pressed)];
    } else {
      final deg = (yaw * 180 / math.pi).clamp(-maxAngle.toDouble(), maxAngle.toDouble());
      final lo = ((deg / step).floor() * step).clamp(-maxAngle, maxAngle - step);
      final f = ((deg - lo) / step).clamp(0.0, 1.0);
      final turned = [sprite('$kind-all-a$lo'), if (f > 0.02) sprite('$kind-all-a${lo + step}', opacity: f)];
      layers = [
        Positioned.fill(
          child: Transform(
            alignment: Alignment(hub.dx * 2 - 1, hub.dy * 2 - 1),
            transform: Matrix4.diagonal3Values(1 / math.cos(yaw).clamp(0.5, 1.0), 1, 1),
            child: Stack(clipBehavior: Clip.none, children: turned),
          ),
        ),
      ];
    }
    final l = lamp;
    return SizedBox.fromSize(
      size: box,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ...layers,
          if (l != null)
            Positioned(
              left: c.dx + l.at.dx * span - l.radius * span,
              top: c.dy + l.at.dy * span - l.radius * span,
              width: l.radius * 2 * span,
              height: l.radius * 2 * span,
              child: IgnorePointer(
                child: OnTop(
                  height: art != null ? l.height : 0,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: l.lit ? 1 : 0),
                    duration: const Duration(milliseconds: 180),
                    builder: (context, on, _) =>
                        CustomPaint(painter: _LampPainter(l, on, fade: _LampFade.of(context))),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small domed lamp: a dark red lens when off, a hot core with a soft
/// halo when lit ([on] 0..1 between them).
/// How far a shutter face's lamp has faded in while the faces swap.
class _LampFade extends InheritedWidget {
  const _LampFade({required this.fade, required super.child});

  final double fade;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LampFade>()?.fade ?? 1;

  @override
  bool updateShouldNotify(_LampFade old) => old.fade != fade;
}

class _LampPainter extends CustomPainter {
  _LampPainter(this.lamp, this.on, {this.fade = 1});

  final _Lamp lamp;
  final double on;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    if (fade <= 0) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // faded in the canvas, not with a compositing layer (see _LampFade)
    if (fade < 1) {
      canvas.saveLayer(
        Rect.fromCircle(center: c, radius: r * 2.7),
        Paint()..color = Color.fromRGBO(0, 0, 0, fade),
      );
    }
    final col = lamp.color;
    if (on > 0) {
      // halo past the lens (a gradient, no blur pass)
      final halo = r * 2.6;
      canvas.drawCircle(
        c,
        halo,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col.withValues(alpha: 0.55 * on),
              col.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: halo)),
      );
    }
    final off = lamp.offLens ? 1.0 : 0.0;
    final lens = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.35),
          colors: [
            Color.lerp(const Color(0xFF5A1410), const Color(0xFFFFD2C8), on)!,
            Color.lerp(const Color(0xFF2A0705), col, on)!,
            Color.lerp(const Color(0xFF120202), col.withValues(alpha: 0.9), on)!,
          ],
          stops: const [0, 0.45, 1],
        ).createShader(lens)
        ..color = Colors.white.withValues(alpha: math.max(off, on)),
    );
    // a pin of light on the dome
    canvas.drawCircle(
      c + Offset(-r * 0.35, -r * 0.38),
      r * 0.22,
      Paint()..color = Colors.white.withValues(alpha: 0.55 * math.max(off, on)),
    );
    if (fade < 1) canvas.restore();
  }

  @override
  bool shouldRepaint(_LampPainter o) => o.on != on || o.lamp != lamp || o.fade != fade;
}
