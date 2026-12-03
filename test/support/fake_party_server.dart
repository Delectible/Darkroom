import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'package:darkroom/features/camera/application/camera_ui_state.dart' show PrefKeys;
import 'package:darkroom/features/cameras/domain/camera_catalog.dart';
import 'package:darkroom/features/party/application/party_api.dart';
import 'package:darkroom/features/party/domain/party_event.dart';
import 'package:darkroom/features/party/domain/party_invite.dart';

/// How the test server's network behaves (Party Roll test lab).
enum FakeNetwork {
  normal('Normal'),
  slow('Slow (3–6 s a call)'),
  flaky('Flaky (4 in 10 calls fail)'),
  offline('Offline (every call fails)');

  const FakeNetwork(this.label);
  final String label;
}

/// The Party Roll server, played by this phone until the real one exists:
/// everything a server would keep (events, guests, photos, who's a co-host,
/// who was removed) lives in this phone's preferences, and the test lab
/// (PartyLabScreen) can do what other people would: guests joining and
/// shooting, a host making you co-host or removing you, the clock jumping to
/// the end, the reveal or the deletion, and a bad network.
///
/// Your own uploads are kept as references to the shot files on this phone;
/// the pretend guests' photos are the app's bundled sample pictures.
class FakePartyServer implements PartyApi {
  @override
  Future<List<PartyPhoto>?> keptPhotos(PartyEvent event) async => null;

  @override
  Future<List<PartyGuest>?> keptGuests(PartyEvent event) async => null;

  @override
  Future<void> prune(Set<String> keep) async {}

  @override
  Map<String, Object?>? eventState(String eventId) => null;

  FakePartyServer(this._prefs);

  final SharedPreferencesWithCache _prefs;
  static final _rnd = math.Random();

  /// The pretend guests' pictures.
  static const samples = [
    'assets/samples/bridge.jpg',
    'assets/samples/autumn.jpg',
    'assets/samples/sunset.jpg',
  ];

  static const _names = [
    'Priya',
    'Jonah',
    'Aunt Sue',
    'Sam',
    'Lena',
    'Marcus',
    'Grandpa Joe',
    'Ivy',
    'Theo',
    'Noor',
    'Ben',
    'Rosa',
  ];

  // ---- the store ------------------------------------------------------------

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

  Map<String, Object?> _map(Map<String, Object?> s, String key) =>
      ((s[key] as Map?) ?? {}).cast<String, Object?>();

  PartyEvent? _byCode(String code) {
    final j = _map(_store, 'events')[code];
    return j == null ? null : PartyEvent.fromJson((j as Map).cast<String, Object?>());
  }

  PartyEvent? _byId(String id) {
    for (final j in _map(_store, 'events').values) {
      final e = PartyEvent.fromJson((j! as Map).cast<String, Object?>());
      if (e.id == id) return e;
    }
    return null;
  }

  Future<void> _put(PartyEvent e) async {
    final s = _store;
    s['events'] = {..._map(s, 'events'), e.code: e.toJson()};
    await _save(s);
  }

  List<Map<String, Object?>> _rows(String key, String code) => [
    for (final g in (_map(_store, key)[code] as List?) ?? const []) (g as Map).cast<String, Object?>(),
  ];

  Future<void> _putRows(String key, String code, List<Map<String, Object?>> rows) async {
    final s = _store;
    s[key] = {..._map(s, key), code: rows};
    await _save(s);
  }

  // ---- the lab's switches -------------------------------------------------------

  FakeNetwork get network => FakeNetwork.values.asNameMap()[_store['net']] ?? FakeNetwork.normal;

  Future<void> setNetwork(FakeNetwork n) async {
    final s = _store;
    s['net'] = n.name;
    await _save(s);
  }

  /// The next [n] uploads fail (as if the connection dropped mid-way).
  Future<void> failNextUploads(int n) async {
    final s = _store;
    s['failNext'] = n;
    await _save(s);
  }

