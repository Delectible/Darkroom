import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, NavigatorState;
import 'package:image/image.dart' as img;

import '../../features/cameras/domain/camera_catalog.dart';
import '../device/heat.dart';
import '../processing/crop_math.dart';
import '../processing/fe2/fe2_engine.dart';
import '../processing/fe2/fe2_photo.dart';
import '../processing/film/film_profile.dart';
import '../processing/photo_pipeline.dart';
import 'speed_test_run.dart';

/// Debug > Phone Check: every measurement worth asking for after a build,
/// one after another, in one report to paste. The camera swipe and the
/// corkboard first (a phone warmed by developing would drop frames), then
/// the Decode Test, then made-up photos through Film Engine 2, as many at
/// once as real ones, for [developFor]: a slow phone does fewer, not longer.
///
/// The photos are made here, live in a temporary folder and never reach the
/// board, the darkroom's guesses or Film Engine 2's list of shots. They
/// skip the camera, so this says nothing about that. Leaving the app or
/// closing the window stops it at once, with a report of what was measured
/// until then (photos being developed finish unseen, then their files go).
class PhoneCheck {
  PhoneCheck({
    this.photos = 10,
    this.width = 4032,
    this.height = 3024,
    this.developFor = const Duration(seconds: 30),
    Future<String> Function()? decodeTest,
  }) : _decodeTest = decodeTest ?? Fe2Engine.decodeTest;

  /// No photo is started after this long (the ones begun are finished).
  final Duration developFor;

  /// The most sample photos, and their size (12 megapixels, as the phones').
  final int photos, width, height;
  final Future<String> Function() _decodeTest;

  static const _folder = 'phone_check_';

  /// What it's doing, and how far along (0 to 1).
  final status = ValueNotifier<(String, double)>(('Getting ready...', 0));

  bool get stopped => _why != null;
  String? _why;
  final _halt = Completer<void>();

  /// [work], or null as soon as the check is stopped.
  Future<T?> _unlessStopped<T>(Future<T> work) => Future.any<T?>([work, _halt.future.then((_) => null)]);

  void stop([String why = 'stopped']) {
    _why ??= why;
    if (!_halt.isCompleted) _halt.complete();
    SpeedTestRun.stop();
  }

  /// The whole check. [navigator] goes to the camera screen for the swipe
  /// and the corkboard; then [showStatus] (a window over it) and the rest.
  Future<String> run(NavigatorState navigator, {required void Function() showStatus}) async {
    final clock = Stopwatch()..start();
    final life = AppLifecycleListener(onHide: () => stop('the app was left'));
    var smooth = '';
    try {
      await SpeedTestRun.run(navigator, plan: SpeedPlan.phoneCheck, keep: false, done: (r) => smooth = r);
      if (smooth.contains('(stopped early)')) stop();
      var rest = '';
      if (!stopped) {
        await SpeedTestRun.keepAwake(true);
        showStatus();
        rest = await bench();
      }
      final text = [
        'DARKROOM PHONE CHECK${stopped ? ' (stopped early: $_why)' : ''}, ${clock.elapsed.inSeconds}s',
        '',
        if (rest.isNotEmpty) ...[rest, ''],
        SpeedTestRun.brief(smooth),
      ].join('\n');
      await SpeedTestHistory.add(text);
      return text;
    } finally {
      life.dispose();
      await SpeedTestRun.keepAwake(false);
    }
  }

  /// The parts without a screen: the Decode Test and the sample photos.
  Future<String> bench() async {
    status.value = ('Decode Test...', 0);
    final t = Stopwatch()..start();
    String decode;
    try {
      decode = await _unlessStopped(_decodeTest().timeout(const Duration(seconds: 60))) ?? 'not finished';
    } catch (e) {
      decode = 'failed ($e)';
    }
    final decodeTook = t.elapsed.inSeconds;
    var develop = '';
    try {
      if (!stopped) develop = await _develop();
    } catch (e) {
      // (whatever happens, the check ends with a report: in 2.6.12 it didn't)
      develop = 'DEVELOPING failed ($e)';
    }
    return ['DECODE TEST ($decodeTook s)', decode, '', develop].join('\n').trimRight();
  }

