import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys;
import '../domain/party_event.dart';
import '../domain/party_invite.dart';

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
/// comes once the app side is settled; until then [LocalPartyApi] stands in,
/// on the phone, behind the Debug preview switch.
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
}

final partyApiProvider = Provider<PartyApi>((ref) => LocalPartyApi(ref.watch(sharedPrefsProvider)));

/// The server's stand-in until it exists: events live in this phone's
/// preferences, so one phone can host, join (its own code) and shoot, and
/// every screen can be tried. Uploads are accepted as they come.
class LocalPartyApi implements PartyApi {
  LocalPartyApi(this._prefs);

  final SharedPreferencesWithCache _prefs;
  final _rnd = math.Random();

  Map<String, Object?> get _store {
    final raw = _prefs.getString(PrefKeys.partyLocal);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  Future<void> _save(Map<String, Object?> s) => _prefs.setString(PrefKeys.partyLocal, jsonEncode(s));

  Map<String, Object?> _events() => ((_store['events'] as Map?) ?? {}).cast<String, Object?>();

  PartyEvent? _byCode(String code) {
    final j = _events()[code];
    return j == null ? null : PartyEvent.fromJson((j as Map).cast<String, Object?>());
  }

  Future<void> _put(PartyEvent e) async {
    final s = _store;
    s['events'] = {..._events(), e.code: e.toJson()};
    await _save(s);
  }

  List<Map<String, Object?>> _guestRows(String code) => [
    for (final g in ((_store['guests'] as Map?)?[code] as List?) ?? const [])
      (g as Map).cast<String, Object?>(),
  ];

  Future<void> _putGuests(String code, List<Map<String, Object?>> rows) async {
    final s = _store;
    s['guests'] = {...((s['guests'] as Map?) ?? {}).cast<String, Object?>(), code: rows};
    await _save(s);
  }

  Future<void> _later() => Future<void>.delayed(Duration(milliseconds: 150 + _rnd.nextInt(250)));

  PartyEvent _need(String code) =>
      _byCode(code) ??
      (throw const PartyApiException(
        "There's no Party Roll with that code. Check it with the host.",
        retry: false,
        notFound: true,
      ));

  @override
  Future<PartyEvent> lookup(String code) async {
    await _later();
    return _need(code);
  }

  @override
  Future<PartyEvent> join(String code, {required String name}) async {
    await _later();
    final e = _need(code);
    if (!e.liveAt(DateTime.now())) {
      throw const PartyApiException('This Party Roll has ended.', retry: false);
    }
    final rows = _guestRows(code);
    final me = rows.indexWhere((g) => g['me'] == true);
    if (me < 0 && !e.joiningOpen) {
      throw const PartyApiException('The host has closed joining for now.', retry: false);
    }
    if (me < 0) {
      rows.add({'id': 'me', 'name': name, 'role': PartyRole.guest.name, 'me': true, 'shots': 0});
      await _putGuests(code, rows);
    }
    final role = me < 0 ? PartyRole.guest : PartyRole.values.byName(rows[me]['role']! as String);
    final joined = e.copyWith(guests: rows.length, role: role);
    await _put(e.copyWith(guests: rows.length));
    return joined;
  }

  @override
  Future<PartyEvent> create({
    required String name,
    required String hostName,
    required List<String> rolls,
    required DateTime endsAt,
    required PartyReveal reveal,
  }) async {
    await _later();
    final now = DateTime.now();
    final revealAt = reveal == PartyReveal.instant ? now : PartyEvent.morningAfter(endsAt);
    final code = PartyInvite.newCode();
    final e = PartyEvent(
      id: 'local-$code',
      code: code,
      name: name,
      hostName: hostName,
      rolls: rolls.take(PartyEvent.maxRolls).toList(),
      startsAt: now,
      endsAt: endsAt,
      revealAt: revealAt,
      keptUntil: (revealAt.isAfter(endsAt) ? revealAt : endsAt).add(PartyEvent.keep),
      reveal: reveal,
      role: PartyRole.host,
      guests: 1,
    );
    await _put(e);
    // A few stand-in guests, so the host's screens have someone in them.
    await _putGuests(code, [
      {'id': 'me', 'name': hostName, 'role': PartyRole.host.name, 'me': true, 'shots': 0},
      for (final (i, n) in const ['Priya', 'Jonah', 'Aunt Sue', 'Sam'].indexed)
        {'id': 'g$i', 'name': n, 'role': PartyRole.guest.name, 'shots': 3 + i * 7},
    ]);
    return e.copyWith(guests: 5);
  }

  @override
  Future<PartyEvent> refresh(PartyEvent event) async {
    final e = _byCode(event.code);
    if (e == null) return event;
    final rows = _guestRows(event.code);
    final me = rows.where((g) => g['me'] == true).firstOrNull;
    final shots = rows.fold<int>(0, (n, g) => n + ((g['shots'] as num?)?.toInt() ?? 0));
    return e.copyWith(
      role: me == null ? event.role : PartyRole.values.byName(me['role']! as String),
      guests: rows.length,
      shots: shots,
      removed: me == null && event.role != PartyRole.host,
    );
  }

  @override
  Future<List<PartyGuest>> guests(PartyEvent event) async {
    await _later();
    return [
      for (final g in _guestRows(event.code))
        PartyGuest(
          id: g['id']! as String,
          name: g['name']! as String,
          role: PartyRole.values.byName(g['role']! as String),
          shots: (g['shots'] as num?)?.toInt() ?? 0,
          me: g['me'] == true,
        ),
    ];
  }

  @override
  Future<void> setCohost(PartyEvent event, PartyGuest guest, {required bool on}) async {
    await _later();
    final rows = _guestRows(event.code);
    for (final g in rows) {
      if (g['id'] == guest.id && g['role'] != PartyRole.host.name) {
        g['role'] = (on ? PartyRole.cohost : PartyRole.guest).name;
      }
    }
    await _putGuests(event.code, rows);
  }

  @override
  Future<void> remove(PartyEvent event, PartyGuest guest) async {
    await _later();
    await _putGuests(event.code, _guestRows(event.code)..removeWhere((g) => g['id'] == guest.id));
  }

  @override
  Future<PartyEvent> setJoining(PartyEvent event, {required bool open}) async {
    await _later();
    final e = _need(event.code).copyWith(joiningOpen: open);
    await _put(e);
    return event.copyWith(joiningOpen: open);
  }

  @override
  Future<PartyEvent> end(PartyEvent event) async {
    await _later();
    final now = DateTime.now();
    final reveal = event.reveal == PartyReveal.instant ? event.revealAt : PartyEvent.morningAfter(now);
    final e = _need(event.code).copyWith(
      endsAt: now,
      revealAt: reveal,
      keptUntil: (reveal.isAfter(now) ? reveal : now).add(PartyEvent.keep),
    );
    await _put(e);
    return event.copyWith(endsAt: e.endsAt, revealAt: e.revealAt, keptUntil: e.keptUntil);
  }

  @override
  Future<void> upload(PartyUploadRequest shot) async {
    await _later();
    final rows = _guestRows(_events().keys.firstWhere((c) => 'local-$c' == shot.eventId, orElse: () => ''));
    if (rows.isEmpty) return;
    for (final g in rows) {
      if (g['me'] == true) g['shots'] = ((g['shots'] as num?)?.toInt() ?? 0) + 1;
    }
    await _putGuests(shot.eventId.replaceFirst('local-', ''), rows);
  }
}