  /// A call's trip to the server: a short wait, longer or failing as the
  /// lab's network says.
  Future<void> _trip() async {
    switch (network) {
      case FakeNetwork.normal:
        await Future<void>.delayed(Duration(milliseconds: 150 + _rnd.nextInt(250)));
      case FakeNetwork.slow:
        await Future<void>.delayed(Duration(milliseconds: 3000 + _rnd.nextInt(3000)));
      case FakeNetwork.flaky:
        await Future<void>.delayed(Duration(milliseconds: 300 + _rnd.nextInt(900)));
        if (_rnd.nextDouble() < .4) {
          throw const PartyApiException("Couldn't reach the Party Roll. Try again.");
        }
      case FakeNetwork.offline:
        await Future<void>.delayed(const Duration(milliseconds: 600));
        throw const PartyApiException('No signal. Check your connection and try again.');
    }
  }

  PartyEvent _need(String code) =>
      _byCode(code) ??
      (throw const PartyApiException(
        "There's no Party Roll with that code. Check it with the host.",
        retry: false,
        notFound: true,
      ));

  // ---- PartyApi -------------------------------------------------------------------

  @override
  Future<PartyEvent> lookup(String code) async {
    await _trip();
    final e = _need(code);
    return e.copyWith(guests: _rows('guests', code).length);
  }

  @override
  Future<PartyEvent> join(String code, {required String name}) async {
    await _trip();
    final e = _need(code);
    final rows = _rows('guests', code);
    final me = rows.indexWhere((g) => g['me'] == true);
    if (_store['removed$code'] == true) {
      throw const PartyApiException('A host took you out of this Party Roll.', retry: false);
    }
    if (e.endedAt(DateTime.now())) throw const PartyApiException('This Party Roll has ended.', retry: false);
    if (me < 0 && !e.joiningOpen) {
      throw const PartyApiException('The host has closed joining for now.', retry: false);
    }
    if (me < 0) {
      rows.add({'id': 'me', 'name': name, 'role': PartyRole.guest.name, 'me': true});
      await _putRows('guests', code, rows);
    }
    return _view(e, rows);
  }

  @override
  Future<PartyEvent> create({
    required String name,
    required String hostName,
    required List<String> rolls,
    required DateTime startsAt,
    required DateTime endsAt,
    required PartyReveal reveal,
  }) async {
    await _trip();
    final e = _newEvent(
      name: name,
      hostName: hostName,
      rolls: rolls,
      startsAt: startsAt,
      endsAt: endsAt,
      reveal: reveal,
    );
    await _put(e);
    await _putRows('guests', e.code, [
      {'id': 'me', 'name': hostName, 'role': PartyRole.host.name, 'me': true},
    ]);
    return e.copyWith(role: PartyRole.host, guests: 1);
  }

  PartyEvent _newEvent({
    required String name,
    required String hostName,
    required List<String> rolls,
    DateTime? startsAt,
    required DateTime endsAt,
    required PartyReveal reveal,
  }) {
    final now = startsAt ?? DateTime.now();
    final revealAt = reveal == PartyReveal.instant ? now : PartyEvent.morningAfter(endsAt);
    final code = PartyInvite.newCode();
    return PartyEvent(
      id: 'test-$code',
      code: code,
      name: name,
      hostName: hostName,
      rolls: rolls.take(PartyEvent.maxRolls).toList(),
      startsAt: now,
      endsAt: endsAt,
      revealAt: revealAt,
      keptUntil: (revealAt.isAfter(endsAt) ? revealAt : endsAt).add(PartyEvent.keep),
      reveal: reveal,
    );
  }

  /// The event as this phone sees it: its role, the counts.
  PartyEvent _view(PartyEvent e, List<Map<String, Object?>> rows) {
    final me = rows.where((g) => g['me'] == true).firstOrNull;
    final photos = _rows('photos', e.code).where((p) => p['gone'] != true).length;
    return e.copyWith(
      role: me == null ? PartyRole.guest : PartyRole.values.byName(me['role']! as String),
      guests: rows.length,
      shots: photos,
      removed: me == null && _store['removed${e.code}'] == true,
    );
  }

