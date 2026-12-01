import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// What a Party Roll shot is sent as: a JPEG (every phone, browser and
/// photo library opens it, and the web gallery shows it as it is) at most
/// [maxSide] px on its long side at [quality]: a 4K print's worth, about a
/// third of a full-size photo. Its board copy: [thumbSide] px at
/// [thumbQuality]. Made once per shot (a background isolate), kept until
/// the server has it, so a retry sends the same bytes (same checksum).
abstract final class PartyUploadFiles {
  static const maxSide = 3840;
  static const quality = 85;
  static const thumbSide = 480;
  static const thumbQuality = 78;

  /// A photo already this small (and a JPEG) goes as it is.
  static const _smallEnough = 1800 * 1024;

  static Directory? _dir;

  static Future<Directory> _folder() async {
    if (_dir != null) return _dir!;
    Directory base;
    try {
      base = await getApplicationSupportDirectory();
    } catch (_) {
      base = Directory.systemTemp; // (tests)
    }
    return _dir = await Directory('${base.path}/party_upload').create(recursive: true);
  }

  /// The files to send for shot [id]: (picture, board copy or null). Falls
  /// back to the originals if they can't be made.
  static Future<(String, String?)> prepare(String id, String path, String? thumbPath) async {
    final dir = await _folder();
    final full = File('${dir.path}/$id.jpg');
    final small = File('${dir.path}/$id.thumb.jpg');
    var out = path;
    if (full.existsSync()) {
      out = full.path;
    } else {
      final src = File(path);
      final jpeg = path.toLowerCase().endsWith('.jpg') || path.toLowerCase().endsWith('.jpeg');
      if (!(jpeg && src.lengthSync() <= _smallEnough)) {
        final made = await _shrink(path, full.path, maxSide, quality);
        if (made) out = full.path;
      }
    }
    String? thumb;
    if (small.existsSync()) {
      thumb = small.path;
    } else if (thumbPath != null && File(thumbPath).existsSync()) {
      thumb = await _shrink(thumbPath, small.path, thumbSide, thumbQuality) ? small.path : thumbPath;
    }
    return (out, thumb);
  }

  /// Sent: its files go.
  static Future<void> done(String id) async {
    final dir = await _folder();
    for (final f in [File('${dir.path}/$id.jpg'), File('${dir.path}/$id.thumb.jpg')]) {
      try {
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  }

  static Future<bool> _shrink(String from, String to, int side, int q) async {
    try {
      final bytes = await Isolate.run(() => shrink(File(from).readAsBytesSync(), side, q));
      if (bytes == null) return false;
      final tmp = File('$to.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(to);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// [bytes] as a JPEG at most [side] px long at quality [q].
  @visibleForTesting
  static Uint8List? shrink(Uint8List bytes, int side, int q) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    var image = img.bakeOrientation(decoded);
    final long = math.max(image.width, image.height);
    if (long > side) {
      image = img.copyResize(
        image,
        width: image.width >= image.height ? side : null,
        height: image.height > image.width ? side : null,
        interpolation: img.Interpolation.average,
      );
    }
    return img.encodeJpg(image, quality: q);
  }
}
