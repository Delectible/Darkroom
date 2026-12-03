import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../core/diagnostics/crumbs.dart';
import '../../../core/diagnostics/launch_timer.dart';
import '../../../core/diagnostics/perf_recorder.dart';

import '../domain/party_event.dart';
import 'party_api.dart';
import 'party_http.dart';
import 'party_identity.dart';
import 'party_vault.dart';

/// The real Party Roll server (darkroom-site's Worker, /api). Every request
/// is signed with the phone's key (PartyIdentity): no accounts, no tokens.
///
///   X-DR-Member  the public key (base64url)
///   X-DR-Time    ms since epoch
///   X-DR-Sig     Ed25519 of METHOD \n PATH \n TIME \n sha256(body) hex
///
/// Some networks block the new darkroomcamera.app name (seen on a managed
/// Wi-Fi: the browser gets through, apps don't). The same Worker also
/// answers at its workers.dev address, so when one can't be reached the
/// other is tried, and whichever worked is used first from then on.
class HttpPartyApi implements PartyApi {
  HttpPartyApi(this._vault, {String base = main, List<String> fallbacks = const [backup]})
    : _bases = [base, ...fallbacks];

  static const main = 'https://darkroomcamera.app';
  static const backup = 'https://darkroom-site.darkroomphotoapp.workers.dev';

  final PartyVault _vault;
  final List<String> _bases;

  /// The address in use (the one that last worked).
  String get base => _bases.first;
  PartyIdentity? _id;
  http.Client get _client => PartyHttp.client;

  Future<PartyIdentity> get _identity async => _id ??= await PartyIdentity.load(_vault);

  /// Signed headers for [method] [path] with [body].
  Future<Map<String, String>> _sign(String method, String path, List<int> body) async {
    final id = await _identity;
    final time = DateTime.now().millisecondsSinceEpoch.toString();
    final msg = '$method\n${Uri.parse(path).path}\n$time\n${c.sha256.convert(body)}';
    return {'x-dr-member': id.id, 'x-dr-time': time, 'x-dr-sig': await id.sign(utf8.encode(msg))};
  }

  Future<Object?> _call(
    String method,
    String path, {
    Object? json,
    List<int>? bytes,
    Map<String, String>? extra,
  }) async {
    final body = bytes ?? (json == null ? const <int>[] : utf8.encode(jsonEncode(json)));
    try {
      final res = await _send(method, path, body, json != null, extra);
      final text = utf8.decode(res.bodyBytes, allowMalformed: true);
      Object? data;
      try {
        data = text.isEmpty ? null : jsonDecode(text);
      } catch (_) {
        data = null;
      }
      if (res.statusCode >= 200 && res.statusCode < 300) return data;
      final message = data is Map && data['error'] is String
          ? data['error'] as String
          : 'Something went wrong. Try again.';
      throw PartyApiException(
        message,
        retry: res.statusCode >= 500 || res.statusCode == 429 || res.statusCode == 422,
        notFound: res.statusCode == 404,
      );
    } on PartyApiException {
      rethrow;
    } on SocketException {
      throw const PartyApiException('No signal. Check your connection and try again.');
    } on http.ClientException {
      throw const PartyApiException('No signal. Check your connection and try again.');
    } on TimeoutException {
      throw const PartyApiException('No signal. Check your connection and try again.');
    } on HttpException {
      throw const PartyApiException("Couldn't reach the Party Roll. Try again.");
    } catch (e) {
      if (e is PartyApiException) rethrow;
      throw const PartyApiException("Couldn't reach the Party Roll. Try again.");
    }
  }

  /// Sends to each address in turn until one answers. Once a server has
  /// answered, its answer stands. A request with no body that hears nothing
  /// for 15 s moves on too (a held-up connection); one with a body waits
  /// longer and doesn't: the server may have acted on it, and sending it
  /// again elsewhere could make a second party.
  Future<http.Response> _send(
    String method,
    String path,
    List<int> body,
    bool isJson,
    Map<String, String>? extra,
  ) async {
    if (body.isEmpty && _bases.length > 1) return _race(method, path, extra);
    if (body.isNotEmpty) await _probe();
    Object? last;
    for (final b in List.of(_bases)) {
      try {
        final req = http.Request(method, Uri.parse('$b$path'))
          ..headers.addAll(await _sign(method, path, body))
          ..headers.addAll(extra ?? const {});
        if (isJson) req.headers['content-type'] = 'application/json';
        if (body.isNotEmpty) req.bodyBytes = body;
        final wait = Duration(seconds: body.isEmpty ? 15 : 90);
        final res = await http.Response.fromStream(await _client.send(req).timeout(wait));
        if (b != _bases.first) {
          _bases
            ..remove(b)
            ..insert(0, b);
        }
        return res;
      } on SocketException catch (e) {
        last = e;
      } on http.ClientException catch (e) {
        last = e;
      } on TimeoutException catch (e) {
        if (body.isNotEmpty) rethrow;
        last = e;
      }
    }
    throw last ?? const SocketException('no address');
  }

