import 'dart:async';

import '../../../core/diagnostics/probe.dart';

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../../core/theme/retro_theme.dart';
import '../../../core/theme/surfaces.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../../core/theme/soft_shadow.dart';
import 'launch_picture.dart';
import 'whole_body.dart';
import '../../../core/diagnostics/speed_tests.dart';
import '../../../core/performance/quality.dart';

/// Film <-> Digital as two physical cameras on a desk.
///
/// The screen is the back of the body you are holding; the body carries on
/// past the screen edges (a rounded end, the side wall with its strap lug,
/// the strap). Swapping slides the held body away while the other one comes
/// in from the opposite edge, both on one "conveyor": [progress] 0 is the
/// old body in hand, 1 the new one. The leaving body tips away and sinks
/// onto the desk; the arriving one is lifted up and settles.
class SwapStage extends StatelessWidget {
  const SwapStage({
    super.key,
    required this.progress,
    required this.dir,
    required this.leaving,
    required this.leavingMode,
    required this.arriving,
    required this.arrivingMode,
    required this.liveArriving,
    this.rendered,
  });

  /// Whole-body renders (3D on): moving bodies are drawn from them.
  final RenderedSwap? rendered;

  /// 0 = leaving body in hand, 1 = arriving body in hand (may overshoot).
  final double progress;

  /// Direction the leaving body travels: -1 left, +1 right.
  final int dir;
  final Widget leaving;
  final AppMode leavingMode;

  /// Null when nothing is moving: only the live body is built.
  final Widget? arriving;
  final AppMode arrivingMode;

  /// Which of the two is the live camera UI (keeps its element, and the
  /// camera preview, when it changes slot).
  final bool liveArriving;

  static const liveKey = ValueKey('live-body');

  /// How wide the held body is on a screen of [screen]: the full width,
  /// except on wide screens (tablets) with the 3D bodies, where the body is
  /// fitted to the height instead (the controls would grow with the width
  /// and squeeze the viewfinder) and sits centred on the desk.
  static double bodyWidth(Size screen, {required bool whole}) =>
      whole ? math.min(screen.width, screen.height * _designAspect) : screen.width;

  /// Design width over the shortest height the 3D face looks right at.
  static const _designAspect = 412 / (968 * 0.9);

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bw = bodyWidth(mq.size, whole: rendered != null);
    if (bw < mq.size.width - 0.5) {
      return Center(
        child: SizedBox(
          width: bw,
          child: MediaQuery(
            data: mq.copyWith(size: Size(bw, mq.size.height)),
            child: _StageWidth(
              width: mq.size.width,
              child: Builder(builder: _stage),
            ),
          ),
        ),
      );
    }
    return _stage(context);
  }

  Widget _stage(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = size.width, h = size.height;
    final geo = SwapGeometry(w);
    final p = progress;
    final arriving = this.arriving;
    if (arriving == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          SwapBody(
            key: liveKey,
            mode: leavingMode,
            face: leaving,
            capSide: 0,
            pose: BodyPose.rest,
            rendered: rendered?.forBody(leavingMode, live: true),
          ),
        ],
      );
    }
    // Leaving: tossed aside, the end that trails behind comes into view.
    final out = (p.clamp(-0.2, 1.2)).toDouble();
    final leave = BodyPose(
      dx: dir * geo.travel * p,
      dy: h * 0.035 * out,
      tilt: 0.85 * math.sin(math.pi / 2 * out.clamp(0.0, 1.0)),
      roll: dir * 0.05 * out,
      scale: 1 - 0.1 * out.clamp(0.0, 1.0),
      swing: math.sin(math.pi * out.clamp(0.0, 1.0)),
    );
    // Arriving: comes in from the other edge, leading with its end.
    final rest = 1 - p;
    final come = BodyPose(
      dx: -dir * geo.travel * rest,
      dy: h * 0.03 * rest.clamp(0.0, 1.0),
      tilt: 0.7 * math.sin(math.pi / 2 * rest.clamp(-0.3, 1.0)),
      roll: -dir * 0.035 * rest,
      scale: 1 - 0.08 * rest,
      swing: -math.sin(math.pi * rest.clamp(0.0, 1.0)),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        SwapBody(
          key: liveArriving ? null : liveKey,
          mode: leavingMode,
          face: leaving,
          capSide: -dir,
          pose: leave,
          rendered: rendered?.forBody(leavingMode, live: !liveArriving),
        ),
        SwapBody(
          key: liveArriving ? liveKey : null,
          mode: arrivingMode,
          face: arriving,
          capSide: dir,
          pose: come,
          rendered: rendered?.forBody(arrivingMode, live: liveArriving),
        ),
      ],
    );
  }
}

/// Sizes of the parts of a body that sit beyond the screen.
class SwapGeometry {
  SwapGeometry(this.width);

  final double width;

  /// The rounded end of the body past the screen edge.
  double get cap => width * 0.2;

  /// Depth of the side wall.
  double get thickness => width * 0.14;

  /// Desk showing between the two bodies as they pass.
  double get gap => width * 0.12;

  /// How far each body travels for a full swap.
  double get travel => width + 2 * cap + thickness + gap;
}

/// Where a body is and how it is tipped.
class BodyPose {
  const BodyPose({
    required this.dx,
    required this.dy,
    required this.tilt,
    required this.roll,
    required this.scale,
    required this.swing,
  });

