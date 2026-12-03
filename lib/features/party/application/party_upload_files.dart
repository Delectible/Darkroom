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

  /// The viewer's copy: what a phone shows full screen (sharp on any phone
  /// screen), a fraction of the 4K photo's bytes. Every guest views every
  /// photo, but only saves a few: the 4K one is fetched for saving alone.
  static const viewSide = 1440;
  static const viewQuality = 82;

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
  ///
  /// [upscale]: the camera saves its picture blown up with fat pixels (a
  /// toy camera's 160 px, six times): the true-size picture goes instead
  /// (up to 36 times fewer pixels), and the app and the web gallery draw it
  /// back up crisp. Small enough to be its own board copy: no other is sent.
  static Future<(String, String?)> prepare(
    String id,
    String path,
    String? thumbPath, {
    int upscale = 1,
  }) async {
    final dir = await _folder();
    final full = File('${dir.path}/$id.jpg');
    final small = File('${dir.path}/$id.thumb.jpg');
    var out = path;
    if (full.existsSync()) {
      out = full.path;
    } else {
      final src = File(path);
      final jpeg = path.toLowerCase().endsWith('.jpg') || path.toLowerCase().endsWith('.jpeg');
      if (upscale > 1) {
        try {
          final bytes = await Isolate.run(() => unscale(File(path).readAsBytesSync(), upscale));
          if (bytes != null) {
            final tmp = File('${full.path}.part');
            await tmp.writeAsBytes(bytes, flush: true);
            await tmp.rename(full.path);
            out = full.path;
            return (out, null);
          }
        } catch (_) {}
      }
      if (!(jpeg && src.lengthSync() <= _smallEnough)) {
        final made = await _shrink(path, full.path, maxSide, quality);
        if (made) out = full.path;
      }
    }
    String? thumb;
    if (upscale > 1 && out == full.path) {
      thumb = null; // (the picture is its own board copy)
    } else if (small.existsSync()) {
      thumb = small.path;
    } else if (thumbPath != null && File(thumbPath).existsSync()) {
      thumb = await _shrink(thumbPath, small.path, thumbSide, thumbQuality) ? small.path : thumbPath;
    }
    return (out, thumb);
  }

  /// The viewer's copy of shot [id], made from [full] (the picture being
  /// sent); null when the picture is already about that small.
  static Future<String?> view(String id, String full) async {
    final dir = await _folder();
    final out = File('${dir.path}/$id.view.jpg');
    if (out.existsSync()) return out.path;
    try {
      final bytes = await Isolate.run(() {
        final src = File(full).readAsBytesSync();
        final decoded = img.decodeImage(src);
        if (decoded == null) return null;
        if (math.max(decoded.width, decoded.height) <= viewSide * 1.25) return null;
        return shrink(src, viewSide, viewQuality);
      });
      if (bytes == null) return null;
      final tmp = File('${out.path}.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(out.path);
      return out.path;
    } catch (_) {
      return null;
    }
  }

  /// Sent: its files go.
  static Future<void> done(String id) async {
    final dir = await _folder();
    for (final f in [
      File('${dir.path}/$id.jpg'),
      File('${dir.path}/$id.thumb.jpg'),
      File('${dir.path}/$id.view.jpg'),
    ]) {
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

  /// A fat-pixel picture ([factor] times blown up) back at its true size:
  /// one pixel from the middle of each block, so nothing is lost; a high
  /// quality JPEG (its own blocky artefacts are already in the pixels).
  @visibleForTesting
  static Uint8List? unscale(Uint8List bytes, int factor) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final image = img.bakeOrientation(decoded);
    final w = image.width ~/ factor, h = image.height ~/ factor;
    if (w < 8 || h < 8) return null;
    final out = img.Image(width: w, height: h);
    final half = factor ~/ 2;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        out.setPixel(x, y, image.getPixel(x * factor + half, y * factor + half));
      }
    }
    return img.encodeJpg(out, quality: 95);
  }

  /// [bytes] blown up [factor] times with fat pixels (a true-size party
  /// photo saved to the Corkboard, to match the camera's own files).
  static Uint8List? blowUp(Uint8List bytes, int factor) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final big = img.copyResize(
      decoded,
      width: decoded.width * factor,
      height: decoded.height * factor,
      interpolation: img.Interpolation.nearest,
    );
    return img.encodeJpg(big, quality: 92);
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