  /// A request with no body (it changes nothing, so asking twice is
  /// harmless): the address that last worked first, and if it hasn't
  /// answered in 1.5 s the other one too; whichever answers first. (The
  /// owner's phone waited the whole 15 s on darkroomcamera.app for every
  /// party list and invite, then got the answer from the other address at
  /// once.)
  Future<http.Response> _race(String method, String path, Map<String, String>? extra) {
    final done = Completer<http.Response>();
    final order = List.of(_bases);
    var failed = 0;
    var others = false;
    Timer? soon;
    late void Function() askOthers;
    Future<void> ask(String b) async {
      try {
        final req = http.Request(method, Uri.parse('$b$path'))
          ..headers.addAll(await _sign(method, path, const []))
          ..headers.addAll(extra ?? const {});
        final res = await http.Response.fromStream(
          await _client.send(req).timeout(const Duration(seconds: 15)),
        );
        if (done.isCompleted) return;
        soon?.cancel();
        if (b != _bases.first) {
          _bases
            ..remove(b)
            ..insert(0, b);
        }
        done.complete(res);
      } catch (e) {
        failed++;
        if (done.isCompleted) return;
        if (failed == order.length) {
          done.completeError(e);
        } else {
          // (the first failing outright: the others at once)
          askOthers();
        }
      }
    }

    askOthers = () {
      if (others || done.isCompleted) return;
      others = true;
      soon?.cancel();
      for (final b in order.skip(1)) {
        unawaited(ask(b));
      }
    };
    unawaited(ask(order.first));
    soon = Timer(const Duration(milliseconds: 1500), askOthers);
    return done.future;
  }

  Future<void>? _probed;

  /// Before the first request that can't be sent twice: finds an address
  /// that answers at all (an unsigned GET, turned away at once with "Not
  /// signed") and puts it first. Once per session; nothing found, the
  /// order stays and the request goes out as usual.
  Future<void> _probe() => _probed ??= () async {
    if (_bases.length < 2) return;
    // (the same race as any read: whichever address answers first leads)
    try {
      await _race('GET', '/api/health', null);
    } catch (_) {
      _probed = null; // (none answered: look again next time)
    }
  }();

  PartyEvent _event(Object? j) => PartyEvent.fromJson((j! as Map).cast<String, Object?>());

  @override
  Future<PartyEvent> lookup(String code) {
    // (an invite link asks as soon as it opens the app, while the app is
    // still starting: the join screen then picks up that same answer)
    final kept = _lookups[code];
    if (kept != null && DateTime.now().difference(kept.$1) < const Duration(minutes: 1)) return kept.$2;
    // (each step timed: Debug > Performance Report and Crash Reports'
    // last moments show where an invite's wait goes)
    Future<PartyEvent> ask() async {
      final t = Stopwatch()..start();
      _note('invite: asking');
      await _identity;
      _note('invite: key ready ${t.elapsedMilliseconds} ms');
      final e = _event(await _call('GET', '/api/codes/$code'));
      _note('invite: answered ${t.elapsedMilliseconds} ms');
      return e;
    }

    final f = ask();
    _lookups[code] = (DateTime.now(), f);
    // (a failed answer isn't kept: asked again next time)
    unawaited(f.then<void>((_) {}, onError: (Object _) => _lookups.remove(code)));
    return f;
  }

  final _lookups = <String, (DateTime, Future<PartyEvent>)>{};

  static void _note(String what) {
    LaunchTimer.after(what.split(' ').take(2).join(' '));
    PerfRecorder.event(what);
    Crumbs.add(what);
  }

