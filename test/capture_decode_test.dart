import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:darkroom/core/processing/capture_decode.dart';
import 'package:darkroom/core/processing/crop_math.dart';
import 'package:darkroom/core/processing/film/film_profile.dart';
import 'package:darkroom/core/processing/isolate_jobs.dart';
import 'package:darkroom/core/processing/photo_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A capture decoded by the phone's or Flutter's decoder (Debug) gives the
/// picture Dart's decode gives, and anything wrong with it falls back to
/// Dart's.
void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('decode'));
  tearDown(() {
    CaptureDecode.phoneForTest = null;
    dir.deleteSync(recursive: true);
  });

  /// A capture stored on its side (EXIF 6: a phone held upright), nothing
  /// in it symmetric.
  PhotoJob job(String id, {int orientation = 6}) {
    const w = 1600, h = 1200;
    final src = img.Image(width: w, height: h);
    for (final p in src) {
      p
        ..r = p.x * 255 ~/ w
        ..g = p.y * 255 ~/ h
        ..b = (128 + 100 * math.sin(p.x / 60) * math.cos(p.y / 45)).round();
    }
    // (the same picture without the EXIF: what the phone's decoder reads,
    // as stored; Dart's turns a picture upright as it decodes)
    File('${dir.path}/$id.jpg.stored').writeAsBytesSync(img.encodeJpg(src, quality: 95));
    src.exif.imageIfd.orientation = orientation;
    final raw = File('${dir.path}/$id.jpg')..writeAsBytesSync(img.encodeJpg(src, quality: 95));
    return PhotoJob(
      id: id,
      cameraId: 'portra400',
      rawPath: raw.path,
      outputPath: '${dir.path}/$id-out.jpg',
      thumbPath: '${dir.path}/$id-thumb.jpg',
      aspect: AspectRatioOption.r4x3,
      previewAspect: 4 / 3,
      flash: FlashSetting.off,
      timestamp: false,
      capturedAtMs: 0,
      grain: GrainStrength.normal,
    );
  }

  /// What the phone's side answers: the stored picture (not turned), a
  /// [sample]th each way, behind its 12-byte header.
  ByteData phone(ByteData message, {int grow = 0, bool turn = false}) {
    final sample = message.getInt32(0, Endian.little);
    final path = utf8.decode(message.buffer.asUint8List(4));
    final stored = File('$path.stored');
    final bytes = (turn || !stored.existsSync() ? File(path) : stored).readAsBytesSync();
    var i = img.decodeJpg(bytes)!;
    // (no stored copy, the Decode Test's: turn Dart's upright one back)
    if (!turn && img.decodeJpgExif(bytes)?.imageIfd.orientation == 6) i = img.copyRotate(i, angle: 270);
    final w = (i.width / sample).ceil() + grow, h = (i.height / sample).ceil();
    final small = img.copyResize(i, width: w, height: h, interpolation: img.Interpolation.average);
    final rgba = small.convert(numChannels: 4).toUint8List();
    final out = ByteData(12 + rgba.length)
      ..setInt32(0, w, Endian.little)
      ..setInt32(4, h, Endian.little);
    out.buffer.asUint8List().setAll(12, rgba);
    return out;
  }

  double apart(Uint8List a, Uint8List b) {
    expect(a.length, b.length);
    var sum = 0;
    for (var i = 0; i < a.length; i++) {
      sum += (a[i] - b[i]).abs();
    }
    return sum / a.length;
  }

  const viaPhone = DecodeAsk(DecodeWay.phone, null);

  for (final o in [1, 3, 6, 8]) {
    test('the phone\'s picture matches Dart\'s (EXIF $o)', () async {
      final j = job('a$o', orientation: o);
      for (final short in [null, 500, 200]) {
        final want = PhotoPipeline.front(j, short: short);
        expect(want.decode, isNull);
        expect(want.width < want.height, o >= 5, reason: 'upright');

        CaptureDecode.phoneForTest = (m) async => phone(m);
        await CaptureDecode.warm(j, viaPhone, short: short);
        final a = PhotoPipeline.front(j, short: short);
        expect(a.decode, contains('phone 1/${short == null ? 1 : (short == 500 ? 2 : 4)} '));
        expect((a.width, a.height), (want.width, want.height));
        expect(apart(a.data, want.data), lessThan(1.5), reason: 'phone, short $short');
      }
    });
  }

  test('a wrong answer, or none, is Dart\'s picture', () async {
    final j = job('bad');
    final want = PhotoPipeline.front(j, short: 500);
    final answers = <String, Future<ByteData?> Function(ByteData)>{
      'no answer': (m) async => null,
      'a wrong size': (m) async => phone(m, grow: 40),
      'turned upright': (m) async => phone(m, turn: true),
      'cut short': (m) async => ByteData.sublistView(phone(m), 0, 5000),
      'a failure': (m) async {
        final why = utf8.encode('out of memory');
        final out = ByteData(12 + why.length)..setInt32(8, why.length, Endian.little);
        out.buffer.asUint8List().setAll(12, why);
        return out;
      },
      'an error': (m) async => throw StateError('gone'),
    };
    for (final e in answers.entries) {
      CaptureDecode.phoneForTest = e.value;
      await CaptureDecode.warm(j, viaPhone, short: 500);
      final got = PhotoPipeline.front(j, short: 500);
      expect(got.decode, contains('phone failed'), reason: e.key);
      expect(got.data, want.data, reason: e.key);
    }
    CaptureDecode.phoneForTest = (m) async => throw StateError('gone');
    await CaptureDecode.warm(j, viaPhone, short: 500);
    expect(PhotoPipeline.front(j, short: 500).decode, contains('gone'));
    // (no way to the phone from a test: Dart)
    CaptureDecode.phoneForTest = null;
    await CaptureDecode.warm(j, viaPhone);
    expect(PhotoPipeline.front(j).decode, contains('phone failed'));
  });

  test('decoded ahead too small for what is asked next: Dart\'s, whole', () async {
    final j = job('small');
    final want = PhotoPipeline.front(j);
    CaptureDecode.phoneForTest = (m) async => phone(m);
    await CaptureDecode.warm(j, viaPhone, short: 200);
    final got = PhotoPipeline.front(j);
    expect(got.decode, contains('too small'));
    expect(got.data, want.data);
    // and nothing is left over for the next shot
    expect(PhotoPipeline.front(j).decode, isNull);
    await CaptureDecode.warm(j, null);
    expect(PhotoPipeline.front(j).decode, isNull);
  });

  test('through the isolates (no way to the phone from a test: Dart\'s, noted)', () async {
    final j = job('iso');
    await renderPhotoInIsolate(j);
    final first = File(j.outputPath).readAsBytesSync();
    await renderPhotoInIsolate(j, decode: viaPhone);
    expect(File(j.outputPath).readAsBytesSync(), first);
    await previewInIsolate(j, decode: viaPhone);
    final p = img.decodeJpg(File(PhotoJob.previewPathOf(j.rawPath)).readAsBytesSync())!;
    expect(p.height, PhotoPipeline.previewLong);
  });

  test('the Decode Test reports each way', () async {
    CaptureDecode.phoneForTest = (m) async => phone(m);
    final report = await CaptureDecode.selfTest(null);
    // ignore: avoid_print
    print(report);
    expect(RegExp('-> OK').allMatches(report).length, 4, reason: report);
    expect(Directory.systemTemp.listSync().where((f) => f.path.contains('decode_test_')), isEmpty);
  });
}
