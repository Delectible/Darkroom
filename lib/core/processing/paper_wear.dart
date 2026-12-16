import 'dart:math' as math;

import '../diagnostics/speed_tests.dart';
import '../ui/baked_shadow.dart';

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// What a real print's paper does that a drawn rectangle doesn't: corners a
/// touch round, edges not quite straight, the sheet bowed so the light
/// falls off across it, and (handled) worn corners, a thumbprint, a little
/// yellowing. Each print keeps its own ([seed]); [level] 0 is the drawn
/// rectangle, 1 a new print, 2 one that's been about (in between: on its
/// way).
class PaperWear {
  const PaperWear({required this.seed, this.level = 1});

  /// A print's paper by its age: fresh from the darkroom (1), handled
  /// after [agesIn] (2).
  factory PaperWear.of(String id, DateTime developed, {DateTime? now}) {
    final days = (now ?? DateTime.now()).difference(developed).inHours / 24;
    return PaperWear(seed: id.hashCode, level: 1 + (days / agesIn.inDays).clamp(0.0, 1.0));
  }

  static const agesIn = Duration(days: 21);

  final int seed;
  final double level;

  bool get on => level > 0;

  /// How handled, 0 (new) .. 1.
  double get _handled => (level - 1).clamp(0.0, 1.0);

  /// The same print's paper in steps a saved file can be kept by (remade
  /// only when the print has visibly aged).
  String get key => '${seed.toUnsigned(32)}_${(level * 4).round()}';

