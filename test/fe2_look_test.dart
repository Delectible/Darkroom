import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:darkroom/core/processing/fe2/fe2_cpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_look.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/fe2/fe2_program.dart';
import 'package:darkroom/core/processing/film/film_lut.dart';
import 'package:darkroom/core/shaders/fe2_viewfinder.dart';
import 'package:flutter_test/flutter_test.dart';

/// Film Engine 2 as the default (2.6.8): the viewfinder's look, the light
/// between the named lights, the exposure dial within the camera's range,
/// the Debug log kept across launches.
void main() {
  final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());

  group('the viewfinder look (Fe2Look)', () {
    // The LUT is the engine on a flat field: a whole frame of one colour
    // through the real chain (every blur, the lens, the glass) prints, in
    // its middle, as the LUT's entry for that colour.
    for (final (stock, glass, light) in [
      ('sunny100', null, 'day'),
      ('soft400', 'lilac', '2850K/0.000'),
      ('noir400', 'sunset', 'day'),
      ('instant', 'rose', '6500K/0.000'),
      ('snapshot27', null, '4000K/0.008'),
    ]) {
      test('$stock, ${glass ?? 'no glass'}, $light: a flat frame prints as its LUT entry', () {
        final strip = Fe2Look.strip(pack, stock, glass: glass, light: light);
        final st = pack.stocks[stock]!;
        final shot = Fe2Shot(light: light, glass: glass);
        final meter = Fe2Look.sceneMeter(pack, st, shot);
        const n = Fe2Look.size;
        var worst = 0;
        for (final (r, g, b) in [
          (4, 4, 4),
          (16, 16, 16),
          (26, 22, 12),
          (8, 20, 28),
          (30, 30, 30),
          (20, 6, 10),
        ]) {
          const w = 48, h = 32;
          final px = Float32List(w * h * 4);
          for (var i = 0; i < w * h; i++) {
            px[i * 4] = LutShaper.decode(r / (n - 1));
            px[i * 4 + 1] = LutShaper.decode(g / (n - 1));
            px[i * 4 + 2] = LutShaper.decode(b / (n - 1));
          }
          final dev = Fe2CpuDevice();
          final frame = Fe2Frame(pack, st, shot, w, h);
          final (out, _) = Fe2Program(
            dev,
            frame,
            seed: 0,
            meter: meter,
            grain: false,
          ).render(dev.linear(px, w, h), linear: true);
          final rgb = dev.bytes(out);
          final mid = ((h ~/ 2) * w + w ~/ 2) * 3;
          final e = (g * n * n + b * n + r) * 4;
          for (var c = 0; c < 3; c++) {
            worst = math.max(worst, (rgb[mid + c] - strip[e + c]).abs());
          }
        }
        // (the scan's dither: a level either way)
        expect(worst, lessThanOrEqualTo(2));
      });
    }

    test('every stock and glass builds, and the glass shows', () {
      for (final id in pack.stocks.keys) {
        final plain = Fe2Look.strip(pack, id);
        expect(plain.length, Fe2Look.size * Fe2Look.size * Fe2Look.size * 4);
        for (final g in pack.stocks[id]!.glass.keys) {
          final s = Fe2Look.strip(pack, id, glass: g);
          var diff = 0.0;
          for (var i = 0; i < s.length; i += 4) {
            diff +=
                (s[i] - plain[i]).abs() + (s[i + 1] - plain[i + 1]).abs() + (s[i + 2] - plain[i + 2]).abs();
          }
          expect(diff / (s.length / 4 * 3), greaterThan(2), reason: '$id + $g');
        }
      }
    });

    test('the meter scene sits where real photos do (the 20 samples: ref -2.57, white 0.83)', () {
      final m = Fe2Look.sceneMeter(pack, pack.stocks['sunny100']!, const Fe2Shot());
      expect(m.ref, closeTo(-2.6, 0.2));
      expect(m.white, closeTo(0.8, 0.05));
    });

    test('the viewfinder vignette matches the engine at the corners', () {
      for (final s in pack.stocks.values) {
        final v = Fe2Look.vignette(s);
        expect(1 - v, closeTo(math.pow(2.0, -s.camera.vignette), 1e-9));
      }
    });
  });

  group('the light (Fe2Light)', () {
    test('named lights are as they were', () {
      for (final e in pack.lights.entries) {
        expect(Fe2Light.cast(pack, e.key), e.value);
      }
    });

    test('a reading at a named light\'s temperature is that light', () {
      for (final (name, k) in Fe2Light.anchors) {
        final c = Fe2Light.cast(pack, Fe2Light.measured(k, 0));
        for (var i = 0; i < 3; i++) {
          expect(c[i], closeTo(pack.lights[name]![i], 0.01), reason: name);
        }
      }
    });

    test('no jump across a boundary (2390 K and 2410 K were fire and tungsten)', () {
      final a = Fe2Light.cast(pack, '2390K/0.000'), b = Fe2Light.cast(pack, '2410K/0.000');
      for (var i = 0; i < 3; i++) {
        expect((a[i] - b[i]).abs(), lessThan(0.05));
      }
      expect(Fe2Light.name('2390K/0.000'), 'fire');
      expect(Fe2Light.name('2410K/0.000'), 'tungsten');
    });

    test('warmer is warmer all the way, green leans to fluorescent', () {
      var last = Fe2Light.cast(pack, '1800K/0.000');
      for (var k = 1900; k <= 9000; k += 100) {
        final c = Fe2Light.cast(pack, '${k}K/0.000');
        expect(c[0] - c[2], lessThanOrEqualTo(last[0] - last[2] + 1e-9), reason: '$k K');
        last = c;
      }
      final green = Fe2Light.cast(pack, '5000K/0.012'), plain = Fe2Light.cast(pack, '5000K/0.000');
      expect(green[1], greaterThan(plain[1] + 0.2));
    });

    test('a broken reading is daylight; the reading parses back', () {
      expect(Fe2Light.cast(pack, 'nonsense'), pack.lights['day']);
      expect(Fe2Light.parse(Fe2Light.measured(2650.4, -0.0123)), (2650.0, -0.012));
    });

    test('the viewfinder light moves in steps, not with every flicker', () {
      final a = Fe2LiveLight.next(null, 2700, 0)!;
      expect(Fe2LiveLight.next((a.$1, a.$2), 2720, 0.001), isNull);
      expect(Fe2LiveLight.next((a.$1, a.$2), 3300, 0), isNotNull);
      expect(Fe2LiveLight.next((a.$1, a.$2), 2700, 0.008), isNotNull);
    });
  });

  group('the exposure dial', () {
    Fe2Frame frame(String stock, double? ev, double comp) =>
        Fe2Frame(pack, pack.stocks[stock]!, Fe2Shot(ev: ev, comp: comp), 300, 200);
    double lo(String stock) {
      final s = pack.stocks[stock]!, cam = s.camera;
      return log2(cam.aperture * cam.aperture / cam.slowest) - log2(s.iso / 100);
    }

    test('an automatic camera: the dial is the film\'s within its range', () {
      final s = pack.stocks['sunny100']!;
      final mid = lo('sunny100') + 4;
      expect(frame('sunny100', mid, 1).exposure, closeTo(s.camera.bias, 1e-9));
      expect(frame('sunny100', mid, -1).exposure, closeTo(s.camera.bias, 1e-9));
    });

    test('...and can\'t take it past the widest aperture at the slowest shutter', () {
      final s = pack.stocks['sunny100']!;
      // the scene just dark enough for the widest setting: +1 on the dial
      // can't open up further, so the film gets none of it
      expect(frame('sunny100', lo('sunny100'), 1).exposure, closeTo(s.camera.bias - 1, 1e-9));
      expect(frame('sunny100', lo('sunny100'), 0).exposure, closeTo(s.camera.bias, 1e-9));
    });

    test('a fixed camera exposes the same whatever the phone did', () {
      final a = frame('snapshot27', 11, 0), b = frame('snapshot27', 11, 1);
      expect(b.exposure, closeTo(a.exposure - 1, 1e-9));
    });
  });

  group('the Debug log', () {
    test('a shot\'s line survives the round trip', () {
      final e = Fe2LogEntry(DateTime(2026, 12, 21, 23, 30, 13), 'ektar100', 2000, 3000, 4800, 'note');
      final back = Fe2LogEntry.fromJson(e.toJson())!;
      expect(back.toString(), e.toString());
      expect(Fe2LogEntry.fromJson({'at': 'x'}), isNull);
    });

    test('Engine 2 on the CPU is the default', () {
      expect(Fe2Engine.mode, Fe2Mode.cpu);
    });
  });
}
