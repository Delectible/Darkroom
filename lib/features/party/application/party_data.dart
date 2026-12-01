import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/media_repository.dart';
import '../../../core/providers.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../domain/party_event.dart';
import 'party_api.dart';
import 'party_state.dart';

/// The board's photos for an event (what its reveal lets this phone see),
/// fetched again every 15 s while something shows them.
final partyPhotosProvider = FutureProvider.autoDispose.family<List<PartyPhoto>, String>((ref, eventId) async {
  final t = Timer(const Duration(seconds: 15), ref.invalidateSelf);
  ref.onDispose(t.cancel);
  final e = ref.watch(partyProvider.select((s) => s.events.where((x) => x.id == eventId).firstOrNull));
  if (e == null) return const [];
  return ref.read(partyApiProvider).photos(e);
});

/// This phone's shots for an instant-reveal event that are still developing
/// on the event's clock (each stock's develop time), shown as the darkroom
/// shows its own: developing, with the time they come out.
final partyDevelopingProvider = StreamProvider.autoDispose.family<List<MediaItem>, String>((
  ref,
  eventId,
) async* {
  final shots = ref.watch(partyShotsProvider);
  Future<List<MediaItem>> read() async {
    final now = DateTime.now();
    return [
      for (final m in await shots.shotsFor(eventId))
        if (m.capturedAt.add(CameraCatalog.byId(m.cameraId).developTime).isAfter(now))
          m.withDevelop(
            readyAt: m.capturedAt.add(CameraCatalog.byId(m.cameraId).developTime),
            status: MediaStatus.ready,
          ),
    ]..sort((a, b) => a.readyAt.compareTo(b.readyAt));
  }

  final tick = StreamController<void>();
  final timer = Timer.periodic(const Duration(seconds: 5), (_) => tick.add(null));
  final sub = shots.changes.listen((_) => tick.add(null));
  ref.onDispose(() {
    timer.cancel();
    unawaited(sub.cancel());
    unawaited(tick.close());
  });
  yield await read();
  await for (final _ in tick.stream) {
    yield await read();
  }
});
