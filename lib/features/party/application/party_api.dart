import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/party_event.dart';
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

/// Parties the server says are gone (deleted by a host, a moderator or the
/// cleanup): their ids, as any request about them hears "That Party Roll is
/// gone." The party state takes them off the phone.
abstract final class PartyGone {
  static final _c = StreamController<String>.broadcast();
  static Stream<String> get stream => _c.stream;
  static void add(String id) => _c.add(id);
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
    this.viewPath,
  });

  /// The phone's own small copy, sent after the picture.
  final String? thumbPath;

  /// The viewer's screen-sized copy (PartyUploadFiles.view), sent with it.
  final String? viewPath;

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

/// What the app asks the Party Roll server (darkroom-site `api/`, on Cloudflare).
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

  /// Gets ready to talk to the server (this phone's key, a connection),
  /// before the person is done filling in a form: the request after it is
  /// quick.
  Future<void> warmUp() async {}

  /// The event and its guest list together (one request where the server
  /// can).
  Future<(PartyEvent, List<PartyGuest>)> refreshWithGuests(PartyEvent event) async =>
      (await refresh(event), await guests(event));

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

  /// The photos as last fetched (kept on the phone), at once, without
  /// asking the server; null when there are none.
  Future<List<PartyPhoto>?> keptPhotos(PartyEvent event) async => null;

  /// The guest list as Party Info last showed it (kept on the phone), at
  /// once, without asking the server; null when there's none.
  Future<List<PartyGuest>?> keptGuests(PartyEvent event) async => null;

  /// Lets go of what's kept on the phone for parties not in [keep] (left,
  /// deleted, or past keeping): their photo lists and guest lists.
  Future<void> prune(Set<String> keep) async {}

  /// The party's state as the last photo list brought it (its end, reveal,
  /// guests, joining, this phone's role), or null.
  Map<String, Object?>? eventState(String eventId) => null;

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

/// The Party Roll server (darkroomcamera.app; tests stand in their own).
final partyApiProvider = Provider<PartyApi>(
  (ref) => HttpPartyApi(PartyVault(ref.watch(sharedPrefsProvider))),
);