  static const rest = BodyPose(dx: 0, dy: 0, tilt: 0, roll: 0, scale: 1, swing: 0);

  final double dx;
  final double dy;

  /// Turn about the vertical axis towards the end that shows (radians, >= 0).
  final double tilt;

  /// Turn in the screen plane (radians).
  final double roll;
  final double scale;

  /// How far the strap trails behind the motion (-1..1).
  final double swing;
}

/// One camera body: the screen-sized [face] plus, while moving, the end of
/// the body on [capSide] (-1 left, +1 right, 0 none), its side wall, lug and
/// strap, tipped in perspective about the screen centre.
/// The lug's slot sits this far below `lugY` (see _SideWallPainter).
const _lugSlot = 2.0;

/// How far the body is turned about its vertical axis (radians, as in
/// [SwapBody]'s rotateY). The shutter shows its turntable frame for it, so
/// it turns as a solid object while the body tips.
class BodyYaw extends InheritedWidget {
  const BodyYaw({super.key, required this.yaw, required super.child});

  final double yaw;

  /// 0 when there's no body around (e.g. tests).
  static double of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<BodyYaw>()?.yaw ?? 0;

  @override
  bool updateShouldNotify(BodyYaw old) => old.yaw != yaw;
}

class SwapBody extends StatelessWidget {
  const SwapBody({
    super.key,
    required this.mode,
    required this.face,
    required this.capSide,
    required this.pose,
    this.rendered,
  });

  final AppMode mode;
  final Widget face;
  final int capSide;
  final BodyPose pose;

