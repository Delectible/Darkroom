import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device/haptics.dart';
import '../../../core/device/physical_orientation.dart';
import '../../../core/device/upright.dart';
import '../../../core/processing/filter_glass.dart';
import '../../../core/theme/retro_theme.dart';
import '../../../core/theme/surfaces.dart';
import '../../cameras/domain/camera_spec.dart';
import '../application/capture_controller.dart';
import '../application/lens_controller.dart';
import 'camera_specials.dart';
import 'film_dials.dart' show LensCap;
import 'turn_fade.dart';
import 'viewfinder_shut.dart';
import 'viewport.dart' show CameraNote;

/// The digital viewfinder's two keys, drawn like the rest of its OSD: the
/// conversion lens (under the flash readout, top left; it opens the same
/// tray of lens caps as film) and the special (FX colour modes on the
/// stills cameras, FADE on the camcorders; top right, out of the way of
/// the REC timer while recording). With the Colour filter lens on, the
/// OSD's colour menu down the left edge picks its filter ([_FilterReel]).
class DigitalKeys extends ConsumerStatefulWidget {
  const DigitalKeys({super.key, required this.spec});

  final CameraSpec spec;

  @override
  ConsumerState<DigitalKeys> createState() => _DigitalKeysState();
}

class _DigitalKeysState extends ConsumerState<DigitalKeys> {
  bool _tray = false;

