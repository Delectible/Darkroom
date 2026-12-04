import 'dart:async';

import '../../../core/diagnostics/probe.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/retro_theme.dart';
import '../../cameras/domain/camera_spec.dart';
import '../application/camera_session_controller.dart';
import '../application/camera_ui_state.dart';
import '../application/capture_controller.dart';
import '../../settings/application/settings_controllers.dart';
import 'body_swap.dart' show BodyYaw;
import 'photo_body.dart';
import 'viewport.dart';
import '../../../core/skins/camera_skins.dart';
import 'launch_picture.dart';
import 'whole_body.dart';
import 'widgets/camera_controls.dart';

/// The camera's face on the live 3D body: the model fitted to the screen
/// (scaled to its width, its middle squeezed or stretched inside the
/// viewfinder to the phone's height), the live viewfinder in its frame, and
/// every control at its place on the model. The controls are the usual
/// widgets; their moving parts move the model's ([LivePart]). Laid out in
/// design dp, scaled to the screen.
class WholeFace extends ConsumerWidget {
  const WholeFace({
    super.key,
    required this.art,
    required this.body,
    required this.mode,
    required this.onSettings,
    required this.onOpenSelector,
    required this.onOpenGallery,
    this.processing,
    this.overlayKey,
  });

  final WholeArt art;
  final WholeBody body;
  final AppMode mode;
  final VoidCallback onSettings;
  final VoidCallback onOpenSelector;
  final VoidCallback onOpenGallery;

  /// The spinner shown while shots are processing (see [ProcessingSpinner]).
  final Widget? processing;

  /// On the layer of widgets over the model (labels, LCD, viewfinder): a
  /// picture of it is laid on the model when it's the other camera.
  final GlobalKey? overlayKey;

  /// The shutter widget's hub (where the render's release sits) relative to
  /// its centre, per kind (see ShutterButton: 104 x 86, face box and hub).
  static Offset shutterHub(CameraSpec spec) {
    if (spec.mode == AppMode.film && !spec.recordsVideo) return const Offset(10.8, 1.7);
    return Offset.zero;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spec = ref.watch(activeSpecProvider);
    final session = ref.watch(cameraSessionProvider);
    final recording = ref.watch(captureControllerProvider).isRecording;
    final lay = body.layout;
    final film = mode == AppMode.film;
    return LayoutBuilder(
      builder: (context, c) {
        final s = c.maxWidth / art.design.width;
        final design = Size(art.design.width, c.maxHeight / s);
        final fit = DesignFit(art, design);
        Widget at(Offset centre, Size size, Widget child) => Positioned(
          left: centre.dx - size.width / 2,
          top: fit.y(centre.dy) - size.height / 2,
          width: size.width,
          height: size.height,
          child: child,
        );
        Offset part(String name) => lay.parts[name]!;
        // The live picture fills the frame's window exactly: film's polished
        // ring is a little inside the screen box, with rounder corners (it
        // overlapped the ring, seen most as the body turned).
        final k = fit.rect(lay.screen).width / lay.screen.width;
        final screen = fit.rect(lay.screen).deflate((film ? _filmWindowIn : 0) * k);
        final windowRadius = (film ? _filmWindowRadius : 3.0) * k;
        // the memo holder's opening / the LCD's window
        final label = fit.rect(lay.label).deflate(film ? 0 : 8);
        final card = film
            ? Rect.fromLTRB(label.left + 8, label.top + 7, label.right - 8, label.bottom - 7)
            : label;
        final live = body.live
          ?..showShutter(spec.recordsVideo)
          ..setFinish(ref.watch(cameraSkinProvider.select((m) => m[mode])));
        // (Not clipped: labels lifted onto the keys' tops sit out from the
        // face, and a flat clip at the face's edge cut off their tops as
        // the body turned. Nothing else reaches past the face.)
        Widget overlay = SizedBox.expand(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: design.width,
            maxWidth: design.width,
            minHeight: design.height,
            maxHeight: design.height,
            child: Transform.scale(
              scale: s,
              alignment: Alignment.topLeft,
              child: WholeScale(
                scale: s,
                child: LiveFaceRoot(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // The live picture in the rendered frame's screen.
                      Positioned.fromRect(
                        rect: screen,
                        child: _RimClip(
                          rim: (film ? _filmRim : _digitalRim) * k,
                          radius: windowRadius,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(windowRadius),
                            child: const Probe('camera.viewfinder', child: CameraViewport()),
                          ),
                        ),
                      ),
                      // Top controls.
                      at(part(film ? 'flash' : 'pill'), const Size(76, 36), const FlashButton()),
                      at(
                        part(film ? 'aspect' : 'pillwide'),
                        const Size(64, 36),
                        AspectButton(
                          onCycle: () =>
                              unawaited(ref.read(cameraSettingsProvider.notifier).cycleAspect(spec.id)),
                        ),
                      ),
                      if (session.hasFrontCamera) ...[
                        at(
                          part('lens') + const Offset(0, 29),
                          const Size(40, 12),
                          // on the film body's top plate / the digital body's shell
                          LensFlipCaption(
                            ink: CameraSkins.byId(
                              mode,
                              ref.watch(cameraSkinProvider.select((m) => m[mode])),
                            ).ink,
                          ),
                        ),
                        at(part('lens'), const Size(40, 40), LensFlipButton(enabled: !recording)),
                      ],
                      at(
                        part(film ? 'menu' : 'pillsmall'),
                        const Size(44, 36),
                        _Settings(mode: mode, onTap: onSettings),
                      ),
                      if (processing != null)
                        at(Offset(part('lens').dx - 40, part('lens').dy), const Size(24, 24), processing!),
                      // Under the viewfinder: the box end in the memo holder /
                      // the LCD, and the zoom rocker.
                      Positioned.fromRect(
                        rect: card,
                        child: StockLabel(onOpen: onOpenSelector),
                      ),
                      // (the widget is the rocker with its ZOOM caption under it)
                      if (!film)
                        at(part('rocker') + const Offset(0, 10), const Size(100, 60), const ZoomRocker()),
                      // Bottom row.
                      at(
                        part(film ? 'print' : 'review'),
                        const Size(64, 64),
                        GalleryButton(onOpen: onOpenGallery),
                      ),
                      // (each kind's face set off by its own hub, inside the button: the
                      // one going out stays put while it fades, its lamp no
                      // longer jumping by the release's offset)
                      at(part('shutter'), const Size(104, 86), const ShutterButton(hubOf: shutterHub)),
                      at(part('tray'), const Size(64, 64), StockButton(onOpen: onOpenSelector)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        // (always: the same tree before and after the model loads, so the
        // viewfinder carries on when it arrives under the launch picture)
        overlay = LiveFace(
          body: body,
          rest: (name) {
            final p = lay.parts[BodyArt.anchorOf(name)] ?? Offset.zero;
            return Offset(p.dx, fit.y(p.dy));
          },
          child: overlay,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            // The model is drawn behind this by the swap stage (SwapBody),
            // posed; without it (no Flutter GPU, tests), a dark body.
            if (live == null && !LaunchPicture.covers(mode)) const ColoredBox(color: Color(0xFF16171A)),
            RepaintBoundary(key: overlayKey, child: overlay),
          ],
        );
      },
    );
  }
}

/// Film: the menu button; digital: the small rubber key with the tune icon.
class _Settings extends ConsumerWidget {
  const _Settings({required this.mode, required this.onTap});

  final AppMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final art = ref.watch(photoBodyProvider(mode));
    if (art == null) return const SizedBox.shrink();
    return mode == AppMode.film
        ? PhotoKey(part: art.part(AppMode.film, 'menu')!, onTap: onTap)
        : PhotoKey(
            part: art.part(AppMode.digital, 'pillsmall')!,
            onTap: onTap,
            child: const Icon(Icons.tune, size: 17, color: Color(0xFFE4E6E9)),
          );
  }
}

/// A small spinner while shots are being processed.
class ProcessingSpinner extends ConsumerWidget {
  const ProcessingSpinner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final processing = ref.watch(captureProcessorProvider).pending;
    return ValueListenableBuilder<int>(
      valueListenable: processing,
      builder: (context, n, _) => n == 0
          ? const SizedBox.shrink()
          : Center(
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6, color: RetroPalette.of(context).accent),
              ),
            ),
    );
  }
}