  /// Drawn from the whole-body renders while moving.
  final RenderedBody? rendered;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = size.width, h = size.height;
    final geo = SwapGeometry(w);
    final moving = capSide != 0;
    final rendered = this.rendered;
    if (rendered != null) return _renderedBody(context, rendered, size, moving);
    // About the screen centre (Flutter flattens each Transform to 2D, so
    // anything out of the body's plane gets its own full matrix).
    final m = Matrix4.identity()
      ..translateByDouble(w / 2, h / 2, 0, 1)
      ..setEntry(3, 2, 0.0016)
      ..translateByDouble(pose.dx, pose.dy, 0, 1)
      ..rotateZ(pose.roll)
      ..rotateY(capSide * pose.tilt)
      ..scaleByDouble(pose.scale, pose.scale, 1, 1)
      ..translateByDouble(-w / 2, -h / 2, 0, 1);
    // Corners round off as the body leaves the screen's frame.
    final r = Radius.circular(30 * (pose.tilt * 3).clamp(0.0, 1.0));
    final faceRadius = capSide > 0 ? BorderRadius.horizontal(left: r) : BorderRadius.horizontal(right: r);
    final p = RetroPalette.ofBody(context, mode);
    final capLeft = capSide > 0 ? w : -geo.cap;
    final end = capSide > 0 ? w + geo.cap : -geo.cap;
    final lugY = h * 0.24;
    // Side wall: turned 90 degrees at the end, running back into the desk.
    final wallTop = h * 0.03;
    final wall = m.clone()
      ..translateByDouble(end, wallTop, 0, 1)
      ..rotateY(-math.pi / 2);
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        if (moving)
          Transform(
            transform: wall,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: geo.thickness,
                height: h - 2 * wallTop,
                child: _SideWall(mode: mode, lugY: lugY - wallTop, outward: capSide),
              ),
            ),
          ),
        // Keyed: the wall comes and goes beside it without remounting the face.
        Transform(
          key: const ValueKey('body'),
          transform: m,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              if (moving) ...[
                // Shadow on the desk.
                Positioned(
                  left: capSide > 0 ? 0 : -geo.cap,
                  width: w + geo.cap,
                  top: 0,
                  height: h,
                  child: SoftShadow(
                    color: Colors.black.withValues(alpha: 0.7),
                    blurRadius: 34,
                    offset: Offset(-capSide * 6.0, 22),
                    radius: r.x,
                  ),
                ),
                // The end of the body beyond the screen.
                Positioned(
                  left: capLeft,
                  width: geo.cap,
                  top: 0,
                  height: h,
                  child: _BodyEnd(mode: mode, side: capSide),
                ),
              ],
              ClipRRect(
                key: const ValueKey('body-face'),
                borderRadius: faceRadius,
                clipBehavior: moving ? Clip.antiAlias : Clip.none,
                child: BodyYaw(yaw: capSide * pose.tilt, child: face),
              ),
            ],
          ),
        ),
        if (moving)
          // The strap hangs from the lug, which sits half the wall's depth
          // back from the face: give it that depth (its own full matrix,
          // as Flutter flattens nested 3D transforms) so the ring goes
          // through the lug's slot instead of floating at the front edge.
          Transform(
            transform: m.clone()..translateByDouble(0, 0, geo.thickness / 2, 1),
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: end - 90,
                  width: 180,
                  top: lugY + _lugSlot,
                  height: h,
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _StrapPainter(
                        film: mode == AppMode.film,
                        side: capSide,
                        swing: pose.swing,
                        color: mode == AppMode.film ? const Color(0xFF3A2416) : const Color(0xFF17181B),
                        stitch: p.bodyHighlight,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The rounded end of the body past the screen edge, in the body's own
/// material, shading off as it curves away.
class _BodyEnd extends StatelessWidget {
  const _BodyEnd({required this.mode, required this.side});

  final AppMode mode;
  final int side;

  @override
  Widget build(BuildContext context) {
    final p = RetroPalette.ofBody(context, mode);
    final film = mode == AppMode.film;
    const r = Radius.circular(34);
    final radius = side > 0
        ? const BorderRadius.horizontal(right: r)
        : const BorderRadius.horizontal(left: r);
    final towardsEnd = side > 0 ? Alignment.centerRight : Alignment.centerLeft;
    final towardsFace = side > 0 ? Alignment.centerLeft : Alignment.centerRight;
    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          SurfaceTexture(
            leather: film,
            base: film ? p.body : p.bodyHighlight,
            light: p.bodyHighlight,
            dark: p.bodyShadow,
          ),
          // Curvature: darker as the end turns away from the light.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: towardsFace,
                end: towardsEnd,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.18),
                  Colors.black.withValues(alpha: 0.5),
                ],
                stops: const [0, 0.6, 1],
              ),
            ),
          ),
          // Panel seam where the screen's frame meets the body.
          Align(
            alignment: towardsFace,
            child: Container(width: 1.5, color: Colors.black.withValues(alpha: 0.45)),
          ),
          // Light catching the very edge.
          Align(
            alignment: towardsEnd,
            child: Container(
              width: 2,
              margin: const EdgeInsets.symmetric(vertical: 30),
              color: p.bodyHighlight.withValues(alpha: 0.35),
            ),
          ),
          // Film bodies: the leather stops short of a metal end band.
          if (film)
            Align(
              alignment: towardsEnd,
              child: FractionallySizedBox(
                widthFactor: 0.16,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: towardsFace,
                      end: towardsEnd,
                      colors: [p.metal, p.metalDark],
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

/// The side of the body: plain dark material with the strap lug.
class _SideWall extends StatelessWidget {
  const _SideWall({required this.mode, required this.lugY, required this.outward});

  final AppMode mode;
  final double lugY;
  final int outward;

  @override
  Widget build(BuildContext context) {
    final p = RetroPalette.ofBody(context, mode);
    final film = mode == AppMode.film;
    return CustomPaint(
      painter: _SideWallPainter(
        material: film ? p.metalDark : Color.lerp(p.bodyShadow, Colors.black, 0.25)!,
        edge: film ? p.metal : p.bodyHighlight,
        lug: film ? p.metal : const Color(0xFF8E9298),
        lugY: lugY,
      ),
    );
  }
}

class _SideWallPainter extends CustomPainter {
  _SideWallPainter({required this.material, required this.edge, required this.lug, required this.lugY});

  final Color material;
  final Color edge;
  final Color lug;
  final double lugY;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(10)),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Color.lerp(material, Colors.black, 0.2)!,
            material,
            Color.lerp(material, Colors.black, 0.45)!,
          ],
          stops: const [0, 0.35, 1],
        ).createShader(rect),
    );
    // Edges where the side meets the back and the front.
    final line = Paint()
      ..color = edge.withValues(alpha: 0.45)
      ..strokeWidth = 1.5;
    canvas.drawLine(const Offset(1, 12), Offset(1, size.height - 12), line);
    canvas.drawLine(Offset(size.width - 1, 12), Offset(size.width - 1, size.height - 12), line);
    // Strap lug: a machined boss standing off the wall, with a slot the
    // ring runs through and a highlight along its upper edge.
    final c = Offset(size.width / 2, lugY);
    final boss = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: size.width * 0.5, height: 30),
      const Radius.circular(9),
    );
    canvas.drawRRect(
      boss.shift(const Offset(0, 3)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(
      boss,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(lug, Colors.white, 0.45)!, lug, Color.lerp(lug, Colors.black, 0.45)!],
          stops: const [0, 0.4, 1],
        ).createShader(boss.outerRect),
    );
    canvas.drawRRect(
      boss.deflate(0.5),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final slot = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c.translate(0, _lugSlot), width: 9, height: 12),
      const Radius.circular(4),
    );
    canvas.drawRRect(slot, Paint()..color = const Color(0xFF0B0A09));
    canvas.drawLine(
      Offset(slot.left + 1, slot.bottom + 1),
      Offset(slot.right - 1, slot.bottom + 1),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_SideWallPainter old) =>
      old.material != material || old.edge != edge || old.lug != lug || old.lugY != lugY;
}

/// Neck strap (film) or wrist cord (digital) hanging from the lug at the
/// top centre of the box, trailing behind as the body moves.
class _StrapPainter extends CustomPainter {
  _StrapPainter({
    required this.film,
    required this.side,
    required this.swing,
    required this.color,
    required this.stitch,
    this.rope,
    this.repaint,
  }) : super(repaint: repaint);

  final bool film;
  final int side;
  final double swing;
  final Color color;
  final Color stitch;

  /// Hangs along these points (a simulated rope, from the lug; see
  /// [_HangingStrap]) instead of a fixed curve.
  final List<Offset>? rope;
  final Listenable? repaint;

  @override
  void paint(Canvas canvas, Size size) {
    final rope = this.rope;
    if (rope != null && rope.length > 2) {
      return film
          ? _leatherStrap(canvas, size, rope.first, 0, rope)
          : _wristCord(canvas, size, rope.first, 0, rope);
    }
    final top = Offset(size.width / 2, 0);
    // Hangs outwards a little, and lags behind the body's motion.
    final lag = swing * 60;
    if (film) {
      _leatherStrap(canvas, size, top, lag);
    } else {
      _wristCord(canvas, size, top, lag);
    }
  }