  @override
  Future<PartyEvent> join(String code, {required String name}) async =>
      _event(await _call('POST', '/api/codes/$code/join', json: {'name': name}));

  @override
  Future<PartyEvent> create({
    required String name,
    required String hostName,
    required List<String> rolls,
    required DateTime startsAt,
    required DateTime endsAt,
    required PartyReveal reveal,
  }) async => _event(
    await _call(
      'POST',
      '/api/events',
      json: {
        'name': name,
        'hostName': hostName,
        'rolls': rolls,
        'startsAt': startsAt.millisecondsSinceEpoch,
        'endsAt': endsAt.millisecondsSinceEpoch,
        'reveal': reveal.name,
        // (minutes behind UTC, as the web's getTimezoneOffset: the 9am reveal)
        'tzOffset': -DateTime.now().timeZoneOffset.inMinutes,
      },
    ),
  );

  @override
  Future<PartyEvent> refresh(PartyEvent event) async {
    final e = _event(await _call('GET', '/api/events/${event.id}'));
    // (the host's name only comes with a lookup)
    return e.hostName.isEmpty ? _withHost(e, event.hostName) : e;
  }

  PartyEvent _withHost(PartyEvent e, String host) => PartyEvent.fromJson({...e.toJson(), 'host': host});

  @override
  Future<List<PartyGuest>> guests(PartyEvent event) async {
    final list = (await _call('GET', '/api/events/${event.id}/guests'))! as List;
    return _guestsOf(list);
  }

