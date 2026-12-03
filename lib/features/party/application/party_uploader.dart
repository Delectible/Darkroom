import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/party_shots.dart';
import '../../../core/providers.dart';
import '../../cameras/domain/camera_catalog.dart';
import 'party_api.dart';
import 'party_state.dart';
import 'party_data.dart' show partyAlone;
import 'party_upload_files.dart';

/// Sends Party Roll shots to the server, and keeps at it until each one is
/// confirmed. Nothing a guest shoots is lost:
///
///  * every shot is a row (PartyShots) before anything is sent, so the
///    queue survives the app closing, a restart or an update;
///  * shots go one at a time, oldest first, each with its own id (a retry
///    never makes a copy) and its checksum (the server keeps it only when
///    the bytes match);
///  * a failed try waits longer each time (5 s up to 15 min), and any new
///    shot, the app coming back, or a network that's back tries again at
///    once.
abstract final class PartyUploader {
  static ProviderContainer? _c;
  static bool _running = false;
  static bool _again = false;
  static Timer? _timer;

  /// Shots not yet confirmed, for the camera's "N waiting to send".
  static final unsent = ValueNotifier<int>(0);

  /// The same, per party (a new party joined with an old one's still going).
  static final unsentByParty = ValueNotifier<Map<String, int>>(const {});

  static void start(ProviderContainer c) {
    _c = c;
    WidgetsBinding.instance.addObserver(_Resume());
    c.read(partyShotsProvider).changes.listen((_) => unawaited(_count()));
    kick();
  }

  /// Try now (a new shot is ready, the app came back).
  static void kick() {
    if (_c == null) return;
    if (_running) {
      _again = true;
      return;
    }
    unawaited(_run());
  }

  /// Wait after [attempts] failed tries.
  @visibleForTesting
  static Duration backoff(int attempts) {
    const steps = [5, 15, 60, 300, 900];
    return Duration(seconds: steps[attempts.clamp(0, steps.length - 1)]);
  }

  static Future<void> _count() async {
    final c = _c;
    if (c == null) return;
    try {
      final by = await c.read(partyShotsProvider).unsentByParty();
      unsentByParty.value = by;
      unsent.value = by.values.fold(0, (a, b) => a + b);
    } catch (_) {
      // (closing)
    }
  }

  static DateTime? _heldUntil;

  static Future<void> _run() async {
    final c = _c!;
    _running = true;
    _heldUntil = null;
    _timer?.cancel();
    try {
      do {
        _again = false;
        final shots = c.read(partyShotsProvider);
        final events = {for (final e in c.read(partyProvider).events) e.id: e};
        for (final u in await shots.waiting(DateTime.now())) {
          // (alone at a party that's still on: nobody to send to yet; sent
          // once someone joins, or when it ends)
          final e = events[u.partyId];
          if (e != null && e.liveAt(DateTime.now()) && partyAlone(e)) {
            _heldUntil = DateTime.now().add(const Duration(minutes: 2));
            continue;
          }
          await _send(c.read(partyApiProvider), shots, u);
        }
      } while (_again);
    } catch (e) {
      debugPrint('PartyUploader: $e');
    } finally {
      _running = false;
      unawaited(_count());
      unawaited(_armNext());
    }
  }

  static Future<void> _send(PartyApi api, PartyShots shots, PartyUpload u) async {
    final path = u.item.outputPath;
    if (path == null || !File(path).existsSync()) {
      // (the file is gone: nothing left to send)
      await shots.markSent(u.item.id, DateTime.now());
      return;
    }
    try {
      // (photos go at 4K as JPEGs, their board copies small: party_upload_files.dart)
      final video = u.item.kind.name == 'video';
      final (send, thumb) = video
          ? (path, u.item.thumbPath)
          : await PartyUploadFiles.prepare(
              u.item.id,
              path,
              u.item.thumbPath,
              upscale: CameraCatalog.byId(u.item.cameraId).output.upscale,
            );
      // (the checksum is of what's sent; one remembered from an older build's
      // full-size file doesn't match it)
      final fresh = (await sha256.bind(File(send).openRead()).first).toString();
      final sum = u.sha256 == fresh ? u.sha256! : fresh;
      if (u.sha256 != sum) await shots.rememberChecksum(u.item.id, sum);
      // (the viewer's copy: not for a video, nor a fat-pixel camera's
      // true-size picture, already tiny)
      final view = video || CameraCatalog.byId(u.item.cameraId).output.upscale > 1
          ? null
          : await PartyUploadFiles.view(u.item.id, send);
      await api.upload(
        PartyUploadRequest(
          eventId: u.partyId,
          shotId: u.item.id,
          path: send,
          sha256: sum,
          cameraId: u.item.cameraId,
          capturedAt: u.item.capturedAt,
          video: video,
          thumbPath: thumb,
          viewPath: view,
        ),
      );
      await shots.markSent(u.item.id, DateTime.now());
      await PartyUploadFiles.done(u.item.id);
    } catch (e) {
      debugPrint('PartyUploader ${u.item.id}: $e');
      await shots.retryAt(u.item.id, DateTime.now().add(backoff(u.attempts)));
    }
  }

  static Future<void> _armNext() async {
    final c = _c;
    if (c == null) return;
    final next = await c.read(partyShotsProvider).nextTry();
    if (next == null) return;
    // (shots held back at a party with nobody else: looked at again in a
    // couple of minutes, not straight away over and over)
    final held = _heldUntil;
    final at = held != null && held.isAfter(next) ? held : next;
    final wait = at.difference(DateTime.now());
    _timer?.cancel();
    _timer = Timer(wait.isNegative ? Duration.zero : wait, kick);
  }
}

class _Resume with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) PartyUploader.kick();
  }
}