  /// The sheet's outline in [size]: rounded corners, the edges wandering a
  /// hair (a guillotine cut, not a ruler).
  ///
  /// [corner]: the print's own corner radius (a snapshot's round corners),
  /// as a fraction of its short side.
  Path outline(Size size, {double corner = 0}) {
    final w = size.width, h = size.height;
    final u = math.min(w, h);
    if (!on) {
      return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(u * corner)));
    }
    final r = math.Random(seed);
    final amp = u * (0.0009 + 0.0007 * _handled);
    // corners: rounded, one wearing rounder as it's handled
    final worn = r.nextInt(4);
    final radii = [
      for (var i = 0; i < 4; i++)
        u * math.max(corner, 0.006 + r.nextDouble() * 0.003 + (i == worn ? 0.014 * _handled : 0)),
    ];
    double wave(double t, double p1, double p2) =>
        amp * (0.6 * math.sin(t * math.pi * 2 * 1.3 + p1) + 0.4 * math.sin(t * math.pi * 2 * 3.1 + p2));
    final ph = [for (var i = 0; i < 8; i++) r.nextDouble() * math.pi * 2];
    final p = Path();
    const n = 24;
    // each edge inset by its wave (never past the box), corner to corner
    p.moveTo(radii[0], wave(0, ph[0], ph[1]).abs());
    for (var i = 1; i <= n; i++) {
      final t = i / n;
      p.lineTo(radii[0] + (w - radii[0] - radii[1]) * t, wave(t, ph[0], ph[1]).abs());
    }
    p.arcToPoint(Offset(w, radii[1]), radius: Radius.circular(radii[1]));
    for (var i = 1; i <= n; i++) {
      final t = i / n;
      p.lineTo(w - wave(t, ph[2], ph[3]).abs(), radii[1] + (h - radii[1] - radii[2]) * t);
    }
    p.arcToPoint(Offset(w - radii[2], h), radius: Radius.circular(radii[2]));
    for (var i = 1; i <= n; i++) {
      final t = i / n;
      p.lineTo(w - radii[2] - (w - radii[2] - radii[3]) * t, h - wave(t, ph[4], ph[5]).abs());
    }
    p.arcToPoint(Offset(0, h - radii[3]), radius: Radius.circular(radii[3]));
    for (var i = 1; i <= n; i++) {
      final t = i / n;
      p.lineTo(wave(t, ph[6], ph[7]).abs(), h - radii[3] - (h - radii[3] - radii[0]) * t);
    }
    p.arcToPoint(Offset(radii[0], wave(0, ph[0], ph[1]).abs()), radius: Radius.circular(radii[0]));
    return p..close();
  }

  /// Over the whole sheet (clipped to [outline]): the light across the
  /// bowed paper, the cut edge, and the handling.
  ///
  /// [tone]: the soft shading (bow, light, worn corners); [yellow]: the
  /// yellowing (a multiply blend: it tints what's under it, so it can't be
  /// kept in a picture); [marks]: the fine lines (thumbprint, cut edge).
  void paintOver(
    Canvas canvas,
    Size size, {
    double corner = 0,
    bool tone = true,
    bool marks = true,
    bool yellow = true,
  }) {
    if (!on) return;
    final rect = Offset.zero & size;
    final u = math.min(size.width, size.height);
    final r = math.Random(seed * 31 + 7);
    final h = _handled;
    // The bow: a sheet curls along one axis, its two edges a shade darker
    // than its middle; the light comes a little from one side.
    final across = r.nextBool();
    final bow = 0.045 + 0.03 * h;
    final lightFrom = Alignment(r.nextDouble() * 2 - 1, -1);
    if (tone) {
      final a = across ? Alignment.centerLeft : Alignment.topCenter;
      final b = across ? Alignment.centerRight : Alignment.bottomCenter;
      // (black, then clear from 0.22 to 0.7, then black: exact on four lines)
      _ramp(canvas, rect, a, b, [
        (0, Color.fromRGBO(0, 0, 0, bow)),
        (0.22, const Color(0x00000000)),
        (0.7, const Color(0x00000000)),
        (1, Color.fromRGBO(0, 0, 0, bow * 0.7)),
      ], 3);
      _ramp(canvas, rect, lightFrom, -lightFrom, const [
        (0, Color(0x14FFFFFF)),
        (0.5, Color(0x00FFFFFF)),
        (1, Color(0x0A000000)),
      ], 16);
    }
    if (h <= 0.02) {
      if (marks) _edge(canvas, size, u, corner);
      return;
    }
    // a little yellowing, deepest at the edges
    if (yellow && !SpeedTests.noYellowing.value) {
      final c1 = Color.lerp(const Color(0xFFFFFFFF), const Color(0xFFFFFCF5), h)!;
      final c2 = Color.lerp(const Color(0xFFFFFFFF), const Color(0xFFF7EEDC), h)!;
      final radius = 0.85 * rect.shortestSide;
      _grid(canvas, rect, 16, 16, Paint()..blendMode = BlendMode.multiply, (p) {
        final t = (p - rect.center).distance / radius;
        return t < 0.6
            ? Color.lerp(const Color(0xFFFFFFFF), c1, t / 0.6)!
            : Color.lerp(c1, c2, (t - 0.6) / 0.4)!;
      });
    }
    // worn corners: the fibres show, lighter
    for (var i = 0; i < 2; i++) {
      final c = [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft][r.nextInt(4)];
      final rad = u * (0.03 + r.nextDouble() * 0.03);
      if (!tone || SpeedTests.noThumbprint.value) continue;
      _disc(canvas, c, rad, Color.fromRGBO(255, 255, 255, 0.33 * h), const Color(0x00FFFFFF));
    }
    if (!marks) return;
    // a thumbprint, where a print is held
    final at = Offset(
      size.width * (0.7 + r.nextDouble() * 0.2),
      size.height * (0.82 + r.nextDouble() * 0.12),
    );
    final ridge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.0022
      ..color = Color.fromRGBO(0, 0, 0, 0.055 * h);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(r.nextDouble() * math.pi);
    for (var k = 1; k <= 11; k++) {
      final rr = u * 0.0062 * k;
      final start = -math.pi * (0.9 + r.nextDouble() * 0.2), sweep = math.pi * (1.4 + r.nextDouble() * 0.4);
      if (SpeedTests.noThumbprint.value) continue;
      canvas.drawArc(
        Rect.fromCenter(center: Offset.zero, width: rr * 1.5, height: rr * 2),
        start,
        sweep,
        false,
        ridge,
      );
    }
    canvas.restore();
    _edge(canvas, size, u, corner);
  }

  /// The cut edge: a fine dark line, the light catching just inside it.
  void _edge(Canvas canvas, Size size, double u, double corner) {
    final edge = outline(size, corner: corner);
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, u * 0.0025)
        ..color = const Color(0x2A000000),
    );
    canvas.save();
    canvas.translate(0, math.max(0.5, u * 0.002));
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, u * 0.0015)
        ..color = const Color(0x22FFFFFF),
    );
    canvas.restore();
  }

  // The soft shading is drawn as meshes with a colour at each corner, not
  // with Flutter's gradients: those are dithered with a fixed 8x8 pattern
  // (Impeller's, about 2 levels either way) that a saved print keeps and
  // that shows as a fine grid of dots once the file is scaled on screen.

  /// [rect] shaded along [from] → [to] through [stops] (t, colour), in
  /// [n] bands per gap between stops (1 is exact for a straight ramp along
  /// an edge).
  static void _ramp(
    Canvas canvas,
    Rect rect,
    Alignment from,
    Alignment to,
    List<(double, Color)> stops,
    int n,
  ) {
    final a = from.withinRect(rect), d = to.withinRect(rect) - a;
    final len2 = d.dx * d.dx + d.dy * d.dy;
    Color at(Offset p) {
      final o = p - a;
      final t = len2 == 0 ? 0.0 : ((o.dx * d.dx + o.dy * d.dy) / len2).clamp(0.0, 1.0);
      for (var i = 1; i < stops.length; i++) {
        final (t1, c1) = stops[i];
        if (t <= t1 || i == stops.length - 1) {
          final (t0, c0) = stops[i - 1];
          return Color.lerp(c0, c1, t1 > t0 ? ((t - t0) / (t1 - t0)).clamp(0.0, 1.0) : 1)!;
        }
      }
      return stops.last.$2;
    }

    final along = d.dx.abs() < 1e-6 || d.dy.abs() < 1e-6;
    if (along) {
      // along an edge: lines at the stops themselves, so the ramp is exact
      final ts = <double>[0];
      for (var i = 1; i < stops.length; i++) {
        for (var k = 1; k <= n; k++) {
          ts.add(stops[i - 1].$1 + (stops[i].$1 - stops[i - 1].$1) * k / n);
        }
      }
      final vertical = d.dx.abs() < 1e-6;
      final ps = <Offset>[], cs = <Color>[];
      for (final t in ts) {
        final p = a + d * t;
        final (e1, e2) = vertical
            ? (Offset(rect.left, p.dy), Offset(rect.right, p.dy))
            : (Offset(p.dx, rect.top), Offset(p.dx, rect.bottom));
        ps.addAll([e1, e2]);
        cs.addAll([at(e1), at(e2)]);
      }
      canvas.drawVertices(ui.Vertices(VertexMode.triangleStrip, ps, colors: cs), BlendMode.dst, Paint());
      return;
    }
    _grid(canvas, rect, n, n, Paint(), at);
  }

  /// [rect] as an [nx] by [ny] grid, coloured [at] each point.
  static void _grid(Canvas canvas, Rect rect, int nx, int ny, Paint paint, Color Function(Offset p) at) {
    final ps = <Offset>[], cs = <Color>[];
    final idx = <int>[];
    for (var j = 0; j <= ny; j++) {
      for (var i = 0; i <= nx; i++) {
        final p = Offset(rect.left + rect.width * i / nx, rect.top + rect.height * j / ny);
        ps.add(p);
        cs.add(at(p));
      }
    }
    for (var j = 0; j < ny; j++) {
      for (var i = 0; i < nx; i++) {
        final k = j * (nx + 1) + i;
        idx.addAll([k, k + 1, k + nx + 1, k + 1, k + nx + 2, k + nx + 1]);
      }
    }
    canvas.drawVertices(
      ui.Vertices(VertexMode.triangles, ps, colors: cs, indices: idx),
      BlendMode.dst,
      paint,
    );
  }

  /// A disc at [c] fading straight from [inner] at its middle to [outer] at
  /// [rad].
  static void _disc(Canvas canvas, Offset c, double rad, Color inner, Color outer) {
    const segs = 32;
    final ps = <Offset>[c], cs = <Color>[inner];
    for (var i = 0; i <= segs; i++) {
      final a = i / segs * 2 * math.pi;
      ps.add(c + Offset(math.cos(a), math.sin(a)) * rad);
      cs.add(outer);
    }
    canvas.drawVertices(ui.Vertices(VertexMode.triangleFan, ps, colors: cs), BlendMode.dst, Paint());
  }

  /// [paintOver]'s soft shading (bow, light, worn corners) drawn once into
  /// a small picture and kept: on the board they were layers over every
  /// print, every frame (the paper's shading cost 1.7 ms of the Pixel's
  /// 6.3 ms a frame scrolling, 2.5.14 Speed Test). Soft, so a picture 96 px
  /// across, stretched, looks the same.
  void paintToneBaked(Canvas canvas, Size size, {double corner = 0}) {
    if (!on || size.isEmpty) return;
    final aspect = size.height / size.width;
    final w = 96, hgt = (96 * aspect).round().clamp(8, 400);
    final k = (key, hgt, (corner * 1000).round());
    var image = _toneCache.remove(k);
    if (image == null) {
      final rec = ui.PictureRecorder();
      paintOver(Canvas(rec), Size(w.toDouble(), hgt.toDouble()), corner: corner, marks: false, yellow: false);
      image = rec.endRecording().toImageSync(w, hgt);
      if (_toneCache.length >= 240) _toneCache.remove(_toneCache.keys.first)?.dispose();
    }
    _toneCache[k] = image; // (most recently used last)
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, w.toDouble(), hgt.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  static final _toneCache = <(String, int, int), ui.Image>{};

  /// Over an instant print's picture [rect]: its corners a little round
  /// (the frame's mask), sunk a hair below the paper, and the developer's
  /// edge where the paste spread up from the strip and didn't quite reach
  /// the top evenly.
  void paintWindow(Canvas canvas, Rect rect, Color paper) {
    if (!on) return;
    final s = rect.width;
    final r = math.Random(seed * 17 + 3);
    // the developer's edge along the top: a pale, uneven sliver
    final depth = s * (0.009 + 0.009 * _handled);
    final creep = Path()..moveTo(rect.left, rect.top);
    const n = 30;
    final p1 = r.nextDouble() * 6, p2 = r.nextDouble() * 6;
    final bump = r.nextDouble();
    for (var i = 0; i <= n; i++) {
      final t = i / n;
      var d = depth * (0.35 + 0.35 * math.sin(t * 7.3 + p1) * math.sin(t * 2.1 + p2) + 0.3);
      // one place where it fell well short
      d += depth * 1.4 * math.exp(-math.pow((t - bump) * 9, 2));
      creep.lineTo(rect.left + s * t, rect.top + d.clamp(0, depth * 2.4));
    }
    creep
      ..lineTo(rect.right, rect.top)
      ..close();
    canvas.drawPath(
      creep,
      Paint()
        ..color = Color.lerp(paper, const Color(0xFFBFD3D0), 0.35)!.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.4, s * 0.0015)),
    );
    // sunk below the paper: a soft shadow just inside the top and left
    _ramp(
      canvas,
      Rect.fromLTWH(rect.left, rect.top, s, s * 0.02),
      Alignment.topCenter,
      Alignment.bottomCenter,
      const [(0, Color(0x2E000000)), (1, Color(0x00000000))],
      1,
    );
    _ramp(
      canvas,
      Rect.fromLTWH(rect.left, rect.top, s * 0.014, rect.height),
      Alignment.centerLeft,
      Alignment.centerRight,
      const [(0, Color(0x22000000)), (1, Color(0x00000000))],
      1,
    );
    // round inner corners: the paper's mask over the picture's corners
    final rad = s * 0.016;
    final fill = Paint()..color = paper;
    for (final (c, dx, dy) in [
      (rect.topLeft, 1.0, 1.0),
      (rect.topRight, -1.0, 1.0),
      (rect.bottomRight, -1.0, -1.0),
      (rect.bottomLeft, 1.0, -1.0),
    ]) {
      final corner = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + dx * rad, c.dy)
        ..arcToPoint(Offset(c.dx, c.dy + dy * rad), radius: Radius.circular(rad), clockwise: dx * dy < 0)
        ..close();
      canvas.drawPath(corner, fill);
    }
  }
}