  Future<String> _develop() async {
    final temp = Directory.systemTemp;
    // (left by a check the app was closed in)
    await for (final d in temp.list().handleError((Object _) {})) {
      if (d is Directory && d.path.split('/').last.startsWith(_folder)) {
        await d.delete(recursive: true).then<void>((_) {}, onError: (Object _) {});
      }
    }
    final dir = await temp.createTemp(_folder);
    // (what's still being worked on in there: its files go after it)
    var busy = <Future<void>>[];
    try {
      status.value = ('Making the sample photos...', 0);
      final (day, night) = ('${dir.path}/day.jpg', '${dir.path}/night.jpg');
      final (w, h) = (width, height);
      final making = Stopwatch()..start();
      busy = [_make(day, w, h, night: false), _make(night, w, h, night: true)];
      await _unlessStopped(Future.wait(busy));
      if (stopped) return 'DEVELOPING: not reached';
      making.stop();

      // every stock of the engine in turn
      final cameras = [
        for (final stock in Fe2App.stocks.keys)
          for (final c in CameraCatalog.film)
            if (c.film?.id == stock) c.id,
      ];
      final rows = List<String?>.filled(photos, null);
      final secs = <double>[];
      final real = Fe2Engine.running + Fe2Engine.waiting;
      var next = 0, out = 0, failed = 0;
      final all = Stopwatch()..start();
      void tell() {
        if (stopped) return;
        final left = (developFor - all.elapsed).inSeconds;
        status.value = (
          'Developing sample photos: $out done, ${left > 0 ? '$left s left' : 'finishing the last ones'}...',
          math.min(1, math.max(all.elapsedMilliseconds / developFor.inMilliseconds, out / photos)),
        );
      }

      tell();
      final tick = Timer.periodic(const Duration(seconds: 1), (_) => tell());
      final memBefore = ProcessInfo.currentRss;
      final atOnce = Fe2Engine.atOnce;
      Future<void> worker() async {
        while (!stopped && next < photos && all.elapsed < developFor) {
          final k = next++;
          final camera = cameras[k % cameras.length];
          final dark = k.isOdd;
          final out0 = '${dir.path}/$k-out.jpg', thumb = '${dir.path}/$k-thumb.jpg';
          final t = Stopwatch();
          String line;
          final heat = await Heat.read();
          try {
            final r = await Fe2Engine.develop(
              PhotoJob(
                id: 'phonecheck$k',
                cameraId: camera,
                rawPath: dark ? night : day,
                outputPath: out0,
                thumbPath: thumb,
                aspect: AspectRatioOption.r4x3,
                previewAspect: 4 / 3,
                flash: FlashSetting.off,
                timestamp: false,
                capturedAtMs: DateTime.now().millisecondsSinceEpoch,
                grain: GrainStrength.normal,
                fe2: true,
                light: dark ? 'tungsten' : 'day',
              ),
              onStart: t.start,
              keep: false,
            );
            t.stop();
            final wrong = (r.engine ?? '').contains(Fe2Engines.old) ? 'FELL BACK' : await _look(thumb);
            if (wrong != null) failed++;
            secs.add(t.elapsedMilliseconds / 1000);
            line =
                '${wrong == null ? 'ok' : 'FAILED ($wrong)'}, ${r.width}x${r.height}, ${heat.label}: ${r.engine ?? '-'}';
          } catch (e) {
            t.stop();
            failed++;
            line = 'FAILED ($e)';
          }
          rows[k] =
              '${'${k + 1}'.padLeft(2)} ${camera.padRight(13)}'
              '${(t.elapsedMilliseconds / 1000).toStringAsFixed(1).padLeft(5)} s  $line';
          out++;
          tell();
          for (final f in [out0, thumb]) {
            await File(f).delete().then<void>((_) {}, onError: (Object _) {});
          }
        }
      }

      busy = [for (var i = 0; i < atOnce; i++) worker()];
      await _unlessStopped(Future.wait(busy));
      tick.cancel();
      all.stop();
      final heat = await Heat.read();
      String mb(int b) => '${b >> 20} MB';
      final sorted = [...secs]..sort();
      return [
        'DEVELOPING (made-up photos, ${width}x$height, for ${developFor.inSeconds} s; made in ${making.elapsed.inSeconds} s)',
        '$out done, $failed failed, ${(all.elapsedMilliseconds / 1000).toStringAsFixed(1)} s in all, '
            'up to $atOnce at once'
            '${sorted.isEmpty ? '' : '; each: middle ${sorted[sorted.length ~/ 2].toStringAsFixed(1)} s, slowest ${sorted.last.toStringAsFixed(1)} s'}',
        'heat at the end: ${heat.label}; app memory: ${mb(memBefore)} before, '
            '${mb(ProcessInfo.currentRss)} after, ${mb(ProcessInfo.maxRss)} at most since launch',
        if (real > 0) 'NOTE: $real real photos were developing too, so this ran slower',
        ...rows.nonNulls,
      ].join('\n');
    } finally {
      final gone = Future.wait(busy)
          .then<void>((_) {}, onError: (Object _) {})
          .then((_) => dir.delete(recursive: true))
          .then<void>((_) {}, onError: (Object _) {});
      if (!stopped) await gone;
    }
  }

