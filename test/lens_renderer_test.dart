import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:darkroom/core/processing/filter_glass.dart';
import 'package:darkroom/core/processing/lens_renderer.dart';
import 'package:darkroom/features/cameras/domain/camera_catalog.dart';
import 'package:darkroom/features/cameras/domain/camera_spec.dart';
import 'package:darkroom/features/camera/application/lens_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Every lens draws into a photo (the sample prints' sunset), keeps its
/// size, and changes it; the shader declares the uniforms the preview sets.
/// SHOTS=dir saves each.
void main() {
  final shots = Platform.environment['SHOTS'];

  test('each lens renders', () {
    final base = img.decodeJpg(File('assets/samples/sunset.jpg').readAsBytesSync())!;
    final small = img.copyResize(base, width: 600);
    final w = small.width, h = small.height;
    final src = small.convert(numChannels: 3).toUint8List();
    for (final lens in LensKind.values) {
      final data = Uint8List.fromList(src);
      final clock = Stopwatch()..start();
      LensRenderer(lens).render(data, w, h);
      expect(data.length, src.length);
      // (the colour filter bends nothing: its glass is FilterGlass.apply)
      if (!lens.plain && lens != LensKind.colorFilter) expect(data, isNot(equals(src)), reason: lens.name);
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)), reason: '${lens.name} too slow');
      if (shots != null) {
        final out = img.Image.fromBytes(width: w, height: h, bytes: data.buffer, numChannels: 3);
        File('$shots/lens_${lens.name}.jpg').writeAsBytesSync(img.encodeJpg(out, quality: 88));
      }
    }
  });

  test('the colour filter: every camera has it; each glass its own colour', () {
    for (final c in [...CameraCatalog.film, ...CameraCatalog.digital]) {
      expect(c.lenses, contains(LensKind.colorFilter), reason: c.id);
    }
    final base = img.decodeJpg(File('assets/samples/sunset.jpg').readAsBytesSync())!;
    final small = img.copyResize(base, width: 300).convert(numChannels: 3);
    final src = small.toUint8List();
    final means = <List<double>>[];
    for (final g in FilterGlass.values) {
      final data = Uint8List.fromList(src);
      g.apply(data, small.width, small.height);
      expect(data, isNot(equals(src)), reason: g.name);
      final m = [0.0, 0.0, 0.0];
      for (var i = 0; i < data.length; i += 3) {
        for (var c = 0; c < 3; c++) {
          m[c] += data[i + c] / (data.length / 3);
        }
      }
      means.add(m);
      // the photo's glass and the video's LUTs agree (the middle and the edge)
      for (final atEdge in [false, true]) {
        final cube = g.cube(atEdge: atEdge, n: 5).trim().split('\n').skip(2).toList();
        final (r, gg, b) = g.grade(0.5, 0.25, 0.75, atEdge: atEdge);
        // (red fastest: r 0.5, g 0.25, b 0.75 on a 5-step cube)
        final mid = cube[3 * 25 + 1 * 5 + 2].split(' ').map(double.parse).toList();
        expect(mid[0], closeTo(r, 1e-4));
        expect(mid[1], closeTo(gg, 1e-4));
        expect(mid[2], closeTo(b, 1e-4));
      }
      // the shadows stay clean, the light tones take the glass
      final (dr, dg, db) = g.grade(0.12, 0.1, 0.14);
      expect(
        [dr - 0.12, dg - 0.1, db - 0.14].map((d) => d.abs()).reduce(math.max),
        lessThan(0.002),
        reason: g.name,
      );
      final (lr, lg, lb) = g.grade(0.85, 0.85, 0.85);
      expect(
        [lr - 0.85, lg - 0.85, lb - 0.85].map((d) => d.abs()).reduce(math.max),
        greaterThan(0.04),
        reason: g.name,
      );
      // and greys keep about their brightness (the meter reads through it;
      // the densest glass darkens them a little)
      double lin(double c) => c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
      expect(0.2126 * lin(lr) + 0.7152 * lin(lg) + 0.0722 * lin(lb), closeTo(lin(0.85), 0.1), reason: g.name);
      // the colour turns towards the corners
      final (er, eg, eb) = g.grade(0.85, 0.85, 0.85, atEdge: true);
      expect(
        [er - lr, eg - lg, eb - lb].map((d) => d.abs()).reduce(math.max),
        greaterThan(0.02),
        reason: g.name,
      );
      expect(g.uniforms.length, 28, reason: g.name);
    }
    expect(FilterGlass.edgeMix(0), 0);
    expect(FilterGlass.edgeMix(1), 1);
    // no two glasses alike (mean colour at least a few levels apart)
    for (var i = 0; i < means.length; i++) {
      for (var j = i + 1; j < means.length; j++) {
        final d = [for (var c = 0; c < 3; c++) (means[i][c] - means[j][c]).abs()].reduce(math.max);
        expect(d, greaterThan(4), reason: '${FilterGlass.values[i].name} vs ${FilterGlass.values[j].name}');
      }
    }
  });

  test('the tele converter: right after the fish-eye, only with a telephoto; no tilt-shift', () {
    for (final c in [...CameraCatalog.film, ...CameraCatalog.digital]) {
      expect(c.lenses, isNot(contains(LensKind.tiltShift)), reason: c.id);
      if (!c.lenses.contains(LensKind.tele)) continue;
      expect(c.lenses.indexOf(LensKind.tele), c.lenses.indexOf(LensKind.fisheye) + 1, reason: c.id);
      expect(lensesFor(c, true), isNot(contains(LensKind.tele)), reason: c.id);
      expect(lensesFor(c, true, tele: true), contains(LensKind.tele), reason: c.id);
    }
    expect(LensKind.tele.plain, isTrue);
    expect(changesCamera(LensKind.standard, LensKind.tele), isTrue);
    expect(changesCamera(LensKind.soft, LensKind.swirl), isFalse);
  });

  test('soft focus only where the plastic lens is not; every lens camera starts standard', () {
    for (final c in [...CameraCatalog.film, ...CameraCatalog.digital]) {
      expect(c.lenses.first, LensKind.standard, reason: c.id);
      expect(c.lenses.contains(LensKind.soft) && c.lenses.contains(LensKind.plastic), isFalse, reason: c.id);
    }
  });

  test('fish-eye: a circle on black, the black untouched by the film after', () {
    final base = img.decodeJpg(File('assets/samples/bridge.jpg').readAsBytesSync())!;
    final small = img.copyResize(base, width: 450, height: 300);
    final w = small.width, h = small.height;
    final data = small.convert(numChannels: 3).toUint8List();
    const fish = LensRenderer(LensKind.fisheye);
    fish.render(data, w, h);
    int at(int x, int y) => data[(y * w + x) * 3] + data[(y * w + x) * 3 + 1] + data[(y * w + x) * 3 + 2];
    expect(at(2, 2), 0); // a corner: black
    expect(at(w ~/ 2, h ~/ 2), greaterThan(0)); // the middle: picture
    // the film's grain and fade land everywhere: the finish blacks it out again
    for (var i = 0; i < data.length; i++) {
      data[i] = (data[i] + 18 + (i * 7919) % 23).clamp(0, 255);
    }
    fish.finish(data, w, h);
    expect(at(2, 2), 0);
    expect(at(w - 3, h - 3), 0);
    // the outside stays dark (a faint rainbow at most)
    final i = ((h ~/ 2) * w + (w ~/ 2 + (0.48 * h).round() + 6)) * 3;
    expect(data[i] + data[i + 1] + data[i + 2], lessThan(120));
    if (shots != null) {
      final out = img.Image.fromBytes(width: w, height: h, bytes: data.buffer, numChannels: 3);
      File('$shots/lens_fisheye_finished.jpg').writeAsBytesSync(img.encodeJpg(out, quality: 92));
    }
  });

  test('shaders/lens.frag: size, lens, frame, picture; no GLES flip', () {
    final src = File('shaders/lens.frag').readAsStringSync();
    expect(RegExp(r'^uniform vec2 uSize;', multiLine: true).hasMatch(src), isTrue);
    expect(RegExp(r'^uniform float uLens;', multiLine: true).hasMatch(src), isTrue);
    expect(RegExp(r'^uniform vec4 uCrop;', multiLine: true).hasMatch(src), isTrue);
    // the colour filter's glass: 28 floats after the frame (7-34), in order
    final glass = RegExp(
      r'^uniform vec4 (uGlassA|uGlassB|uGlassC|uEdgeA|uEdgeB|uEdgeC|uTint);',
      multiLine: true,
    ).allMatches(src).map((m) => m.group(1)).toList();
    expect(glass, ['uGlassA', 'uGlassB', 'uGlassC', 'uEdgeA', 'uEdgeB', 'uEdgeC', 'uTint']);
    expect(src.indexOf('uniform vec4 uCrop;'), lessThan(src.indexOf('uniform vec4 uGlassA;')));
    for (final g in FilterGlass.values) {
      expect(g.uniforms.length, 28, reason: g.name);
    }
    // and its numbers are the photo's
    for (final (name, v) in [
      ('GLASS_LIGHT_FROM', FilterGlass.lightFrom),
      ('GLASS_LIGHT_TO', FilterGlass.lightTo),
      ('GLASS_KEEP', FilterGlass.keep),
      ('GLASS_EDGE_FROM', FilterGlass.edgeFrom),
      ('GLASS_GLOW', FilterGlass.glow),
      ('GLASS_GLOW_FROM', FilterGlass.glowFrom),
      ('GLASS_GLOW_SIZE', FilterGlass.glowSize),
    ]) {
      expect(src, contains('#define $name $v\n'), reason: name);
    }
    // the fish-eye's numbers are the photo's
    for (final (name, v) in [
      ('FISH_FILL', LensRenderer.fishFill),
      ('FISH_FILL_WIDE', LensRenderer.fishFillWide),
      ('FISH_CAP', LensRenderer.fishCap),
      ('FISH_CA', LensRenderer.fishCa),
      ('FISH_BEVEL', LensRenderer.fishBevel),
      ('FISH_JOG', LensRenderer.fishJog),
      ('FISH_RAINBOW', LensRenderer.fishRainbow),
    ]) {
      expect(src, contains('#define $name $v'), reason: name);
    }
    expect(RegExp(r'^uniform sampler2D', multiLine: true).allMatches(src).length, 1);
    expect(src, isNot(contains('IMPELLER_TARGET_OPENGLES')));
    // every lens the app knows has its branch
    for (final l in LensKind.values) {
      if (!l.plain) expect(src, contains('lens == ${l.index}'), reason: l.name);
    }
    expect(src, isNot(contains('lens == ${LensKind.values.length}')));
    // the plain ones draw nothing: the shader's last branch (the plain picture)
    expect(src, isNot(contains('lens == ${LensKind.tele.index}')));
  });
}