  @override
  Future<PartyEvent> refresh(PartyEvent event) async {
    await _trip();
    final e = _byCode(event.code);
    if (e == null) return event;
    return _view(e, _rows('guests', event.code));
  }

  @override
  Future<List<PartyGuest>> guests(PartyEvent event) async {
    await _trip();
    final photos = _rows('photos', event.code);
    return [
      for (final g in _rows('guests', event.code))
        PartyGuest(
          id: g['id']! as String,
          name: g['name']! as String,
          role: PartyRole.values.byName(g['role']! as String),
          shots: photos.where((p) => p['guest'] == g['id'] && p['gone'] != true).length,
          me: g['me'] == true,
        ),
    ];
  }

  @override
  Future<void> setCohost(PartyEvent event, PartyGuest guest, {required bool on}) async {
    await _trip();
    final rows = _rows('guests', event.code);
    for (final g in rows) {
      if (g['id'] == guest.id && g['role'] != PartyRole.host.name) {
        g['role'] = (on ? PartyRole.cohost : PartyRole.guest).name;
      }
    }
    await _putRows('guests', event.code, rows);
  }

  @override
  Future<void> remove(PartyEvent event, PartyGuest guest) async {
    await _trip();
    await _putRows(
      'guests',
      event.code,
      _rows('guests', event.code)..removeWhere((g) => g['id'] == guest.id),
    );
  }

  @override
  Future<PartyEvent> setJoining(PartyEvent event, {required bool open}) async {
    await _trip();
    await _put(_need(event.code).copyWith(joiningOpen: open));
    return event.copyWith(joiningOpen: open);
  }

  @override
  Future<PartyEvent> end(PartyEvent event) async {
    await _trip();
    final e = _endNow(_need(event.code));
    await _put(e);
    return event.copyWith(endsAt: e.endsAt, revealAt: e.revealAt, keptUntil: e.keptUntil);
  }

  PartyEvent _endNow(PartyEvent e) {
    final now = DateTime.now();
    final reveal = e.reveal == PartyReveal.instant ? e.revealAt : PartyEvent.morningAfter(now);
    return e.copyWith(
      endsAt: now,
      revealAt: reveal,
      keptUntil: (reveal.isAfter(now) ? reveal : now).add(PartyEvent.keep),
    );
  }

  @override
  Future<void> upload(PartyUploadRequest shot) async {
    await _trip();
    final s = _store;
    final fail = (s['failNext'] as num?)?.toInt() ?? 0;
    if (fail > 0) {
      s['failNext'] = fail - 1;
      await _save(s);
      throw const PartyApiException('The connection dropped mid-upload.');
    }
    final e = _byId(shot.eventId);
    if (e == null) throw const PartyApiException('That Party Roll is gone.', retry: false);
    final photos = _rows('photos', e.code);
    // one copy per shot id, however often it's sent
    if (photos.any((p) => p['id'] == shot.shotId)) return;
    photos.add({
      'id': shot.shotId,
      'guest': 'me',
      'camera': shot.cameraId,
      'at': shot.capturedAt.millisecondsSinceEpoch,
      'path': shot.path,
      'sha': shot.sha256,
    });
    await _putRows('photos', e.code, photos);
  }

  @override
  Future<List<PartyPhoto>> photos(PartyEvent event) async {
    await _trip();
    final e = _need(event.code);
    final now = DateTime.now();
    final names = {for (final g in _rows('guests', e.code)) g['id']! as String: g['name']! as String};
    final out = <PartyPhoto>[];
    for (final p in _rows('photos', e.code)) {
      if (p['gone'] == true || p['reported'] == true) continue;
      if (((_store['blocked'] as List?) ?? const []).contains(p['guest'])) continue;
      final at = DateTime.fromMillisecondsSinceEpoch((p['at']! as num).toInt());
      final camera = p['camera']! as String;
      // The reveal: all at once the morning after; with instant, each once
      // it has developed (its stock's develop time).
      final visible = e.reveal == PartyReveal.instant
          ? !at.add(CameraCatalog.byId(camera).developTime).isAfter(now) ||
                e.revealedAt(now) && !e.liveAt(now)
          : e.revealedAt(now);
      if (!visible) continue;
      final guest = p['guest']! as String;
      out.add(
        PartyPhoto(
          id: p['id']! as String,
          guestId: guest,
          guestName: names[guest] ?? (p['name'] as String?) ?? 'Someone',
          cameraId: camera,
          takenAt: at,
          path: p['path'] as String?,
          asset: p['asset'] as String?,
          mine: guest == 'me',
        ),
      );
    }
    out.sort((a, b) => a.takenAt.compareTo(b.takenAt));
    return out;
  }