/// Draws a whole print (by [content], into [size] at the canvas origin) as
/// [WornSheet] shows it, for a saved file: the sheet on a dark scanner bed.
void paintWornSheet(
  Canvas canvas,
  Size size,
  PaperWear wear,
  void Function(Canvas canvas) content, {
  Rect? window,
  Color paper = const Color(0xFFE9E8E4),
  double corner = 0,
}) {
  final rect = Offset.zero & size;
  canvas.drawRect(rect, Paint()..color = const Color(0xFF26231F));
  canvas.save();
  canvas.clipPath(wear.outline(size, corner: corner));
  content(canvas);
  if (window != null) wear.paintWindow(canvas, window, paper);
  wear.paintOver(canvas, size, corner: corner);
  canvas.restore();
}

/// [child] (a whole print) as a real sheet: cut to [PaperWear.outline], the
/// light and handling over it, its own shadow from that outline (lifted a
/// little more at one end: the curl). [window]: an instant print's picture
/// rect in a given size, for its mask and developer's edge, on [paper].
class WornSheet extends StatelessWidget {
  const WornSheet({
    super.key,
    required this.wear,
    required this.child,
    this.window,
    this.paper = const Color(0xFFE9E8E4),
    this.shadow = true,
    this.corner = 0,
  });

  final PaperWear wear;
  final Widget child;
  final Rect Function(Size size)? window;
  final Color paper;
  final bool shadow;