  /// A leather neck strap: split ring, a folded end tab through a keeper,
  /// the strap itself (rounded, stitched both edges) and a buckle further
  /// down.
  void _leatherStrap(Canvas canvas, Size size, Offset top, double lag, [List<Offset>? rope]) {
    final ringC = top; // threaded through the lug's slot
    final start = ringC.translate(0, 7);
    final mid = Offset(top.dx + side * 26 + lag, size.height * 0.35);
    final bottom = Offset(top.dx + side * 10 + lag * 1.6, size.height * 0.9);
    final line = _Line(rope != null ? _smooth([start, ...rope.skip(1)]) : _quad(start, mid, bottom));
    final len = line.length;
    // (Quality.lightStrap: no shadow, highlights or stitching, the cheap
    // strap for a phone whose processor is the limit)
    final full = !Quality.lightStrap.value;
    final whole = _poly(line.p);
    if (full) {
      canvas
        ..save()
        ..translate(-side * 4.0, 10);
      softStroke(canvas, whole, 24, 9, Colors.black.withValues(alpha: 0.4));
      canvas.restore();
    }
    final dark = Color.lerp(color, Colors.black, 0.35)!;
    final light = Color.lerp(color, const Color(0xFFE0B48A), 0.28)!;
    // The end tab: narrower, doubled back from the ring to the keeper.
    canvas.drawPath(
      _poly(line.slice(0, 52)),
      Paint()
        ..color = dark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round,
    );
    // The strap, with a soft highlight down one side so it reads round.
    canvas.drawPath(
      _poly(line.slice(36, len)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 20,
    );
    canvas.drawPath(
      _poly(line.slice(36, len, -4.5)),
      Paint()
        ..color = light.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
    canvas.drawPath(
      _poly(line.slice(36, len, 7.5)),
      Paint()
        ..color = dark.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    if (full) {
      // Stitches both edges: one draw of all the dashes.
      final dashes = <double>[];
      for (final off in const [-7.0, 7.0]) {
        final edge = _Line(line.slice(44, len, off));
        for (var d = 0.0; d + 4.5 < edge.length; d += 9) {
          final a = edge.at(d).$1, b = edge.at(d + 4.5).$1;
          dashes.addAll([a.dx, a.dy, b.dx, b.dy]);
        }
      }
      canvas.drawRawPoints(
        PointMode.lines,
        Float32List.fromList(dashes),
        Paint()
          ..color = stitch.withValues(alpha: 0.55)
          ..strokeWidth = 1,
      );
    }
    // Keeper loop across the strap where the tab tucks in.
    _across(canvas, line, 48, 26, 9, (rect, paint) {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(2)), paint..color = dark);
      canvas.drawLine(
        rect.topLeft.translate(2, 2),
        rect.topRight.translate(-2, 2),
        Paint()
          ..color = light.withValues(alpha: 0.5)
          ..strokeWidth = 1,
      );
    });
    // Buckle: a metal frame with its bar, the strap running under it.
    _across(canvas, line, len * 0.48, 28, 15, (rect, paint) {
      final frame = RRect.fromRectAndRadius(rect, const Radius.circular(3));
      canvas.drawRRect(
        frame.shift(const Offset(0, 1.5)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
      );
      final metal = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = const LinearGradient(colors: [Color(0xFFEDE9E0), Color(0xFF9C978C), Color(0xFFD9D4CA)])
            .createShader(rect);
      canvas.drawRRect(frame, metal);
      canvas.drawLine(rect.topCenter, rect.bottomCenter, metal);
    });
    // Triangular split ring through the lug.
    final ring = Path()
      ..moveTo(ringC.dx, ringC.dy - 5)
      ..lineTo(ringC.dx + 8, ringC.dy + 7)
      ..lineTo(ringC.dx - 8, ringC.dy + 7)
      ..close();
    canvas.drawPath(
      ring,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      ring,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF2EFE8), Color(0xFF8F8A80)],
        ).createShader(Rect.fromCircle(center: ringC, radius: 9))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// A braided wrist cord: a thin connector loop through the lug, the cord
  /// (with a woven texture), a cord lock, and the loop.
  void _wristCord(Canvas canvas, Size size, Offset top, double lag, [List<Offset>? rope]) {
    var bead = Offset(top.dx + side * 14 + lag * 0.8, size.height * 0.16);
    final loopEnd = Offset(top.dx + side * 18 + lag * 1.5, size.height * 0.4);
    final List<List<Offset>> cord;
    if (rope != null) {
      // The cord to the lock along the rope, then the loop: two strands
      // either side of the rest of it, widest half way down.
      final k = (rope.length * 0.38).round().clamp(2, rope.length - 2);
      bead = rope[k];
      final tail = rope.sublist(k);
      final left = <Offset>[], right = <Offset>[];
      for (var i = 0; i < tail.length; i++) {
        final a = tail[math.max(0, i - 1)], b = tail[math.min(tail.length - 1, i + 1)];
        final d = b - a;
        final n = d.distance == 0 ? const Offset(1, 0) : Offset(-d.dy, d.dx) / d.distance;
        final w = 15 * math.sin(math.pi * math.min(1.0, i / (tail.length - 1) * 1.08));
        left.add(tail[i] + n * w);
        right.add(tail[i] - n * w);
      }
      cord = [
        _smooth([top.translate(0, 6), ...rope.sublist(1, k + 1)]),
        _smooth([...left, ...right.reversed]),
      ];
    } else {
      final a = top.translate(0, 6);
      cord = [
        [
          ..._quad(a, Offset(top.dx + side * 4, (top.dy + bead.dy) / 2), bead),
          ..._cubic(bead, bead.translate(-30, 60), loopEnd.translate(-28, 0), loopEnd).skip(1),
          ..._cubic(loopEnd, loopEnd.translate(28, 0), bead.translate(30, 60), bead).skip(1),
        ],
      ];
    }
    final full = !Quality.lightStrap.value;
    if (full) {
      final shadow = Path();
      for (final c in cord) {
        shadow.addPolygon([for (final o in c) o.translate(-side * 3.0, 6)], false);
      }
      softStroke(canvas, shadow, 6, 4, Colors.black.withValues(alpha: 0.4));
    }
    final path = Path();
    for (final c in cord) {
      path.addPolygon(c, false);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (full) {
      // Woven texture: short slanted ticks along the cord, one draw.
      final ticks = <double>[];
      for (final c in cord) {
        final m = _Line(c);
        for (var d = 0.0; d < m.length; d += 3.2) {
          final (at, v) = m.at(d);
          final n = Offset(-v.dy, v.dx);
          final a = at + n * 2 - v * 1.2, b = at - n * 2 + v * 1.2;
          ticks.addAll([a.dx, a.dy, b.dx, b.dy]);
        }
      }
      canvas.drawRawPoints(
        PointMode.lines,
        Float32List.fromList(ticks),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.16)
          ..strokeWidth = 1.1,
      );
    }
    // Connector: a thin loop through the lug.
    canvas.drawOval(
      Rect.fromCenter(center: top, width: 9, height: 12),
      Paint()
        ..color = const Color(0xFF2A2C30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // Cord lock: a little barrel with ridges and a sheen.
    final lock = RRect.fromRectAndRadius(
      Rect.fromCenter(center: bead, width: 13, height: 18),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      lock,
      Paint()
        ..shader = const LinearGradient(colors: [Color(0xFF55595F), Color(0xFF2A2C30), Color(0xFF16171A)])
            .createShader(lock.outerRect),
    );
    final ridges = <double>[];
    for (var y = lock.top + 4; y < lock.bottom - 3; y += 3) {
      ridges.addAll([lock.left + 2, y, lock.right - 2, y]);
    }
    canvas.drawRawPoints(
      PointMode.lines,
      Float32List.fromList(ridges),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..strokeWidth = 1,
    );
  }

  /// Points along a smooth curve through [p] (Catmull-Rom), about 6 dp
  /// apart: everything along the strap is built from them in Dart. (It was
  /// a Path measured each frame: a thousand-odd calls into the engine for
  /// the stitches and edges, ~1.5 ms of the UI thread a frame in a swipe.)
  static List<Offset> _smooth(List<Offset> p) {
    final out = <Offset>[p.first];
    for (var i = 0; i < p.length - 1; i++) {
      final p0 = p[math.max(0, i - 1)], p1 = p[i], p2 = p[i + 1], p3 = p[math.min(p.length - 1, i + 2)];
      final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
      out.addAll(_cubic(p1, c1, c2, p2).skip(1));
    }
    return out;
  }

  /// A cubic Bézier as points about 6 dp apart (the first is [a]).
  static List<Offset> _cubic(Offset a, Offset b, Offset c, Offset d) {
    final n = (((b - a).distance + (c - b).distance + (d - c).distance) / 6).ceil().clamp(2, 40);
    final out = List<Offset>.filled(n + 1, a);
    for (var k = 1; k <= n; k++) {
      final t = k / n, u = 1 - t;
      final w0 = u * u * u, w1 = 3 * u * u * t, w2 = 3 * u * t * t, w3 = t * t * t;
      out[k] = Offset(
        a.dx * w0 + b.dx * w1 + c.dx * w2 + d.dx * w3,
        a.dy * w0 + b.dy * w1 + c.dy * w2 + d.dy * w3,
      );
    }
    return out;
  }

  /// A quadratic Bézier as points (the first is [a]).
  static List<Offset> _quad(Offset a, Offset c, Offset b) =>
      _cubic(a, a + (c - a) * (2 / 3), b + (c - b) * (2 / 3), b);

  /// [p] as an open path (one call into the engine).
  static Path _poly(List<Offset> p) => Path()..addPolygon(p, false);

  /// Draws a [w] x [h] piece lying across the strap at [at] along it.
  void _across(Canvas canvas, _Line m, double at, double w, double h, void Function(Rect, Paint) draw) {
    if (m.length <= 0) return;
    final (pos, v) = m.at(at);
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(math.atan2(v.dy, v.dx) + math.pi / 2);
    draw(Rect.fromCenter(center: Offset.zero, width: w, height: h), Paint());
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StrapPainter old) =>
      old.rope != null || old.swing != swing || old.side != side || old.film != film || old.color != color;
}

/// A line of points along the strap, with the distance along it at each:
/// where a stitch or the buckle goes is looked up here, in Dart.
class _Line {
  _Line(this.p) : d = Float64List(math.max(1, p.length)) {
    for (var i = 1; i < p.length; i++) {
      d[i] = d[i - 1] + (p[i] - p[i - 1]).distance;
    }
  }

  final List<Offset> p;
  final Float64List d;

  double get length => d.last;

  /// The piece [s] falls in (d[i] <= s <= d[i + 1]).
  int _piece(double s) {
    var lo = 0, hi = p.length - 1;
    while (hi - lo > 1) {
      final m = (lo + hi) >> 1;
      if (d[m] <= s) {
        lo = m;
      } else {
        hi = m;
      }
    }
    return lo;
  }

  Offset _dir(int i) {
    final v = p[math.min(i + 1, p.length - 1)] - p[i];
    final l = v.distance;
    return l == 0 ? const Offset(0, 1) : v / l;
  }

  /// The point [s] along, and the way the line runs there (unit length).
  (Offset, Offset) at(double s) {
    if (p.length < 2) return (p.isEmpty ? Offset.zero : p.first, const Offset(0, 1));
    s = s.clamp(0.0, length);
    final i = _piece(s);
    final span = d[i + 1] - d[i];
    return (Offset.lerp(p[i], p[i + 1], span == 0 ? 0 : (s - d[i]) / span)!, _dir(i));
  }

  /// The points from [from] to [to] along, [off] dp to the right of travel.
  List<Offset> slice(double from, double to, [double off = 0]) {
    if (p.length < 2) return List.of(p);
    to = math.min(to, length);
    Offset side(Offset v) => Offset(-v.dy, v.dx) * off;
    final (a, va) = at(from);
    final out = [a + side(va)];
    for (var i = _piece(from) + 1; i < p.length - 1 && d[i] < to; i++) {
      final v = _dir(i - 1) + _dir(i);
      final l = v.distance;
      out.add(p[i] + side(l == 0 ? _dir(i) : v / l));
    }
    final (b, vb) = at(to);
    out.add(b + side(vb));
    return out;
  }
}

/// Stand-in for a body that hasn't been seen yet this session (no picture
/// of it to slide in): its material, the viewfinder window and the shutter.
class BodyStandIn extends StatelessWidget {
  const BodyStandIn({super.key, required this.mode});

  final AppMode mode;

  @override
  Widget build(BuildContext context) {
    final p = RetroPalette.ofBody(context, mode);
    final film = mode == AppMode.film;
    final pad = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        SurfaceTexture(
          leather: film,
          base: film ? p.body : p.bodyHighlight,
          light: p.bodyHighlight,
          dark: p.bodyShadow,
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(14, pad.top + 60, 14, pad.bottom + 200),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(film ? 14 : 8),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: film ? [p.metal, p.metalDark] : [const Color(0xFF3A3F46), const Color(0xFF1A1D21)],
              ),
            ),
            child: Padding(
              padding: EdgeInsets.all(film ? 8 : 10),
              child: DecoratedBox(
                decoration: BoxDecoration(color: p.screen, borderRadius: BorderRadius.circular(film ? 8 : 4)),
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(bottom: pad.bottom + 40),
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.metal,
                border: Border.all(color: p.metalDark, width: 4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

extension on SwapBody {
  /// The live 3D body: the model drawn posed (at rest, or slid, tipped and
  /// turned by the swap), and over it the face's widgets (labels, LCD,
  /// viewfinder) turned with it in the same perspective, the strap hanging
  /// from the model's lug. The face keeps its place in the tree either way,
  /// so the camera and its state carry on.
  Widget _renderedBody(BuildContext context, RenderedBody r, Size size, bool moving) {
    final live = r.body.live;
    // Not loaded yet: the launch picture of it stands in, at rest, if there
    // is one exactly this size (launch_picture.dart); else just the face.
    final stage = _StageWidth.of(context, size.width);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final picture = live == null && !moving
        ? LaunchPicture.forBox(mode, Size(stage * dpr, size.height * dpr))
        : null;
    if (live == null && picture == null) return face;
    final fit = DesignFit(r.art, size);
    final pivot = fit.pivot;
    // The pose in screen space (dp, y down, z into the screen).
    final m = moving
        ? (Matrix4.translationValues(pivot.dx + pose.dx, pivot.dy + pose.dy, 0)
            ..rotateZ(pose.roll)
            ..scaleByDouble(pose.scale, pose.scale, pose.scale, 1)
            ..rotateY(capSide * pose.tilt)
            ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1))
        : Matrix4.identity();
    final flat = Matrix4.identity()
      ..translateByDouble(pivot.dx + pose.dx, pivot.dy + pose.dy, 0, 1)
      ..rotateZ(pose.roll)
      ..scaleByDouble(pose.scale, pose.scale, 1, 1)
      ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
    live?.showShutter(r.shutter != 'shutter');
    final camera = fit.camera;
    final film = mode == AppMode.film;
    final p = RetroPalette.ofBody(context, mode);
    final geo = SwapGeometry(size.width);
    final lug = moving && live != null ? live.lugAt(m, camera, fit.s) : Offset.zero;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        if (moving && !SpeedTests.noDeskShadow.value)
          // Shadow on the desk.
          Transform(
            transform: flat,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: capSide > 0 ? 0 : -geo.cap,
                  width: size.width + geo.cap,
                  top: 0,
                  height: size.height,
                  child: Probe(
                    'body.shadow',
                    child: SoftShadow(
                      color: Colors.black.withValues(alpha: 0.7),
                      blurRadius: 34,
                      offset: Offset(-capSide * 6.0, 22),
                      radius: 30,
                    ),
                  ),
                ),
              ],
            ),
          ),
        // On a wide screen the body is narrower than the screen: the model is
        // drawn across all of it (same height, same centre), so its rounded
        // ends show on the desk instead of being cut off at the body's width.
        OverflowBox(
          minWidth: stage,
          maxWidth: stage,
          child: live == null
              ? RawImage(image: picture, fit: BoxFit.fill, filterQuality: FilterQuality.none)
              // (the body in hand, at rest, is what the next launch picture
              // shows; the picture just shown fades away over the model)
              : LaunchPictureSource(
                  active: !moving,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // (Debug > Speed Tests: swipes without the models)
                      if (!(moving && SpeedTests.no3d.value))
                        Probe(
                          'body.model',
                          child: LiveBodyView(key: const ValueKey('model'), body: live, fit: fit, pose: m),
                        ),
                      if (LaunchPicture.fading case final shown? when !moving)
                        LaunchPictureFade(image: shown),
                    ],
                  ),
                ),
        ),
        // (Offstage: Debug > Speed Tests' swipes without the face, which
        // stays built so the camera carries on)
        Offstage(
          key: const ValueKey('face'),
          offstage: moving && SpeedTests.noFace.value,
          child: Transform(
            // (at rest too: the face plane is unchanged, labels lifted onto
            // key tops get the model's perspective)
            transform: camera.clone()..multiply(m),
            child: Probe(
              'body.face',
              child: BodyYaw(yaw: capSide * pose.tilt, child: face),
            ),
          ),
        ),
        if (moving && live != null && !SpeedTests.noStrap.value)
          Positioned.fill(
            child: IgnorePointer(
              child: Probe(
                'body.strap',
                child: _HangingStrap(
                  anchor: lug + Offset(0, _lugSlot * fit.s),
                  film: film,
                  side: capSide,
                  color: film ? const Color(0xFF3A2416) : const Color(0xFF17181B),
                  stitch: p.bodyHighlight,
                  length: size.height * (film ? 0.95 : 0.42),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The whole screen's width, where the stage is narrower than the screen.
class _StageWidth extends InheritedWidget {
  const _StageWidth({required this.width, required super.child});

  final double width;

  static double of(BuildContext context, double fallback) =>
      context.dependOnInheritedWidgetOfExactType<_StageWidth>()?.width ?? fallback;

  @override
  bool updateShouldNotify(_StageWidth old) => old.width != width;
}

/// What a whole-body swap needs for each body.
class RenderedBody {
  const RenderedBody({
    required this.art,
    required this.body,
    required this.shutter,
    required this.viewfinder,
  });

  final WholeArt art;
  final WholeBody body;

  /// Which shutter the body has on now (film release, Super 8 RUN, key, REC).
  final String shutter;

  /// The viewfinder's picture while it moves (a still: live, or as it was).
  final Widget viewfinder;
}

/// Builds [RenderedBody] for either body; [live] is the slot holding the
/// live camera UI.
class RenderedSwap {
  const RenderedSwap({required this.art, required this.shutter, required this.viewfinder});

  final WholeArt art;
  final String Function(AppMode mode) shutter;
  final Widget Function(AppMode mode, bool live) viewfinder;

  RenderedBody? forBody(AppMode mode, {required bool live}) {
    final body = art.bodies[mode];
    if (body == null) return null;
    return RenderedBody(art: art, body: body, shutter: shutter(mode), viewfinder: viewfinder(mode, live));
  }
}

/// The strap (film) or wrist cord (digital) as a rope: a chain of points
/// hanging from the lug under gravity, the real way down by the phone's
/// accelerometer, so it trails and swings as the body is tossed and sways
/// as the phone moves. Verlet steps, the lug pinned, links kept their
/// length.
class _HangingStrap extends StatefulWidget {
  const _HangingStrap({
    required this.anchor,
    required this.film,
    required this.side,
    required this.color,
    required this.stitch,
    required this.length,
  });

  final Offset anchor;
  final bool film;
  final int side;
  final Color color;
  final Color stitch;

  /// Rope length, dp.
  final double length;

  @override
  State<_HangingStrap> createState() => _HangingStrapState();
}

class _HangingStrapState extends State<_HangingStrap> with SingleTickerProviderStateMixin {
  static const _links = 18;
  late final Ticker _ticker = createTicker(_tick);
  final _frame = ValueNotifier<int>(0);
  int _ticks = 0;
  late List<Offset> _p;
  late List<Offset> _was;
  Duration? _last;

  /// Gravity on the screen, dp/s² (from the accelerometer, smoothed: the
  /// hand's jitter only sways it gently).
  Offset _g = const Offset(0, _gravity);
  Offset _gRaw = const Offset(0, _gravity);
  static const _gravity = 2200.0;

  /// Where the lug was last frame, and how lively the rope is (0 at rest,
  /// 1 while the body is flung): a flick whips it, then it settles fast.
  Offset? _lastAnchor;
  double _excite = 0;

  double get _seg => widget.length / _links;

  @override
  void initState() {
    super.initState();
    // Hangs out from the end, a little curved, as it was lying.
    _p = [
      for (var i = 0; i <= _links; i++)
        widget.anchor + Offset(widget.side * i * _seg * 0.25, i * _seg * 0.95),
    ];
    _was = List.of(_p);
    _gRaw = _Gravity.join() * _gravity;
    unawaited(_ticker.start());
  }

  @override
  void dispose() {
    _ticker.dispose();
    _Gravity.leave();
    _frame.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = _last == null ? 1 / 60 : ((now - _last!).inMicroseconds / 1e6).clamp(1 / 240, 1 / 30);
    _last = now;
    final anchor = widget.anchor;
    final moved = anchor - (_lastAnchor ?? anchor);
    _lastAnchor = anchor;
    // Flung (the swap's toss): lively at once, calm again within a second.
    final speed = moved.distance / dt;
    _excite = math.max(_excite * math.exp(-dt / 0.45), (speed / 1400).clamp(0.0, 1.0));
    // Gravity follows the phone's tilt slowly.
    _gRaw = _Gravity.down * _gravity;
    _g = Offset.lerp(_g, _gRaw, 1 - math.exp(-dt / 0.25))!;
    // Drag: heavy at rest (a gentle sway that dies quickly), light while
    // flung so it whips round.
    final keep = math.pow(_lerp(0.86, 0.95, _excite), dt * 60).toDouble();
    // Pull back toward its resting hang (along gravity, a slight curve).
    final down = _g / _g.distance;
    final across = Offset(-down.dy, down.dx) * widget.side.toDouble();
    final pull = (1 - math.exp(-dt * _lerp(5.0, 0.3, _excite))).toDouble();
    for (var i = 1; i < _p.length; i++) {
      var v = (_p[i] - _was[i]) * keep;
      // A speed limit: a flick swings it, never pings it across the screen.
      final vMax = _maxSpeed * dt;
      if (v.distance > vMax) v = v * (vMax / v.distance);
      _was[i] = _p[i];
      final t = i / _links;
      final rest = anchor + down * (i * _seg * 0.97) + across * (math.sin(t * math.pi) * _seg * 1.2);
      // the rope lags the lug's jump a little (more toward the tail)
      final lag = -moved * (0.15 * t * _excite);
      _p[i] = _p[i] + v + _g * (dt * dt) + (rest - _p[i]) * pull + lag;
    }
    _p[0] = anchor;
    _was[0] = anchor;
    // Links keep their length (a few passes, from the lug down).
    for (var k = 0; k < 8; k++) {
      _p[0] = anchor;
      for (var i = 0; i < _p.length - 1; i++) {
        final d = _p[i + 1] - _p[i];
        final len = d.distance;
        if (len == 0) continue;
        final diff = (len - _seg) / len;
        if (i == 0) {
          _p[i + 1] -= d * diff;
        } else {
          _p[i] += d * (diff * 0.5);
          _p[i + 1] -= d * (diff * 0.5);
        }
      }
    }
    // It hangs off the outside of the body: never swings in over the
    // viewfinder (a little past the lug at most).
    for (var i = 1; i < _p.length; i++) {
      final inward = (anchor.dx - _p[i].dx) * widget.side;
      if (inward > _maxInward) _p[i] = Offset(anchor.dx - widget.side * _maxInward, _p[i].dy);
    }
    // (Debug > Speed Tests "strap half rate": redrawn every other frame)
    if (SpeedTests.strapHalf.value && (_ticks++).isOdd) return;
    _frame.value++;
  }

  /// Fastest a link may move, dp/s.
  static const _maxSpeed = 1600.0;

  /// How far past the lug, toward the screen, the rope may swing, dp.
  static const _maxInward = 14.0;

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _RopeStrap(this));
}

class _RopeStrap extends CustomPainter {
  _RopeStrap(this.s) : super(repaint: s._frame);

  final _HangingStrapState s;

  @override
  void paint(Canvas canvas, Size size) {
    final w = s.widget;
    _StrapPainter(
      film: w.film,
      side: w.side,
      swing: 0,
      color: w.color,
      stitch: w.stitch,
      rope: List.of(s._p),
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_RopeStrap old) => true;
}

/// The way down on the screen, from the accelerometer, for the straps. One
/// listener for all of them, kept a while after the last strap goes: each
/// swipe's strap listening on its own registered and dropped the phone's
/// sensor on Android's main thread every swipe (62 ms once on the Pixel,
/// a dropped touch and a 91 ms hitch: Perfetto, Dec 2026).
abstract final class _Gravity {
  static StreamSubscription<AccelerometerEvent>? _sub;
  static Timer? _stop;
  static int _users = 0;

  /// Unit vector of gravity on the screen (y down).
  static Offset down = const Offset(0, 1);

  static Offset join() {
    _users++;
    _stop?.cancel();
    _stop = null;
    _sub ??= accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
      // The phone reads the push against gravity: gravity on the screen is
      // its opposite (screen y runs down, the phone's y up).
      final g = Offset(-e.x, e.y);
      final len = g.distance;
      if (len > 0.5) down = g / len;
    }, onError: (Object _) {});
    return down;
  }

  static void leave() {
    _users = math.max(0, _users - 1);
    if (_users > 0) return;
    _stop?.cancel();
    _stop = Timer(const Duration(seconds: 30), () {
      _stop = null;
      if (_users > 0) return;
      unawaited(_sub?.cancel());
      _sub = null;
    });
  }
}