  List<PartyGuest> _guestsOf(List<Object?> list) {
    return [
      for (final g in list.cast<Map<String, Object?>>())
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
  Future<void> setCohost(PartyEvent event, PartyGuest guest, {required bool on}) =>
      _call('POST', '/api/events/${event.id}/guests/${guest.id}', json: {'action': on ? 'cohost' : 'guest'});

  @override
  Future<void> remove(PartyEvent event, PartyGuest guest) =>
      _call('POST', '/api/events/${event.id}/guests/${guest.id}', json: {'action': 'remove'});

  @override
  Future<PartyEvent> setJoining(PartyEvent event, {required bool open}) async => _withHost(
    _event(await _call('POST', '/api/events/${event.id}/joining', json: {'open': open})),
    event.hostName,
  );

  @override
  Future<PartyEvent> end(PartyEvent event) async =>
      _withHost(_event(await _call('POST', '/api/events/${event.id}/end')), event.hostName);

  @override
  Future<void> upload(PartyUploadRequest shot) async {
    final bytes = await File(shot.path).readAsBytes();
    // The board's small copy (made on the phone: the server never processes
    // pictures) rides along at the end: one request per shot.
    final thumbPath = shot.thumbPath;
    final thumb = thumbPath != null && File(thumbPath).existsSync()
        ? await File(thumbPath).readAsBytes()
        : null;
    final small = thumb != null && thumb.length < 2 * 1024 * 1024 ? thumb : null;
    await _call(
      'PUT',
      '/api/events/${shot.eventId}/photos/${shot.shotId}',
      bytes: small == null
          ? bytes
          : (BytesBuilder(copy: false)
                  ..add(bytes)
                  ..add(small))
                .takeBytes(),
      extra: {
        'x-dr-sha256': shot.sha256,
        'x-dr-camera': shot.cameraId,
        'x-dr-taken': shot.capturedAt.millisecondsSinceEpoch.toString(),
        if (small != null) 'x-dr-thumb-bytes': small.length.toString(),
      },
    );
  }

  /// Each event's last photo list, its ETag and its cursor: asked again,
  /// the server answers "not modified" (nothing read) or with just what
  /// changed since the cursor (new photos, and the ids of ones gone).
  final _lists = <String, ({String? tag, int? cursor, List<PartyPhoto> photos})>{};

  PartyPhoto _photo(Map<String, Object?> p) {
    final photoPath = p['url']! as String;
    return PartyPhoto(
      id: p['id']! as String,
      guestId: p['guestId']! as String,
      guestName: p['guestName']! as String,
      cameraId: p['cameraId']! as String,
      takenAt: DateTime.fromMillisecondsSinceEpoch((p['takenAt']! as num).toInt()),
      url: '$base$photoPath',
      thumbUrl: p['thumb'] == null ? null : '$base${p['thumb']}',
      // (signed when a picture is fetched: good for a few minutes)
      sign: () => _sign('GET', photoPath, const []),
      mine: p['mine'] == true,
    );
  }

  @override
  Future<List<PartyPhoto>> photos(PartyEvent event) async {
    final had = _lists[event.id];
    // (a few seconds back: a change being written as the last list was read)
    final since = had?.cursor == null ? null : had!.cursor! - 5000;
    final path = '/api/events/${event.id}/photos';
    final http.Response res;
    try {
      res = await _send(
        'GET',
        since == null ? path : '$path?since=$since',
        const [],
        false,
        had?.tag == null ? null : {'if-none-match': had!.tag!},
      );
    } on PartyApiException {
      rethrow;
    } catch (_) {
      throw const PartyApiException('No signal. Check your connection and try again.');
    }
    final live = int.tryParse(res.headers['x-dr-shots'] ?? '');
    if (live != null) _live[event.id] = live;
    _alerts[event.id] = int.tryParse(res.headers['x-dr-alerts'] ?? '') ?? 0;
    final cursor = int.tryParse(res.headers['x-dr-cursor'] ?? '');
    final tag = res.headers['etag'];
    if (res.statusCode == 304 && had != null) {
      _lists[event.id] = (tag: had.tag, cursor: cursor ?? had.cursor, photos: had.photos);
      return had.photos;
    }
    if (res.statusCode != 200) {
      _lists.remove(event.id);
      // (the usual errors, worded as every other call's)
      await _call('GET', path);
      return const [];
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    List<PartyPhoto> out;
    if (body is Map && had != null) {
      // just the changes: merged into what's here
      final gone = {...((body['removed'] as List?) ?? const []).cast<String>()};
      final fresh = [
        for (final p in ((body['photos'] as List?) ?? const []).cast<Map<String, Object?>>()) _photo(p),
      ];
      final byId = {for (final p in had.photos) p.id: p};
      for (final id in gone) {
        byId.remove(id);
      }
      for (final p in fresh) {
        byId[p.id] = p;
      }
      out = byId.values.toList()..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    } else {
      out = [for (final p in (body as List).cast<Map<String, Object?>>()) _photo(p)];
    }
    _lists[event.id] = (tag: tag, cursor: cursor, photos: out);
    return out;
  }

  // ---- moderator device ----------------------------------------------------------

  /// Enrolls this phone as a moderator device with the review page's key
  /// (used once, never kept); returns the push topic for its alerts.
  Future<String> modEnroll(String key, String name) async {
    final j = (await _call('POST', '/api/mod/enroll', json: {'key': key, 'name': name}))! as Map;
    return j['topic'] as String? ?? '';
  }

  Future<void> modLeave() => _call('POST', '/api/mod/leave');

  // Moderation's two lists are kept on the phone with the server's tag for
  // them: the screen opens on the copy at once, and asking again sends the
  // tag, so an unchanged list comes back as an empty 304 (the server doesn't
  // even make it). [check] false: the whole list, whatever the tag.
  static Future<File> _modFile(String key) async =>
      File('${(await getApplicationSupportDirectory()).path}/moderation_$key.json');

  static Future<Map<String, Object?>?> _modKept(String key) async {
    try {
      final f = await _modFile(key);
      if (!f.existsSync()) return null;
      return (jsonDecode(await f.readAsString()) as Map).cast<String, Object?>();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>> _modGet(String key, String path, {bool check = true}) async {
    final kept = await _modKept(key);
    final tag = check ? (kept?['etag'] as String?) : null;
    final res = await _send('GET', path, const [], false, {'if-none-match': ?tag});
    if (res.statusCode == 304 && kept != null) return (kept['body']! as Map).cast<String, Object?>();
    final data = res.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    if (res.statusCode < 200 || res.statusCode >= 300 || data is! Map) {
      throw PartyApiException(
        data is Map && data['error'] is String ? data['error'] as String : 'Something went wrong. Try again.',
        retry: res.statusCode >= 500,
      );
    }
    try {
      await (await _modFile(key)).writeAsString(jsonEncode({'etag': res.headers['etag'], 'body': data}));
    } catch (_) {}
    return data.cast<String, Object?>();
  }

  /// The reports as last fetched (no network), or null.
  Future<(String, List<ModReport>)?> modReportsKept() async {
    final kept = await _modKept('reports');
    final body = kept?['body'];
    return body is Map ? _reportsOf(body) : null;
  }

  /// The Parties numbers as last fetched (no network), or null.
  Future<Map<String, Object?>?> modStatsKept() async {
    final body = (await _modKept('stats'))?['body'];
    return body is Map ? body.cast<String, Object?>() : null;
  }

  /// The reported photos waiting, oldest first, and the push topic.
  Future<(String, List<ModReport>)> modReports({bool check = true}) async =>
      _reportsOf(await _modGet('reports', '/api/mod/reports', check: check));

  (String, List<ModReport>) _reportsOf(Map<dynamic, dynamic> j) {
    int? ms(Object? v) => (v as num?)?.toInt();
    final list = [
      for (final r in ((j['reports'] as List?) ?? const []).cast<Map<String, Object?>>())
        ModReport(
          event: r['event']! as String,
          photo: r['photo']! as String,
          party: r['party'] as String? ?? '',
          code: r['code'] as String?,
          by: r['by'] as String? ?? 'Someone',
          reports: ms(r['reports']) ?? 1,
          byHost: r['byHost'] == true,
          at: DateTime.fromMillisecondsSinceEpoch(ms(r['at']) ?? 0),
          state: r['state'] as String? ?? '',
          tone: r['tone'] as String? ?? '',
          // (from when it came in: right for a kept copy too)
          due: DateTime.fromMillisecondsSinceEpoch(ms(r['at']) ?? 0)
              .add(const Duration(days: 1))
              .difference(DateTime.now()),
          seenBy: r['seenBy'] as String? ?? '',
          byRemoved: r['byRemoved'] == true,
          takenAt: ms(r['takenAt']) == null ? null : DateTime.fromMillisecondsSinceEpoch(ms(r['takenAt'])!),
          camera: r['camera'] as String?,
          byWaiting: ms(r['byWaiting']) ?? 1,
          test: r['test'] == true,
          picture: PartyPhoto(
            id: 'mod-${r['photo']}',
            guestId: '',
            guestName: r['by'] as String? ?? '',
            cameraId: r['camera'] as String? ?? '',
            takenAt: DateTime.now(),
            url: '$base${r['url']}',
            thumbUrl: '$base${r['thumb']}',
            sign: () => _sign('GET', r['url']! as String, const []),
          ),
        ),
    ];
    return (j['topic'] as String? ?? '', list);
  }

  /// The server's numbers (counts and sizes only), for the Parties tab: as
  /// counted on the hour, or now ([fresh]).
  Future<Map<String, Object?>> modStats({bool fresh = false, bool check = true}) =>
      _modGet('stats', '/api/mod/stats${fresh ? '?fresh' : ''}', check: check && !fresh);

  /// A server tool ('cleanup', 'recount', 'tests', 'ping', 'delete' with a
  /// code); its message.
  Future<String> modTool(String tool, {String? code}) async {
    final j = (await _call('POST', '/api/mod/tools/$tool', json: {'code': ?code}))! as Map;
    return j['message'] as String? ?? 'Done.';
  }

  /// A party by its code: what it is and how big (no guest names).
  Future<Map<String, Object?>> modParty(String code) async =>
      ((await _call('GET', '/api/mod/party/${code.toUpperCase()}'))! as Map).cast<String, Object?>();

  /// 'keep', 'remove' or 'block' (remove and take them out of the party).
  Future<void> modDecide(ModReport r, String action) =>
      _call('POST', '/api/mod/decide', json: {'event': r.event, 'photo': r.photo, 'action': action});

  /// A pretend report with [jpeg], to try the whole path (push included).
  Future<void> modTest(List<int> jpeg) => _call('POST', '/api/mod/test', bytes: jpeg);

  /// Forgets [eventId]'s list: the next ask fetches all of it (a block, say).
  void forgetList(String eventId) => _lists.remove(eventId);

  /// Shots said to be taken, gathered for a few seconds per event: a burst
  /// of shots is one request.
  final _saying = <String, List<Map<String, Object>>>{};
  final _sayTimers = <String, Timer>{};

  @override
  Future<void> said(String eventId, String shotId, DateTime takenAt) async {
    (_saying[eventId] ??= []).add({'id': shotId, 'taken': takenAt.millisecondsSinceEpoch});
    if ((_saying[eventId]?.length ?? 0) >= 25) return _say(eventId);
    _sayTimers[eventId] ??= Timer(const Duration(seconds: 4), () => unawaited(_say(eventId)));
  }

  Future<void> _say(String eventId) async {
    _sayTimers.remove(eventId)?.cancel();
    final list = _saying.remove(eventId);
    if (list == null || list.isEmpty) return;
    try {
      await _call('POST', '/api/events/$eventId/taken', json: {'shots': list});
    } catch (_) {
      // (the uploads count them anyway, once they're sent)
    }
  }

  @override
  Future<void> warmUp() async {
    try {
      await _identity;
      await _probe();
      // (a connection open and ready: the create that follows skips its handshake)
      await _client.get(Uri.parse('$base/api/health')).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  /// The event and its guest list in one request (Party Info).
  @override
  Future<(PartyEvent, List<PartyGuest>)> refreshWithGuests(PartyEvent event) async {
    final j = (await _call('GET', '/api/events/${event.id}?guests'))! as Map;
    var e = _event(j);
    if (e.hostName.isEmpty) e = _withHost(e, event.hostName);
    return (e, _guestsOf((j['guestList'] as List?) ?? const []));
  }

  final _live = <String, int>{};

  @override
  int? liveShots(String eventId) => _live[eventId];

  @override
  Future<void> removePhoto(PartyEvent event, PartyPhoto photo) =>
      _call('POST', '/api/events/${event.id}/photos/${photo.id}/remove');

  @override
  Future<void> reportPhoto(PartyEvent event, PartyPhoto photo) =>
      _call('POST', '/api/events/${event.id}/photos/${photo.id}/report');

  final _alerts = <String, int>{};

  @override
  int alertCount(String eventId) => _alerts[eventId] ?? 0;

  @override
  Future<List<PartyAlert>> alerts(PartyEvent event) async {
    final list = (await _call('GET', '/api/events/${event.id}/alerts'))! as List;
    return [
      for (final a in list.cast<Map<String, Object?>>())
        if (a['guestRemoved'] != true)
          PartyAlert(
            reports: (a['reports'] as num?)?.toInt() ?? 1,
            guestRole: a['guestRole'] == 'cohost' ? PartyRole.cohost : PartyRole.guest,
            photo: PartyPhoto(
              id: a['photoId']! as String,
              guestId: a['guestId']! as String,
              guestName: a['guestName']! as String,
              cameraId: '',
              takenAt: DateTime.now(),
              url: '$base${a['url']}',
              thumbUrl: a['thumb'] == null ? null : '$base${a['thumb']}',
              sign: () => _sign('GET', a['url']! as String, const []),
            ),
          ),
    ];
  }

  @override
  Future<void> answerAlert(PartyEvent event, PartyAlert alert, {required bool hide}) async {
    await _call(
      'POST',
      '/api/events/${event.id}/alerts/${alert.photo.id}',
      json: {'action': hide ? 'hide' : 'keep'},
    );
    _alerts[event.id] = ((_alerts[event.id] ?? 1) - 1).clamp(0, 1 << 20);
  }

  @override
  Future<void> block(String guestId) async {
    await _call('POST', '/api/blocks/$guestId', json: {'on': true});
    // (their photos already here go too: the whole list next time)
    _lists.clear();
  }
}

/// A reported photo waiting for the moderator.
class ModReport {
  const ModReport({
    required this.event,
    required this.photo,
    required this.party,
    required this.by,
    required this.reports,
    required this.byHost,
    required this.at,
    required this.state,
    required this.test,
    required this.picture,
    this.code,
    this.tone = '',
    this.due = Duration.zero,
    this.seenBy = '',
    this.byRemoved = false,
    this.takenAt,
    this.camera,
    this.byWaiting = 1,
  });

  final String event;
  final String photo;
  final String party;
  final String? code;
  final String by;
  final int reports;
  final bool byHost;
  final DateTime at;

  /// 'On now', 'Over', 'Deleted by a host', 'Party deleted', 'Test'; [tone]
  /// 'lit', 'dim' or 'test'.
  final String state;
  final String tone;

  /// Time left of the day a report should be dealt with in (negative: overdue).
  final Duration due;
  final String seenBy;
  final bool byRemoved;
  final DateTime? takenAt;
  final String? camera;

  /// How many of the same person's photos are waiting.
  final int byWaiting;
  final bool test;
  final PartyPhoto picture;
}
