import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../processing/fe2/fe2_math.dart';

/// The light a shot was taken in, from the phone's own auto white balance at
/// the shutter (Film Engine 2 puts back the cast the phone took out).
///
/// iPhone: the camera's gains as a colour temperature (AVFoundation does the
/// sums; packages/camera_avfoundation, DarkroomControls). Android: the gains
/// of the latest viewfinder frame (packages/camera_android_camerax,
/// DarkroomWhiteBalance) through the sensor's two colour matrices, the way
/// raw converters find a shot's temperature ([kelvinFromGains]).
class WhiteBalance {
  const WhiteBalance._();

  static const _android = MethodChannel('darkroom/display');
  static const _ios = MethodChannel('darkroom/camera_control');

  /// The last reading, for Debug > Film Engine 2.
  static String? last;

  /// The last good reading and when (the viewfinder asks every 2 s too).
  static ((double, double), DateTime)? _good;

  /// How old that may be to stand in for a reading that didn't come.
  static const goodFor = Duration(seconds: 10);

  /// The light as measured (Fe2Light.measured: kelvin and tint), or null if
  /// the phone didn't say. A camera being swapped or closed right after the
  /// shutter gives no answer (or a late one): the last one stands in, if
  /// it's only seconds old.
  static Future<String?> light() async {
    try {
      final r = await read().timeout(const Duration(milliseconds: 300));
      if (r == null) return _recent('no reading');
      last = '${r.$1.round()} K, tint ${r.$2.toStringAsFixed(3)}: ${lightFor(r.$1, r.$2)}';
      return Fe2Light.measured(r.$1, r.$2);
    } catch (e) {
      return _recent('no reading: $e');
    }
  }

  static String? _recent(String why) {
    final good = _good;
    final age = good == null ? null : DateTime.now().difference(good.$2);
    if (good == null || age! > goodFor) {
      last = why;
      return null;
    }
    final (k, duv) = good.$1;
    last =
        '${k.round()} K, tint ${duv.toStringAsFixed(3)}: ${lightFor(k, duv)} (${age.inSeconds} s old; $why)';
    return Fe2Light.measured(k, duv);
  }

  /// The phone's answer, replaced in tests.
  @visibleForTesting
  static Future<(double, double)?> Function()? phoneForTest;

  @visibleForTesting
  static void forgetForTest({Duration? age}) {
    final good = _good;
    _good = age == null || good == null ? null : (good.$1, good.$2.subtract(age));
  }

  /// Debug > Film Engine 2 > Light: what the phone gives now (its raw
  /// numbers), what that comes to, and the cast the engine puts back.
  static Future<String> probe(List<double> Function(String light)? cast) async {
    final out = <String>[];
    try {
      Map<String, Object?>? m;
      if (Platform.isIOS) {
        m = await _ios.invokeMapMethod<String, Object?>('whiteBalance');
      } else if (Platform.isAndroid) {
        m = await _android.invokeMapMethod<String, Object?>('whiteBalance');
      }
      if (m == null) {
        out.add('The phone gave no white balance (no camera open?)');
      } else {
        for (final e in m.entries) {
          final v = e.value;
          out.add(
            '  ${e.key}: ${v is List ? v.map((x) => x is num ? x.toStringAsFixed(4) : '$x').join(' ') : v}',
          );
        }
        out.insert(0, 'Raw from the phone:');
      }
      final r = await read();
      if (r == null) {
        out.add('Reading: none (too old, or missing numbers)');
      } else {
        final l = Fe2Light.measured(r.$1, r.$2);
        out.add(
          'Reading: ${r.$1.round()} K, tint ${r.$2.toStringAsFixed(4)}: nearest ${lightFor(r.$1, r.$2)}',
        );
        if (cast != null) {
          out.add(
            'Cast put back (stops r/g/b, from day light): '
            '${cast(l).map((c) => c.toStringAsFixed(2)).join(' / ')}',
          );
        }
      }
    } catch (e) {
      out.add('Reading failed: $e');
    }
    return out.join('\n');
  }

  /// (kelvin, Duv: + green, - magenta; 0 on iPhone), or null.
  static Future<(double, double)?> read() async {
    final r = await (phoneForTest ?? _ask)();
    if (r != null) _good = (r, DateTime.now());
    return r;
  }

  static Future<(double, double)?> _ask() async {
    if (Platform.isIOS) {
      final m = await _ios.invokeMapMethod<String, Object?>('whiteBalance');
      final k = (m?['kelvin'] as num?)?.toDouble();
      return k == null || !k.isFinite ? null : (k, 0.0);
    }
    if (!Platform.isAndroid) return null;
    final m = await _android.invokeMapMethod<String, Object?>('whiteBalance');
    if (m == null || ((m['ageMs'] as num?) ?? 1e9) > 5000) return null;
    List<double>? list(String k) => (m[k] as List?)?.map((v) => (v as num).toDouble()).toList();
    final gains = list('gains'), cm1 = list('cm1');
    if (gains == null || gains.length != 3 || cm1 == null) return null;
    return kelvinFromGains(
      gains,
      cm1: cm1,
      cm2: list('cm2'),
      cal1: list('cal1'),
      cal2: list('cal2'),
      ill1: m['ill1'] as int?,
      ill2: m['ill2'] as int?,
    );
  }