  Future<void> _markPhoto(PartyEvent event, PartyPhoto photo, String flag) async {
    final photos = _rows('photos', event.code);
    for (final p in photos) {
      if (p['id'] == photo.id) p[flag] = true;
    }
    await _putRows('photos', event.code, photos);
  }

  @override
  Future<void> removePhoto(PartyEvent event, PartyPhoto photo) async {
    await _trip();
    await _markPhoto(event, photo, 'gone');
  }

  @override
  Future<void> said(String eventId, String shotId, DateTime takenAt) async {}

  @override
  int? liveShots(String eventId) => null;

  @override
  Future<void> reportPhoto(PartyEvent event, PartyPhoto photo) async {
    await _trip();
    await _markPhoto(event, photo, 'reported');
  }

  // (the test server keeps no reports for hosts: nobody else reports here)
  @override
  int alertCount(String eventId) => 0;

  @override
  Future<void> warmUp() async {}

  @override
  Future<(PartyEvent, List<PartyGuest>)> refreshWithGuests(PartyEvent event) async {
    // (the guests first: the event as late as it can be, as one request would be)
    final g = await guests(event);
    return (await refresh(event), g);
  }

  @override
  Future<List<PartyAlert>> alerts(PartyEvent event) async => const [];

  @override
  Future<void> answerAlert(PartyEvent event, PartyAlert alert, {required bool hide}) async {}

  @override
  Future<void> block(String guestId) async {
    await _trip();
    final s = _store;
    s['blocked'] = [...((s['blocked'] as List?) ?? const []), guestId];
    await _save(s);
  }

  // ---- what other people do (the test lab) ------------------------------------------

  /// A test event hosted by someone else, already running with guests and
  /// photos, that this phone hasn't joined: its code, to open as an invite.
  Future<String> inviteFromSomeoneElse({
    PartyReveal reveal = PartyReveal.morningAfter,
    Duration startsIn = Duration.zero,
  }) async {
    final start = DateTime.now().add(startsIn);
    final e = _newEvent(
      name: "Maya & Theo's wedding",
      hostName: 'Maya',
      rolls: const ['gold200', 'cinestill800t', 'hp5plus400'],
      startsAt: start,
      endsAt: start.add(const Duration(hours: 6)),
      reveal: reveal,
    );
    await _put(e);
    await _putRows('guests', e.code, [
      {'id': 'host', 'name': 'Maya', 'role': PartyRole.host.name},
    ]);
    await addGuests(e.code, 6);
    if (startsIn == Duration.zero) await guestsShoot(e.code, 18, spread: const Duration(hours: 2));
    return e.code;
  }

  /// [n] more people join [code].
  Future<void> addGuests(String code, int n) async {
    final rows = _rows('guests', code);
    for (var i = 0; i < n; i++) {
      final used = rows.map((g) => g['name']).toSet();
      final name = _names.firstWhere((x) => !used.contains(x), orElse: () => 'Guest ${rows.length + 1}');
      rows.add({
        'id': 'g${rows.length}-${_rnd.nextInt(1 << 20)}',
        'name': name,
        'role': PartyRole.guest.name,
      });
    }
    await _putRows('guests', code, rows);
  }

