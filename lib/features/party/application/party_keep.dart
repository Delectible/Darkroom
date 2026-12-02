import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../../../core/providers.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../domain/party_event.dart';
import 'party_http.dart';
import 'party_upload_files.dart';

/// "Save to Corkboard": Party Roll photos pinned to the person's own
/// board, as prints of their own (they remember the event and who took
/// them).
abstract final class PartyKeep {
  static String idOf(PartyPhoto photo) => 'party-${photo.id}';

  /// The event's name as a file name: letters and digits, upper case, at
  /// most 12 ("Jess's 21st!" → JESSS21ST).
  static String stemOf(PartyEvent e) {
    final s = e.name.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    return s.isEmpty ? 'PARTY' : (s.length > 12 ? s.substring(0, 12) : s);
  }

  /// A photo's file name: the event's, then its number on the roll (in
  /// the order they were taken; [all] is the roll, when it's known), e.g.
  /// JESSS21ST_014.JPG.
  static String fileNameOf(PartyEvent e, PartyPhoto photo, {List<PartyPhoto>? all}) {
    final roll = [...?all]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    final i = roll.indexWhere((x) => x.id == photo.id);
    final n = i >= 0
        ? i + 1
        // (not in the roll: the time it was taken, still in order)
        : photo.takenAt.hour * 100 + photo.takenAt.minute;
    return '${stemOf(e)}_${n.toString().padLeft(3, '0')}.JPG';
  }

  /// Whether [photo] is on the board already.
  static Future<bool> has(WidgetRef ref, PartyPhoto photo) async =>
      await ref.read(filmRepositoryProvider).byId(idOf(photo)) != null;

  /// Pins [photos] from [event]; how many were added (ones already there
  /// are skipped).
  static Future<int> save(
    WidgetRef ref,
    PartyEvent event,
    List<PartyPhoto> photos, {
    List<PartyPhoto>? all,
  }) async {
    final repo = ref.read(filmRepositoryProvider);
    final paths = ref.read(appPathsProvider);
    var added = 0;
    for (final photo in photos) {
      final id = idOf(photo);
      if (await repo.byId(id) != null) continue;
      var bytes = await _bytes(photo);
      if (bytes == null) continue;
      // (a fat-pixel camera's photo comes at its true size: blown back up, to
      // match the camera's own files; one sent blown up already stays as it is)
      final out0 = CameraCatalog.byId(photo.cameraId).output;
      if (out0.upscale > 1) {
        final b = bytes;
        final grown = await Isolate.run(() => _grown(b, out0.upscale, out0.maxLongEdge));
        if (grown != null) bytes = grown;
      }
      final out = File(p.join(paths.filmDir.path, '$id.jpg'));
      await out.writeAsBytes(bytes);
      // the size, and a small copy for the board
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      final w = desc.width, h = desc.height;
      final codec = await desc.instantiateCodec(
        targetWidth: w >= h ? 600 : null,
        targetHeight: h > w ? 600 : null,
      );
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      buffer.dispose();
      final thumb = File(p.join(paths.thumbsDir.path, '$id.png'));
      await thumb.writeAsBytes(png!.buffer.asUint8List());
      await repo.insertReady(
        id: id,
        cameraId: photo.cameraId,
        fileName: fileNameOf(event, photo, all: all ?? photos),
        outputPath: out.path,
        thumbPath: thumb.path,
        width: w,
        height: h,
        capturedAt: photo.takenAt,
        origin: event.name,
        takenBy: photo.mine ? null : photo.guestName,
        saved: false,
      );
      added++;
    }
    return added;
  }

  static Future<Uint8List?> _bytes(PartyPhoto photo) async {
    if (photo.path != null) {
      final f = File(photo.path!);
      return f.existsSync() ? f.readAsBytes() : null;
    }
    if (photo.asset != null) return (await rootBundle.load(photo.asset!)).buffer.asUint8List();
    if (photo.url != null) return PartyHttp.bytes(photo.url!, photo.sign);
    return null;
  }
}

/// A fat-pixel camera's true-size photo blown up [factor] times; null when
/// it's already full size (sent before photos went at their true size).
Uint8List? _grown(Uint8List bytes, int factor, int maxLongEdge) {
  final d = img.decodeImage(bytes);
  if (d == null) return null;
  if (math.max(d.width, d.height) * factor > maxLongEdge * 1.05) return null;
  return PartyUploadFiles.blowUp(bytes, factor);
}
