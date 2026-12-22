import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../../features/cameras/domain/camera_catalog.dart';
import 'capture_decoded.dart';
import 'photo_pipeline.dart';

/// Who turns a capture's JPEG into pixels (Debug > Film Engine 2).
enum DecodeWay {
  /// The image package, in Dart: 1.2-2.7 s for a 12 MP capture on the
  /// phones (2.6.8).
  dart('Decode: Dart'),

  /// The phone's own decoder, on its CPU (Android BitmapFactory, iOS
  /// ImageIO; `darkroom/decode`).
  phone('Decode: Phone');

  const DecodeWay(this.label);
  final String label;
}

/// What an isolate needs to decode another way than Dart's: made on the
/// main isolate (CaptureDecode.ask), sent along with the job.
class DecodeAsk {
  const DecodeAsk(this.way, this.token);

  final DecodeWay way;

  /// For the phone's decoder: lets an isolate talk to the app's native side.
  final RootIsolateToken? token;
}

/// Decodes a capture by the phone's own decoder. (Flutter's decoder was
/// tried too: from an isolate it brought the test engine down, and its
/// picture passes through the GPU, so it is not offered.) Anything going
/// wrong (no answer, a wrong size, ten seconds gone) throws: the caller
/// then decodes in Dart as before, so a shot never depends on this.
class CaptureDecode {
  const CaptureDecode._();

  static const timeout = Duration(seconds: 10);

  /// Before PhotoPipeline's front, run or preview (they can't wait): the capture's
  /// pixels by the phone's decoder ([ask]; none: Dart decodes
  /// in the pipeline as ever), at the smallest of whole, half, quarter or
  /// eighth size that still covers what the camera keeps. Never throws: a
  /// failure is noted and Dart decodes.
  static Future<void> warm(PhotoJob job, DecodeAsk? ask, {int? short, bool preview = false}) async {
    CapturePre.lastNote = null;
    if (ask == null || ask.way == DecodeWay.dart) return;
    try {
      final raw = File(job.rawPath).readAsBytesSync();
      final info = img.JpegDecoder().startDecode(raw);
      if (info == null || info.width <= 0 || info.height <= 0) throw const FormatException('not a JPEG');
      final exif = img.decodeJpgExif(raw) ?? img.ExifData();
      final orientation = exif.imageIfd.orientation ?? 1;
      final profile = CameraCatalog.byId(job.cameraId).output;
      final (crop, tw, th) = PhotoPipeline.frame(
        job,
        info.width,
        info.height,
        orientation,
        preview ? PhotoPipeline.previewLong : profile.lowResLongEdge ?? profile.maxLongEdge,
        short,
      );
      var sample = 1;
      while (sample < 8 && crop.width ~/ (sample * 2) >= tw && crop.height ~/ (sample * 2) >= th) {
        sample *= 2;
      }
      final d = await decode(
        ask,
        job.rawPath,
        raw,
        sample: sample,
        fullWidth: info.width,
        fullHeight: info.height,
        exif: exif,
      );
      CapturePre.keep(job.rawPath, d);
    } catch (e) {
      CapturePre.lastNote = '${ask.way.name} failed ($e), Dart';
    }
  }

  /// The phone's decoder, replaced in tests.
  static Future<ByteData?> Function(ByteData message)? phoneForTest;

  static const _channel = BasicMessageChannel<ByteData?>('darkroom/decode', BinaryCodec());

  /// [bytes] (the JPEG at [path], [fullWidth] x [fullHeight] as stored, EXIF
  /// [orientation]) at 1/[sample] of its size each way (1, 2, 4 or 8).
  static Future<CaptureDecoded> decode(
    DecodeAsk ask,
    String path,
    Uint8List bytes, {
    required int sample,
    required int fullWidth,
    required int fullHeight,
    required img.ExifData exif,
  }) async {
    final t = Stopwatch()..start();
    if (ask.way != DecodeWay.phone) throw StateError('Dart decodes in the pipeline');
    final (rgba, w, h) = await _phone(ask, path, sample).timeout(timeout);
    // the size asked for, give or take the decoder's rounding (and as
    // stored: one turned upright would come back the other way round)
    final ew = fullWidth / sample, eh = fullHeight / sample;
    if ((w - ew).abs() > 2 || (h - eh).abs() > 2) {
      throw FormatException('${w}x$h for ${ew.round()}x${eh.round()}');
    }
    return CaptureDecoded(
      rgba,
      w,
      h,
      fullWidth: fullWidth,
      fullHeight: fullHeight,
      exif: exif,
      note: '${ask.way.name} 1/$sample ${t.elapsedMilliseconds} ms',
    );
  }