  /// Other people take [n] photos in [code], spread over the last [spread].
  Future<void> guestsShoot(String code, int n, {Duration spread = Duration.zero}) async {
    final e = _byCode(code);
    if (e == null) return;
    final others = _rows('guests', code).where((g) => g['me'] != true).toList();
    if (others.isEmpty) {
      await addGuests(code, 3);
      return guestsShoot(code, n, spread: spread);
    }
    final rolls = e.knownRolls;
    final photos = _rows('photos', code);
    final now = DateTime.now();
    for (var i = 0; i < n; i++) {
      final g = others[_rnd.nextInt(others.length)];
      photos.add({
        'id': 'p${now.microsecondsSinceEpoch}-$i',
        'guest': g['id'],
        'name': g['name'],
        'camera': rolls[_rnd.nextInt(rolls.length)],
        'at': now.subtract(spread * _rnd.nextDouble()).millisecondsSinceEpoch,
        'asset': samples[_rnd.nextInt(samples.length)],
      });
    }
    await _putRows('photos', code, photos);
  }

  /// The host makes this phone a co-host (or takes it back).
  Future<void> setMyRole(String code, PartyRole role) async {
    final rows = _rows('guests', code);
    for (final g in rows) {
      if (g['me'] == true) g['role'] = role.name;
    }
    await _putRows('guests', code, rows);
  }

  /// A host takes this phone out of [code].
  Future<void> removeMe(String code) async {
    await _putRows('guests', code, _rows('guests', code)..removeWhere((g) => g['me'] == true));
    final s = _store;
    s['removed$code'] = true;
    await _save(s);
  }

  Future<void> setJoiningOpen(String code, bool open) async {
    final e = _byCode(code);
    if (e != null) await _put(e.copyWith(joiningOpen: open));
  }

  /// The clock: the event ends now.
  Future<void> endNow(String code) async {
    final e = _byCode(code);
    if (e != null) await _put(_endNow(e));
  }

  /// The clock: the reveal is now (the event ended a moment ago).
  Future<void> revealNow(String code) async {
    final e = _byCode(code);
    if (e == null) return;
    final now = DateTime.now();
    await _put(
      e.copyWith(
        endsAt: e.liveAt(now) ? now.subtract(const Duration(seconds: 1)) : e.endsAt,
        revealAt: now.subtract(const Duration(seconds: 1)),
        keptUntil: now.add(PartyEvent.keep),
      ),
    );
  }

  /// The clock: the photos are no longer kept.
  Future<void> expire(String code) async {
    final e = _byCode(code);
    if (e == null) return;
    final now = DateTime.now();
    await _put(
      e.copyWith(
        endsAt: e.liveAt(now) ? now.subtract(const Duration(minutes: 2)) : e.endsAt,
        revealAt: e.revealedAt(now) ? e.revealAt : now.subtract(const Duration(minutes: 1)),
        keptUntil: now.subtract(const Duration(seconds: 1)),
      ),
    );
  }

  /// Puts back the time: the event runs for [hours] more from now.
  Future<void> reopen(String code, {int hours = 6}) async {
    final e = _byCode(code);
    if (e == null) return;
    final ends = DateTime.now().add(Duration(hours: hours));
    final reveal = e.reveal == PartyReveal.instant ? e.startsAt : PartyEvent.morningAfter(ends);
    await _put(e.copyWith(endsAt: ends, revealAt: reveal, keptUntil: ends.add(PartyEvent.keep)));
    final s = _store;
    s.remove('removed$code');
    await _save(s);
  }

  /// Everything the test server holds, gone.
  Future<void> wipe() => _prefs.remove(PrefKeys.partyLocal);

  // ---- guests shooting live --------------------------------------------------------

  static Timer? _live;
  static String? liveCode;

  /// Other guests keep shooting into [code], a photo every few seconds,
  /// while the app runs (null stops it).
  void shootLive(String? code) {
    _live?.cancel();
    liveCode = code;
    if (code == null) return;
    _live = Timer.periodic(const Duration(seconds: 4), (_) => unawaited(guestsShoot(code, 1)));
  }
}
