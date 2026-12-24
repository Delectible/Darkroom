import 'dart:async';
import 'dart:io';

import 'package:darkroom/core/device/white_balance.dart';
import 'package:flutter_test/flutter_test.dart';

/// The light's colour temperature from the phone's white balance gains.
void main() {
  // A sensor that sees linear sRGB: XYZ -> camera is sRGB's own matrix.
  const xyzToRgb = [3.2406, -1.5372, -0.4986, -0.9689, 1.8758, 0.0415, 0.0557, -0.2040, 1.0570];

  List<double> gainsFor(List<double> whiteXyz) {
    final n = [
      for (var r = 0; r < 3; r++)
        xyzToRgb[r * 3] * whiteXyz[0] + xyzToRgb[r * 3 + 1] * whiteXyz[1] + xyzToRgb[r * 3 + 2] * whiteXyz[2],
    ];
    return [for (final v in n) n[1] / v];
  }

  (double, double) of(List<double> white) =>
      WhiteBalance.kelvinFromGains(gainsFor(white), cm1: xyzToRgb, cm2: xyzToRgb, ill1: 17, ill2: 21)!;

  test('daylight, tungsten and in between come out at their temperatures', () {
    expect(of([0.9505, 1, 1.0888]).$1, closeTo(6504, 60)); // D65
    expect(of([1.0985, 1, 0.3558]).$1, closeTo(2856, 40)); // A
    expect(of([0.9642, 1, 0.8251]).$1, closeTo(5003, 50)); // D50
    expect(of([0.9505, 1, 1.0888]).$2.abs(), lessThan(0.004));
  });

  test('with the calibration and two different matrices', () {
    final cal = [1.1, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.9];
    final r = WhiteBalance.kelvinFromGains(
      gainsFor([1.0985, 1, 0.3558]).indexed.map((e) => e.$2 / [1.1, 1.0, 0.9][e.$1]).toList(),
      cm1: xyzToRgb,
      cm2: xyzToRgb,
      cal1: cal,
      cal2: cal,
      ill1: 17,
      ill2: 21,
    )!;
    expect(r.$1, closeTo(2856, 40));
  });

  test('a broken reading gives nothing', () {
    expect(WhiteBalance.kelvinFromGains([0, 1, 1], cm1: xyzToRgb), isNull);
    expect(WhiteBalance.kelvinFromGains([1, 1, 1], cm1: List.filled(9, 0)), isNull);
  });

  test('temperatures map to the engine\'s lights', () {
    expect(WhiteBalance.lightFor(1900, 0), 'fire');
    expect(WhiteBalance.lightFor(2850, 0), 'tungsten');
    expect(WhiteBalance.lightFor(4000, 0), 'mixed');
    expect(WhiteBalance.lightFor(4000, 0.012), 'fluorescent');
    expect(WhiteBalance.lightFor(5500, 0), 'day');
    expect(WhiteBalance.lightFor(6800, 0), 'overcast');
    expect(WhiteBalance.lightFor(9000, 0), 'shade');
  });

  test('the native halves are in place (both camera plugin copies, MainActivity)', () {
    const cx = 'packages/camera_android_camerax/android/src/main/java/io/flutter/plugins/camerax';
    expect(File('$cx/DarkroomWhiteBalance.java').existsSync(), isTrue);
    expect(
      File('$cx/PreviewProxyApi.java').readAsStringSync(),
      contains('setSessionCaptureCallback(DarkroomWhiteBalance.callback)'),
    );
    expect(
      File('android/app/src/main/kotlin/com/dingo/darkroom/MainActivity.kt').readAsStringSync(),
      contains('"whiteBalance" -> result.success(whiteBalance())'),
    );
    expect(
      File(
        'packages/camera_avfoundation/darwin/camera_avfoundation/Sources/camera_avfoundation/DarkroomControls.swift',
      ).readAsStringSync(),
      contains('case "whiteBalance":'),
    );
  });

  test('no answer at the shutter: the last reading, if only seconds old', () async {
    addTearDown(() {
      WhiteBalance.phoneForTest = null;
      WhiteBalance.forgetForTest();
    });
    WhiteBalance.forgetForTest();
    WhiteBalance.phoneForTest = () async => null;
    expect(await WhiteBalance.light(), isNull);
    WhiteBalance.phoneForTest = () async => (4273.0, 0.0);
    final measured = await WhiteBalance.light();
    expect(measured, isNotNull);
    // none, an error, too slow
    for (final phone in <Future<(double, double)?> Function()>[
      () async => null,
      () async => throw StateError('closed'),
      () => Completer<(double, double)?>().future,
    ]) {
      WhiteBalance.phoneForTest = phone;
      expect(await WhiteBalance.light(), measured);
      expect(WhiteBalance.last, contains('s old'));
    }
    WhiteBalance.forgetForTest(age: const Duration(seconds: 11));
    expect(await WhiteBalance.light(), isNull);
  });
}