  @override
  Widget build(BuildContext context) {
    final palette = RetroPalette.of(context);
    final lens = ref.watch(filmLensProvider);
    final lenses = lensesFor(
      widget.spec,
      ref.watch(ultraWideProvider),
      tele: ref.watch(teleProvider)?.has == true,
    );
    final chip = CameraSpecials.chip(ref, widget.spec);
    final recording = ref.watch(captureControllerProvider.select((s) => s.isRecording));
    // Held sideways or upside down the keys stay put and their words turn
    // upright; the lens key steps out from under the flash readout (which
    // runs down the left edge then).
    final q = uprightQuarterTurns(ref.watch(uprightOrientationProvider));
    return AnimatedBuilder(
      // (gone while the screen sleeps)
      animation: ViewfinderShutter.shut,
      builder: (context, child) =>
          Opacity(opacity: (1 - ViewfinderShutter.shut.value).clamp(0.0, 1.0), child: child),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (lens == LensKind.colorFilter)
            Positioned(
              left: 4,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _FilterReel(ink: palette.screenInk, turns: q),
              ),
            ),
          if (widget.spec.lenses.length > 1)
            AnimatedPositioned(
              duration: TurnFade.duration,
              curve: Curves.easeInOutCubic,
              left: q.isOdd ? 26 : 6,
              top: q.isOdd ? 4 : 26,
              child: _Key(
                turns: q,
                corner: Alignment.topLeft,
                text: lens.mark,
                on: lens != LensKind.standard || _tray,
                ink: palette.screenInk,
                label: '${lens.label} lens',
                onTap: () {
                  unawaited(Haptics.selectionClick());
                  setState(() => _tray = !_tray);
                },
              ),
            ),
          if (widget.spec.special != null && !recording)
            Positioned(
              right: 6,
              top: 4,
              child: _Key(
                turns: q,
                corner: Alignment.topRight,
                text: chip.text,
                on: chip.on,
                ink: palette.screenInk,
                label: widget.spec.special!.label,
                onTap: () => CameraSpecials.press(ref, widget.spec),
              ),
            ),
          if (lenses.length > 1)
            Positioned(
              left: 0,
              right: 0,
              top: 58,
              height: 74,
              child: IgnorePointer(
                ignoring: !_tray,
                child: AnimatedSlide(
                  offset: _tray ? Offset.zero : const Offset(0, -0.12),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _tray ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          for (final l in lenses)
                            TurnFade(
                              quarterTurns: q,
                              child: LensCap(
                                lens: l,
                                on: l == lens,
                                onTap: () {
                                  unawaited(Haptics.lightImpact());
                                  if (l != lens) LensChange.request(ref, l);
                                  CameraNote.show(l.label);
                                  Future<void>.delayed(const Duration(milliseconds: 180), () {
                                    if (mounted) setState(() => _tray = false);
                                  });
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The Colour filter lens on a digital camera: the OSD's colour menu, a
/// reel of the five filters in the pixel font down the left edge, the one
/// on highlighted between two arrows. Swipe up or down (or tap above or
/// below it) and the highlight jumps a filter at a time, a blip each, the
/// picture changing at once; touched, the rest of the list shows round it,
/// and folds away a moment after. The digital twin of the film camera's
/// filter wheel: steps, not a turn.
class _FilterReel extends ConsumerStatefulWidget {
  const _FilterReel({required this.ink, required this.turns});

  final Color ink;

  /// Quarter turns the words are turned by (to read upright).
  final int turns;

  @override
  ConsumerState<_FilterReel> createState() => _FilterReelState();
}

class _FilterReelState extends ConsumerState<_FilterReel> {
  bool _open = false;
  Timer? _fold;
  double _drag = 0;

  /// Finger travel per filter.
  static const _stepPx = 30.0;
  static const _width = 122.0, _arrowRoom = 18.0;

  @override
  void dispose() {
    _fold?.cancel();
    super.dispose();
  }

  void _show() {
    _fold?.cancel();
    if (!_open) setState(() => _open = true);
  }

  void _foldLater() {
    _fold?.cancel();
    _fold = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _open = false);
    });
  }

  void _step(int by) {
    final g = ref.read(filterGlassProvider);
    final i = (g.index + by).clamp(0, FilterGlass.values.length - 1);
    if (i == g.index) return;
    unawaited(Haptics.selectionClick());
    ref.read(filterGlassProvider.notifier).set(FilterGlass.values[i]);
  }

  @override
  Widget build(BuildContext context) {
    final glass = ref.watch(filterGlassProvider);
    final q = widget.turns, ink = widget.ink;
    final last = FilterGlass.values.length - 1;
    // Sideways the words stand across the reel: more room each, fewer shown.
    final pitch = q.isOdd ? 92.0 : 24.0;
    final reach = q.isOdd ? 1 : 2;
    final height = pitch * (2 * reach + 1) + 2 * _arrowRoom;
    final mid = height / 2;
    // the arrows: hugging the one on at rest, at the list's ends when open
    final arrowOut = _open ? pitch * (reach + 0.5) + 2 : pitch / 2 + 4;
    return Semantics(
      slider: true,
      label: 'Colour filter',
      value: glass.label,
      increasedValue: FilterGlass.values[(glass.index + 1).clamp(0, last)].label,
      decreasedValue: FilterGlass.values[(glass.index - 1).clamp(0, last)].label,
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) {
          _drag = 0;
          _show();
        },
        onVerticalDragUpdate: (d) {
          // up brings the next one in
          _drag -= d.delta.dy;
          while (_drag >= _stepPx) {
            _drag -= _stepPx;
            _step(1);
          }
          while (_drag <= -_stepPx) {
            _drag += _stepPx;
            _step(-1);
          }
        },
        onVerticalDragEnd: (_) => _foldLater(),
        onVerticalDragCancel: _foldLater,
        onTapUp: (d) {
          final dy = d.localPosition.dy - mid;
          if (dy.abs() > pitch / 2) _step(dy < 0 ? -1 : 1);
          _show();
          _foldLater();
        },
        child: SizedBox(
          width: _width,
          height: height,
          child: TweenAnimationBuilder<double>(
            // (the reel jumps, quickly: a digital menu, not a wheel)
            tween: Tween(end: glass.index.toDouble()),
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            builder: (context, at, _) => Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i <= last; i++)
                  if ((i - at).abs() < reach + 0.6)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: mid + (i - at) * pitch - pitch / 2,
                      height: pitch,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 160),
                        opacity: i == glass.index
                            ? 1
                            : (_open ? (1 - 0.22 * (i - at).abs()).clamp(0.0, 1.0) : 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TurnFade(
                            quarterTurns: q,
                            child: _ReelRow(glass: FilterGlass.values[i], on: i == glass.index, ink: ink),
                          ),
                        ),
                      ),
                    ),
                for (final up in [true, false])
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    left: 4,
                    top: mid + (up ? -arrowOut - 8 : arrowOut),
                    child: CustomPaint(
                      size: const Size(12, 8),
                      painter: _ArrowPainter(
                        up: up,
                        color: ink.withValues(
                          alpha: (up ? glass.index > 0 : glass.index < last) ? 0.95 : 0.3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One filter on the reel: a chip of its colour and its name; the one on
/// filled in, like an OSD key that's on.
class _ReelRow extends StatelessWidget {
  const _ReelRow({required this.glass, required this.on, required this.ink});

  final FilterGlass glass;
  final bool on;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    decoration: BoxDecoration(
      color: on ? ink : ink.withValues(alpha: 0),
      border: Border.all(color: ink.withValues(alpha: on ? 1 : 0), width: 1.2),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: Color(glass.swatch),
            border: Border.all(color: on ? const Color(0xFF0A0A0A) : ink, width: 1.2),
          ),
        ),
        const SizedBox(width: 5),
        PixelText(
          glass.label,
          dot: on ? 2 : 1.6,
          color: on ? const Color(0xFF0A0A0A) : ink,
          shadow: on ? null : const Color(0xAA000000),
        ),
      ],
    ),
  );
}

/// A pixel arrow (the OSD has no glyph for one): rows of dots stepping in.
class _ArrowPainter extends CustomPainter {
  const _ArrowPainter({required this.up, required this.color});

  final bool up;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const dot = 2.4;
    final paint = Paint()..color = color;
    final shade = Paint()..color = const Color(0x88000000);
    for (var row = 0; row < 3; row++) {
      final y = (up ? row : 2 - row) * dot;
      final from = 2 - row, to = 2 + row;
      for (var x = from; x <= to; x++) {
        canvas
          ..drawRect(Rect.fromLTWH(x * dot + dot * 0.5, y + dot * 0.5, dot, dot), shade)
          ..drawRect(Rect.fromLTWH(x * dot, y, dot, dot), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.up != up || old.color != color;
}

/// One OSD key: its word in the pixel font in a thin box, filled when on.
class _Key extends StatelessWidget {
  const _Key({
    required this.text,
    required this.on,
    required this.ink,
    required this.label,
    required this.onTap,
    this.turns = 0,
    this.corner = Alignment.center,
  });

  /// Quarter turns its word is turned by (to read upright).
  final int turns;

  /// The corner it's pinned by: it turns round that, so it doesn't jump
  /// there once the old way round has faded.
  final Alignment corner;
  final String text;
  final bool on;
  final Color ink;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      // (a finger-sized target round a small key)
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: TurnFade(
          quarterTurns: turns,
          alignment: corner,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            decoration: BoxDecoration(
              color: on ? ink : ink.withValues(alpha: 0),
              border: Border.all(color: ink.withValues(alpha: on ? 1 : 0.7), width: 1.2),
            ),
            child: PixelText(text, dot: 1.6, color: on ? const Color(0xFF0A0A0A) : ink),
          ),
        ),
      ),
    ),
  );
}