  /// The print's own corner radius (see [PaperWear.outline]).
  final double corner;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      // (Run Speed Test: a plain sheet, as without wear)
      if (SpeedTests.noWear.value) {
        return BakedBoxShadow(
          shadows: shadow && !SpeedTests.noPrintShadows.value
              ? const [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(2, 4))]
              : const [],
          child: child,
        );
      }
      final shape = wear.outline(size, corner: corner);
      return CustomPaint(
        painter: shadow && !SpeedTests.noPrintShadows.value ? _SheetShadow(shape, wear.seed) : null,
        child: ClipPath(
          clipper: _PathClip(shape),
          clipBehavior: SpeedTests.noSheetClip.value ? Clip.none : Clip.antiAlias,
          child: CustomPaint(foregroundPainter: _Over(wear, window?.call(size), paper, corner), child: child),
        ),
      );
    },
  );
}

class _PathClip extends CustomClipper<Path> {
  _PathClip(this.path);
  final Path path;

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(_PathClip old) => old.path != path;
}

class _Over extends CustomPainter {
  _Over(this.wear, this.window, this.paper, this.corner);
  final PaperWear wear;
  final Rect? window;
  final Color paper;
  final double corner;

  @override
  void paint(Canvas canvas, Size size) {
    if (window case final w?) wear.paintWindow(canvas, w, paper);
    // (Run Speed Test "old paper": the shading drawn live, as before 2.5.15)
    if (SpeedTests.oldPaper.value) {
      wear.paintOver(canvas, size, corner: corner);
      return;
    }
    wear.paintToneBaked(canvas, size, corner: corner);
    wear.paintOver(canvas, size, corner: corner, tone: false);
  }

  @override
  bool shouldRepaint(_Over old) =>
      old.wear.seed != wear.seed ||
      old.wear.level != wear.level ||
      old.window != window ||
      old.paper != paper ||
      old.corner != corner;
}

class _SheetShadow extends CustomPainter {
  _SheetShadow(this.shape, this.seed);
  final Path shape;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final u = math.min(size.width, size.height);
    // One soft shadow from the sheet's own outline, falling a little
    // further at one end (the curl lifts it). One blur: a board holds many.
    final lift = math.Random(seed).nextBool();
    final m = Matrix4.identity()
      ..translateByDouble(u * 0.01, u * 0.02, 0, 1)
      ..scaleByDouble(1, lift ? 1.01 : 0.997, 1, 1);
    // (pre-blurred from the outline's box: a live blur per print cost the
    // GPU most of each frame on a full board)
    BakedShadow.paint(
      canvas,
      shape.transform(m.storage).getBounds(),
      sigma: math.max(2, u * 0.02),
      color: const Color(0x66000000),
      radius: u * 0.01,
    );
  }

  @override
  bool shouldRepaint(_SheetShadow old) => old.shape != shape;
}