/// How far the viewfinder's rim stands out of the face (design dp): the
/// rendered frame's inner ring (film: the polished ring, 3.2 x HEIGHTS;
/// digital: the gloss bezel, 2.4 x HEIGHTS; tool/render/blender/whole_body.py).
const _filmRim = 3.2 * 2.6;

/// Film's window (the polished ring's opening, whole_body.py: w - 20 plus
/// its 0.35 bevel each side, corner 7 + 0.35) against the screen box
/// (frame less screenInset 9): this far in, this round.
const _filmWindowIn = 0.65;
const _filmWindowRadius = 7.35;
const _digitalRim = 2.4 * 2.6;

/// The live picture is drawn flat on the face, but the rim round it stands
/// out: as the body turns, the rim's inner edge swings across the picture's
/// edge. Clip the picture in from both sides by that swing so it always
/// stays inside the rendered frame (the far side then shows a sliver of the
/// recess, as a real window would).
class _RimClip extends StatelessWidget {
  const _RimClip({required this.rim, required this.radius, required this.child});

  final double rim;

  /// The picture's corner radius at rest.
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final yaw = BodyYaw.of(context);
    if (yaw.abs() < 1e-3) return child;
    // A point [rim] out of the face lands this far across it. The clipped
    // edges keep the window's round corners (a square cut left sharp
    // corners poking past the model's round ones).
    final inset = rim * math.tan(yaw.abs());
    return ClipRRect(clipper: _SideClip(inset, radius), child: child);
  }
}

class _SideClip extends CustomClipper<RRect> {
  const _SideClip(this.inset, this.radius);

  final double inset;
  final double radius;

  @override
  RRect getClip(Size size) =>
      RRect.fromLTRBR(inset, 0, size.width - inset, size.height, Radius.circular(radius));

  @override
  bool shouldReclip(_SideClip old) => old.inset != inset || old.radius != radius;
}
