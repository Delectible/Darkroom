import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A capture's pixels, decoded ahead of the (synchronous) photo pipeline.
class CaptureDecoded {
  CaptureDecoded(
    this.rgba,
    this.width,
    this.height, {
    required this.fullWidth,
    required this.fullHeight,
    required this.exif,
    required this.note,
  });

  /// RGBA, [width] x [height]: the capture, or a half, quarter or eighth
  /// of it each way, as stored (EXIF's orientation still to apply).
  final Uint8List rgba;
  final int width, height;

  /// The capture's own size, as stored.
  final int fullWidth, fullHeight;
  final img.ExifData exif;
  final String note;
}

/// Captures decoded ahead in this isolate, for the pipeline to pick up
/// (plain Dart: the pipeline also runs on the VM, tool/pipeline_smoke.dart).
class CapturePre {
  const CapturePre._();

  /// How the last capture in this isolate was decoded (for the shot's note).
  static String? lastNote;

  static final _ready = <String, CaptureDecoded>{};

  static void keep(String path, CaptureDecoded d) => _ready[path] = d;

  /// The pixels decoded ahead for [path], if any (once).
  static CaptureDecoded? take(String path) => _ready.remove(path);
}
