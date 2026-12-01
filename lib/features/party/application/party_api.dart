import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/party_event.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys;
import 'fake_party_server.dart';
import 'http_party_api.dart';
import 'party_vault.dart';

/// Something the server said no to, or couldn't be reached for.
class PartyApiException implements Exception {
  const PartyApiException(this.message, {this.retry = true, this.notFound = false});

  /// Plain words for the person.
  final String message;

  /// Worth trying again later (no signal, the server busy).
  final bool retry;

  /// No event has that code.
  final bool notFound;

  @override
  String toString() => message;
}

/// One shot handed to the server.
class PartyUploadRequest {
  const PartyUploadRequest({
    required this.eventId,
    required this.shotId,
    required this.path,
    required this.sha256,
    required this.cameraId,
    required this.capturedAt,
    required this.video,
    this.thumbPath,
  });

  /// The phone's own small copy, sent after the picture.
  final String? thumbPath;

  final String eventId;

  /// The shot's own id: the server keeps one copy per id, so a retry never
  /// makes a second.
  final String shotId;
  final String path;
  final String sha256;
  final String cameraId;
  final DateTime capturedAt;
  final bool video;
}

/// What the app asks the Party Roll server. The server itself (Cloudflare)
/// comes once the app side is settled; until then [FakePartyServer] stands
/// in, on the phone, behind the Debug preview switch (with its test lab).
abstract class PartyApi {
  /// The event behind an invite code, for the join screen.
  Future<PartyEvent> lookup(String code);

  Future<PartyEvent> join(String code, {required String name});

  /// A host's new event. The server checks Pro, leniently: a purchase,
  /// an offer or promo code, or a device on the Debug list; when the store
  /// can't answer, yes.
  Future<PartyEvent> create({
    required String name,
    required String hostName,
    required List<String> rolls,
    required DateTime startsAt,
    required DateTime endsAt,
    required PartyReveal reveal,
  });

  /// The event as it stands now (guests, shots, end time, removed).
  Future<PartyEvent> refresh(PartyEvent event);

  Future<List<PartyGuest>> guests(PartyEvent event);

  Future<void> setCohost(PartyEvent event, PartyGuest guest, {required bool on});

  Future<void> remove(PartyEvent event, PartyGuest guest);

  Future<PartyEvent> setJoining(PartyEvent event, {required bool open});

  Future<PartyEvent> end(PartyEvent event);

  /// Sends one shot; returns once the server has it and its checksum
  /// matched. Throws [PartyApiException] otherwise.
  Future<void> upload(PartyUploadRequest shot);

  /// The board: every photo the event's reveal lets this phone see (none
  /// before a morning-after reveal; developed ones with instant).
  Future<List<PartyPhoto>> photos(PartyEvent event);

  /// A host or co-host takes a photo off the board, for everyone.
  Future<void> removePhoto(PartyEvent event, PartyPhoto photo);

  /// Reported: hidden for this phone at once, and sent to be looked at
  /// (hidden for everyone when a host or co-host reports it, or two guests
  /// do; a guest's report during the party asks the hosts: [alerts]).
  Future<void> reportPhoto(PartyEvent event, PartyPhoto photo);

  /// For a host or co-host: guests' reports waiting for an answer.
  Future<List<PartyAlert>> alerts(PartyEvent event);

  /// A host's answer to a report: [hide] it for everyone, or keep it.
  Future<void> answerAlert(PartyEvent event, PartyAlert alert, {required bool hide});

  /// Blocks a person: their photos hidden for this phone at every party.
  Future<void> block(String guestId);

  /// How many reports wait for this phone's answer, as the last photo list
  /// said (hosts and co-hosts only).
  int alertCount(String eventId) => 0;

  /// "This phone just took [shotId]": counted at once, before the upload.
  Future<void> said(String eventId, String shotId, DateTime takenAt);

  /// The party's shot count as the last photo list said it (live, everyone's
  /// shots as they're taken); null if not known.
  int? liveShots(String eventId) => null;
}

/// The test server on the phone, or the real one (Debug > Party Roll: real
/// server).
final partyApiProvider = Provider<PartyApi>((ref) {
  final prefs = ref.watch(sharedPrefsProvider);
  if (ref.watch(partyRealServerProvider)) return HttpPartyApi(PartyVault(prefs));
  return FakePartyServer(prefs);
});

/// Debug: talk to the real Party Roll server instead of the test one.
final partyRealServerProvider = NotifierProvider<PartyRealServerNotifier, bool>(PartyRealServerNotifier.new);

class PartyRealServerNotifier extends Notifier<bool> {
  @override
  bool build() {
    try {
      return ref.read(sharedPrefsProvider).getBool(PrefKeys.partyServer) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> set(bool real) async {
    state = real;
    await ref.read(sharedPrefsProvider).setBool(PrefKeys.partyServer, real);
  }
}
