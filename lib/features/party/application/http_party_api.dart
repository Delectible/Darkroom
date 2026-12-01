import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as c;

import '../domain/party_event.dart';
import 'party_api.dart';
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
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);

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
      final text = await res.transform(utf8.decoder).join();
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
    } on HttpException {
      throw const PartyApiException("Couldn't reach the Party Roll. Try again.");
    } catch (e) {
      if (e is PartyApiException) rethrow;
      throw const PartyApiException("Couldn't reach the Party Roll. Try again.");
    }
  }

  /// Sends to each address in turn until one connects. Only a failure to
  /// connect (or a connection cut before any answer) moves on: once a
  /// server has answered, its answer stands.
  Future<HttpClientResponse> _send(
    String method,
    String path,
    List<int> body,
    bool isJson,
    Map<String, String>? extra,
  ) async {
    Object? last;
    for (final b in List.of(_bases)) {
      try {
        final req = await _client.openUrl(method, Uri.parse('$b$path'));
        (await _sign(method, path, body)).forEach(req.headers.set);
        extra?.forEach(req.headers.set);
        if (isJson) req.headers.contentType = ContentType.json;
        if (body.isNotEmpty) req.add(body);
        final res = await req.close().timeout(const Duration(seconds: 60));
        if (b != _bases.first) {
          _bases
            ..remove(b)
            ..insert(0, b);
        }
        return res;
      } on SocketException catch (e) {
        last = e;
      } on HandshakeException catch (e) {
        last = e;
      }
      // (not a timeout after sending: the server may have acted on it, and
      // sending it again elsewhere could make a second party)
    }
    throw last ?? const SocketException('no address');
  }

  PartyEvent _event(Object? j) => PartyEvent.fromJson((j! as Map).cast<String, Object?>());

  @override
  Future<PartyEvent> lookup(String code) async => _event(await _call('GET', '/api/codes/$code'));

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
    await _call(
      'PUT',
      '/api/events/${shot.eventId}/photos/${shot.shotId}',
      bytes: bytes,
      extra: {
        'x-dr-sha256': shot.sha256,
        'x-dr-camera': shot.cameraId,
        'x-dr-taken': shot.capturedAt.millisecondsSinceEpoch.toString(),
      },
    );
    // the small copy for the board (made on the phone: the server never
    // processes pictures)
    final thumb = shot.thumbPath;
    if (thumb != null && File(thumb).existsSync()) {
      try {
        await _call(
          'PUT',
          '/api/events/${shot.eventId}/photos/${shot.shotId}/thumb',
          bytes: await File(thumb).readAsBytes(),
        );
      } catch (_) {
        // (the full picture is there: the board uses it)
      }
    }
  }

  @override
  Future<List<PartyPhoto>> photos(PartyEvent event) async {
    final list = (await _call('GET', '/api/events/${event.id}/photos'))! as List;
    final out = <PartyPhoto>[];
    for (final p in list.cast<Map<String, Object?>>()) {
      final path = p['url']! as String;
      out.add(
        PartyPhoto(
          id: p['id']! as String,
          guestId: p['guestId']! as String,
          guestName: p['guestName']! as String,
          cameraId: p['cameraId']! as String,
          takenAt: DateTime.fromMillisecondsSinceEpoch((p['takenAt']! as num).toInt()),
          url: '$base$path',
          thumbUrl: p['thumb'] == null ? null : '$base${p['thumb']}',
          // (fetching a picture is signed too: good for a few minutes, and
          // the list comes again every 15 s)
          headers: await _sign('GET', path, const []),
          mine: p['mine'] == true,
        ),
      );
    }
    return out;
  }

  @override
  Future<void> removePhoto(PartyEvent event, PartyPhoto photo) =>
      _call('POST', '/api/events/${event.id}/photos/${photo.id}/remove');

  @override
  Future<void> reportPhoto(PartyEvent event, PartyPhoto photo) =>
      _call('POST', '/api/events/${event.id}/photos/${photo.id}/report');
}
