import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/party_event.dart';
import 'fake_party_server.dart';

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
  });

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

  /// Reported: hidden for this phone at once, and sent to be looked at.
  Future<void> reportPhoto(PartyEvent event, PartyPhoto photo);
}

final partyApiProvider = Provider<PartyApi>((ref) => FakePartyServer(ref.watch(sharedPrefsProvider)));