  // (static: a closure made in the check itself takes the check along, its
  // [status] and so the open window, which can't be sent to an isolate)
  static Future<String?> _look(String thumb) =>
      Isolate.run(() => faulty(thumb), debugName: 'phone-check-look');

  static Future<void> _make(String path, int w, int h, {required bool night}) => Isolate.run(
    () => File(path).writeAsBytesSync(sample(w, h, night: night)),
    debugName: 'phone-check-sample',
  );

  /// A made-up photo as a JPEG: sky, ground, a wall of bricks and a little
  /// noise; at [night] dark, with bright lamps (the glow has work to do).
  @visibleForTesting
  static Uint8List sample(int w, int h, {required bool night}) {
    final rnd = math.Random(night ? 2 : 1);
    final picture = img.Image(width: w, height: h);
    final px = picture.toUint8List();
    final lamps = [
      for (var i = 0; i < 6; i++) (x: rnd.nextDouble() * w, y: rnd.nextDouble() * h * 0.5, r: h * 0.02),
    ];
    var i = 0;
    for (var y = 0; y < h; y++) {
      final v = y / h;
      for (var x = 0; x < w; x++) {
        final brick = v > 0.55 && ((x * 24 ~/ w) + (y * 32 ~/ h)).isEven;
        var r = v < 0.55 ? 110 + 90 * v : (brick ? 150.0 : 96.0);
        var g = v < 0.55 ? 150 + 60 * v : (brick ? 92.0 : 112.0);
        var b = v < 0.55 ? 215 - 30 * v : (brick ? 70.0 : 66.0);
        if (night) {
          r *= 0.16;
          g *= 0.13;
          b *= 0.12;
          for (final l in lamps) {
            final dx = x - l.x, dy = y - l.y;
            if (dx * dx + dy * dy < l.r * l.r) (r, g, b) = (255, 240, 205);
          }
        }
        final n = rnd.nextInt(9) - 4;
        px[i++] = (r + n).round().clamp(0, 255);
        px[i++] = (g + n).round().clamp(0, 255);
        px[i++] = (b + n).round().clamp(0, 255);
      }
    }
    return img.encodeJpg(picture, quality: 92);
  }

  /// What's wrong with a finished print, by its small copy: missing, or one
  /// flat tone (black, white, grey). Null if it's a picture.
  @visibleForTesting
  static String? faulty(String thumb) {
    final f = File(thumb);
    final i = f.existsSync() ? img.decodeJpg(f.readAsBytesSync()) : null;
    if (i == null) return 'no picture';
    var lo = 255.0, hi = 0.0;
    for (final p in i) {
      final l = (p.r + p.g + p.b) / 3;
      lo = math.min(lo, l);
      hi = math.max(hi, l);
    }
    return hi - lo < 40 ? 'one flat tone, ${lo.round()}-${hi.round()}' : null;
  }
}
