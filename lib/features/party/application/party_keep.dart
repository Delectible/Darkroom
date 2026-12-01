import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/providers.dart';
import '../domain/party_event.dart';

/// "Save to my Corkboard": Party Roll photos pinned to the person's own
/// board, as prints of their own (they remember the event: "Taken by").
abstract final class PartyKeep {
  static String idOf(PartyPhoto photo) => 'party-${photo.id}';

  /// Whether [photo] is on the board already.
  static Future<bool> has(WidgetRef ref, PartyPhoto photo) async =>
      await ref.read(filmRepositoryProvider).byId(idOf(photo)) != null;

  /// Pins [photos] from [event]; how many were added (ones already there
  /// are skipped).
  static Future<int> save(WidgetRef ref, PartyEvent event, List<PartyPhoto> photos) async {
    final repo = ref.read(filmRepositoryProvider);
    final paths = ref.read(appPathsProvider);
    var added = 0;
    for (final photo in photos) {
      final id = idOf(photo);
      if (await repo.byId(id) != null) continue;
      final bytes = await _bytes(photo);
      if (bytes == null) continue;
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
        fileName: 'PARTY_${photo.id.toUpperCase()}.JPG',
        outputPath: out.path,
        thumbPath: thumb.path,
        width: w,
        height: h,
        capturedAt: photo.takenAt,
        origin: event.name,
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
    if (photo.url != null) {
      final client = HttpClient();
      try {
        final req = await client.getUrl(Uri.parse(photo.url!));
        photo.headers?.forEach(req.headers.set);
        final res = await req.close();
        final b = BytesBuilder();
        await for (final chunk in res) {
          b.add(chunk);
        }
        return b.takeBytes();
      } finally {
        client.close();
      }
    }
    return null;
  }
}