  /// The nearest of the engine's named lights for a colour temperature and
  /// tint (the engine itself places the reading between them, Fe2Light).
  static String lightFor(double kelvin, double duv) => Fe2Light.name(Fe2Light.measured(kelvin, duv));

  /// EXIF / DNG light source codes: their colour temperatures.
  @visibleForTesting
  static double? kelvinOfIlluminant(int? code) => switch (code) {
    1 || 4 || 9 => 5500, // daylight, flash, fine weather
    2 => 4200, // fluorescent
    3 || 17 => 2856, // tungsten, standard A
    10 => 6500, // cloudy
    11 => 7500, // shade
    12 => 6430, // daylight fluorescent
    13 => 5000, // day white fluorescent
    14 => 4150, // cool white fluorescent
    15 => 3525, // white fluorescent
    18 => 4874, // standard B
    19 => 6774, // standard C
    20 => 5503, // D55
    21 => 6504, // D65
    22 => 7504, // D75
    23 => 5003, // D50
    24 => 3200, // ISO studio tungsten
    _ => null,
  };

  /// The light's (kelvin, Duv) from the auto white balance's [gains] (red,
  /// green, blue): the sensor sees a neutral grey as 1 / gains, and the
  /// sensor's matrices (XYZ to sensor, [cm1] at light [ill1] and [cm2] at
  /// [ill2], each after its calibration) turn that back into a colour, with
  /// the matrices mixed by 1/kelvin until it settles (DNG spec, chapter 6).
  static (double, double)? kelvinFromGains(
    List<double> gains, {
    required List<double> cm1,
    List<double>? cm2,
    List<double>? cal1,
    List<double>? cal2,
    int? ill1,
    int? ill2,
  }) {
    if (gains.any((g) => !(g > 0))) return null;
    final neutral = [for (final g in gains) gains[1] / g];
    final m1 = cal1 == null ? cm1 : _mul(cal1, cm1);
    final t1 = kelvinOfIlluminant(ill1) ?? 2856;
    final m2 = cm2 == null ? null : (cal2 == null ? cm2 : _mul(cal2, cm2));
    final t2 = kelvinOfIlluminant(ill2) ?? 6504;
    var t = 5000.0;
    List<double>? xyz;
    for (var i = 0; i < 20; i++) {
      var m = m1;
      if (m2 != null && t1 != t2) {
        final w = ((1 / t - 1 / t2) / (1 / t1 - 1 / t2)).clamp(0.0, 1.0);
        m = [for (var k = 0; k < 9; k++) w * m1[k] + (1 - w) * m2[k]];
      }
      final inv = _inverse(m);
      if (inv == null) return null;
      xyz = [
        for (var r = 0; r < 3; r++)
          inv[r * 3] * neutral[0] + inv[r * 3 + 1] * neutral[1] + inv[r * 3 + 2] * neutral[2],
      ];
      final s = xyz[0] + xyz[1] + xyz[2];
      if (!(s > 0)) return null;
      final next = _mccamy(xyz[0] / s, xyz[1] / s).clamp(1500.0, 12000.0);
      if ((next - t).abs() < 1) {
        t = next;
        break;
      }
      t = next;
    }
    final s = xyz![0] + xyz[1] + xyz[2];
    final x = xyz[0] / s, y = xyz[1] / s;
    final d = -2 * x + 12 * y + 3;
    final u = 4 * x / d, v = 6 * y / d;
    final (pu, pv) = _planck(t);
    final duv = math.sqrt((u - pu) * (u - pu) + (v - pv) * (v - pv)) * (v >= pv ? 1 : -1);
    return (t, duv);
  }

  static double _mccamy(double x, double y) {
    final n = (x - 0.3320) / (0.1858 - y);
    return 449 * n * n * n + 3525 * n * n + 6823.3 * n + 5520.33;
  }

  /// The Planckian locus in CIE 1960 uv (Krystek).
  static (double, double) _planck(double t) => (
    (0.860117757 + 1.54118254e-4 * t + 1.28641212e-7 * t * t) /
        (1 + 8.42420235e-4 * t + 7.08145163e-7 * t * t),
    (0.317398726 + 4.22806245e-5 * t + 4.20481691e-8 * t * t) /
        (1 - 2.89741816e-5 * t + 1.61456053e-7 * t * t),
  );

  static List<double> _mul(List<double> a, List<double> b) => [
    for (var r = 0; r < 3; r++)
      for (var c = 0; c < 3; c++) a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c],
  ];

  static List<double>? _inverse(List<double> m) {
    final a = m[0], b = m[1], c = m[2], d = m[3], e = m[4], f = m[5], g = m[6], h = m[7], i = m[8];
    final det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    if (det.abs() < 1e-12) return null;
    return [
      (e * i - f * h) / det,
      (c * h - b * i) / det,
      (b * f - c * e) / det,
      (f * g - d * i) / det,
      (a * i - c * g) / det,
      (c * d - a * f) / det,
      (d * h - e * g) / det,
      (b * g - a * h) / det,
      (a * e - b * d) / det,
    ];
  }
}