  /// The request: the sample (4 bytes, little-endian), then the path
  /// (UTF-8). The answer: width, height and a third number (4 bytes each,
  /// little-endian), then the pixels (RGBA, as stored: not turned by EXIF);
  /// a failure is width 0 and the third number the length of the reason
  /// that follows.
  static Future<(Uint8List, int, int)> _phone(DecodeAsk ask, String path, int sample) async {
    final name = utf8.encode(path);
    final message = ByteData(4 + name.length)..setInt32(0, sample, Endian.little);
    message.buffer.asUint8List().setAll(4, name);
    final ByteData? r;
    final fake = phoneForTest;
    if (fake != null) {
      r = await fake(message);
    } else {
      final token = ask.token;
      if (token == null) throw StateError('no way to the phone from here');
      BackgroundIsolateBinaryMessenger.ensureInitialized(token);
      r = await _channel.send(message);
    }
    if (r == null || r.lengthInBytes < 12) throw StateError('no answer from the phone');
    final w = r.getInt32(0, Endian.little), h = r.getInt32(4, Endian.little);
    if (w <= 0 || h <= 0) {
      final n = r.getInt32(8, Endian.little).clamp(0, r.lengthInBytes - 12);
      throw StateError(utf8.decode(r.buffer.asUint8List(r.offsetInBytes + 12, n), allowMalformed: true));
    }
    if (r.lengthInBytes != 12 + w * h * 4) throw FormatException('${r.lengthInBytes} bytes for ${w}x$h');
    return (r.buffer.asUint8List(r.offsetInBytes + 12, w * h * 4), w, h);
  }

  /// Debug > Film Engine 2 > Decode Test: a 12 MP picture decoded by Dart
  /// and by the phone, whole, at half and at quarter size: the time, and
  /// how far the phone's is from Dart's. Then one stored on its side (as a
  /// phone held upright stores it): it must come back as stored.
  static Future<String> selfTest(RootIsolateToken? token) async {
    const w = 4032, h = 3024;
    final lines = <String>[];
    final file = File(
      '${Directory.systemTemp.path}/decode_test_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    try {
      final src = img.Image(width: w, height: h);
      final px = src.toUint8List();
      for (var y = 0, i = 0; y < h; y++) {
        for (var x = 0; x < w; x++, i += 3) {
          px[i] = x * 255 ~/ w;
          px[i + 1] = y * 255 ~/ h;
          px[i + 2] = ((x >> 5) + (y >> 5)).isEven ? 60 : 190;
        }
      }
      var t = Stopwatch()..start();
      final bytes = img.encodeJpg(src, quality: 92);
      file.writeAsBytesSync(bytes, flush: true);
      lines.add('Test picture ${w}x$h, ${bytes.length >> 10} KB (made in ${t.elapsedMilliseconds} ms)');
      t = Stopwatch()..start();
      final ref = img.decodeJpg(bytes)!;
      lines.add('Dart: ${t.elapsedMilliseconds} ms');
      final exif = img.decodeJpgExif(bytes) ?? img.ExifData();
      final want = ref.convert(numChannels: 3).toUint8List();
      {
        for (final sample in [1, 2, 4]) {
          final label = 'Phone 1/$sample';
          try {
            final d = await decode(
              DecodeAsk(DecodeWay.phone, token),
              file.path,
              bytes,
              sample: sample,
              fullWidth: w,
              fullHeight: h,
              exif: exif,
            );
            // against Dart's, each pixel (at half size: the mean of its four)
            const ww = w, wh = h;
            var sum = 0, worst = 0, n = 0;
            for (var y = 0; y < d.height && (y + 1) * sample <= wh; y += 7) {
              for (var x = 0; x < d.width && (x + 1) * sample <= ww; x += 7) {
                for (var c = 0; c < 3; c++) {
                  var v = 0;
                  for (var j = 0; j < sample; j++) {
                    for (var i = 0; i < sample; i++) {
                      v += want[((y * sample + j) * ww + x * sample + i) * 3 + c];
                    }
                  }
                  final diff = (d.rgba[(y * d.width + x) * 4 + c] - v / (sample * sample)).abs().round();
                  sum += diff;
                  if (diff > worst) worst = diff;
                  n++;
                }
              }
            }
            final mean = sum / n;
            lines.add(
              '$label: ${d.note.split(' ').skip(2).join(' ')}, ${d.width}x${d.height}'
              '; from Dart: mean ${mean.toStringAsFixed(2)}, worst $worst'
              ' -> ${mean < 2 ? 'OK' : 'DIFFERENT'}',
            );
          } catch (e) {
            lines.add('$label: failed ($e)');
          }
        }
      }
      // stored on its side
      const sw = 640, sh = 480;
      final side = img.Image(width: sw, height: sh)..exif.imageIfd.orientation = 6;
      final sideBytes = img.encodeJpg(side);
      file.writeAsBytesSync(sideBytes, flush: true);
      try {
        final d = await decode(
          DecodeAsk(DecodeWay.phone, token),
          file.path,
          sideBytes,
          sample: 1,
          fullWidth: sw,
          fullHeight: sh,
          exif: img.decodeJpgExif(sideBytes) ?? img.ExifData(),
        );
        lines.add('Phone, stored on its side: ${d.width}x${d.height}, as stored -> OK');
      } catch (e) {
        lines.add('Phone, stored on its side: failed ($e)');
      }
    } catch (e) {
      lines.add('Decode Test failed: $e');
    } finally {
      try {
        file.deleteSync();
      } on FileSystemException {
        // never written
      }
    }
    return lines.join('\n');
  }
}
