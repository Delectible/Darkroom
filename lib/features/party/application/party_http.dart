import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cronet_http/cronet_http.dart';
import 'package:cupertino_http/cupertino_http.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../../../core/diagnostics/perf_recorder.dart';

import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/party_event.dart' show PartySigner;

/// Party Roll's connection to the server: the phone's own network stack
/// (Cronet, Chrome's, on Android; URLSession on iPhone) rather than Dart's.
///
/// Why: some managed networks hold up a TLS connection that names
/// darkroomcamera.app in the clear, while the browser, on HTTP/3 with the
/// name encrypted, gets through. The phone's stack connects the way its
/// browser does. Elsewhere (tests, desktop) Dart's own client.
class PartyHttp {
  PartyHttp._();

  static http.Client? _client;

  /// One client for the whole app (requests, pictures, saving).
  static http.Client get client => _client ??= _make();

  /// Replaces the client (tests).
  @visibleForTesting
  static set client(http.Client c) => _client = c;

  static http.Client _make() {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        return CronetClient.fromCronetEngine(
          CronetEngine.build(cacheMode: CacheMode.disabled, enableHttp2: true, enableQuic: true),
          closeEngine: true,
        );
      } catch (_) {
        // (no Cronet on this phone, e.g. without Google Play services)
      }
    }
    if (!kIsWeb && (Platform.isIOS || Platform.isMacOS)) {
      try {
        return CupertinoClient.fromSessionConfiguration(
          URLSessionConfiguration.ephemeralSessionConfiguration(),
        );
      } catch (_) {}
    }
    return IOClient(HttpClient()..connectionTimeout = const Duration(seconds: 8));
  }

  /// The bytes at [url] (a signed picture), from the phone's copy when
  /// there is one.
  static Future<Uint8List> bytes(String url, PartySigner? sign) async =>
      (await PartyFiles.file(url, sign)).readAsBytes();

  /// The server's addresses, the one that answered last first
  /// (HttpPartyApi's list: the same list, reordered there and here).
  static List<String> bases = const [];

  /// Called when another address answered first (saved for next launch).
  static void Function(String base)? onFaster;

  /// A GET of [path] at the address that answered last; if it hasn't
  /// answered in [head] (a held-up address: the owner's phone waited 15 s
  /// on one for every list and photo), at the others too, the first answer
  /// winning and leading from then on. A failure asks the others at once.
  static Future<http.Response> raceGet(
    String path,
    Future<Map<String, String>> Function()? headers, {
    Duration head = const Duration(milliseconds: 1500),
    Duration timeout = const Duration(seconds: 30),
  }) {
    final order = bases.isEmpty ? const <String>[] : List.of(bases);
    if (order.isEmpty) return Future.error(const SocketException('no address'));
    final done = Completer<http.Response>();
    var failed = 0;
    var others = false;
    Timer? soon;
    late void Function() askOthers;
    Future<void> ask(String b) async {
      try {
        final req = http.Request('GET', Uri.parse('$b$path'));
        if (headers != null) req.headers.addAll(await headers());
        final res = await http.Response.fromStream(await client.send(req).timeout(timeout));
        if (done.isCompleted) return;
        soon?.cancel();
        if (b != bases.first) {
          try {
            bases
              ..remove(b)
              ..insert(0, b);
          } catch (_) {
            // (a fixed list: tests)
          }
          onFaster?.call(b);
        }
        done.complete(res);
      } catch (e) {
        failed++;
        if (done.isCompleted) return;
        if (failed == order.length) {
          done.completeError(e);
        } else {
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
    if (order.length > 1) soon = Timer(head, askOthers);
    return done.future;
  }

  /// [url]'s path and query, when it's at one of the server's addresses.
  static String? _pathAtBase(String url) {
    for (final b in bases) {
      if (url.startsWith(b)) return url.substring(b.length);
    }
    return null;
  }

  static Future<Uint8List> _fetch(String url, PartySigner? sign) async {
    final path = _pathAtBase(url);
    final http.Response res;
    if (path != null && bases.length > 1) {
      // (raced like any read: a picture never waits on a held-up address)
      res = await raceGet(path, sign, timeout: const Duration(seconds: 60));
    } else {
      res = await client
          .get(Uri.parse(url), headers: sign == null ? null : await sign())
          .timeout(const Duration(seconds: 60));
    }
    if (res.statusCode != 200) {
      if (res.statusCode == 403 && url.contains('/api/f/')) onTicketRefused?.call(url);
      throw http.ClientException('HTTP ${res.statusCode}', Uri.parse(url));
    }
    return res.bodyBytes;
  }

  /// A photo ticket refused (run out): the party's list is asked for again,
  /// which brings a new one.
  static void Function(String url)? onTicketRefused;
}

/// Pictures fetched ahead, before they're looked at (the Corkboard's party
/// panel: every photo's small copy, and the screen-sized copies of the ones
/// it shows, so the board and the viewer open on them at once). Two at a
/// time, skipping what's on the phone, the oldest asks first.
abstract final class PartyPreload {
  static final _queue = <(String, PartySigner?)>[];
  static final _asked = <String>{};
  static var _running = 0;

  static void files(Iterable<(String, PartySigner?)> pictures) {
    for (final p in pictures) {
      if (_asked.add(PartyFiles.keyOf(p.$1))) _queue.add(p);
    }
    _pump();
  }

  static void _pump() {
    while (_running < 2 && _queue.isNotEmpty) {
      final (url, sign) = _queue.removeAt(0);
      _running++;
      unawaited(
        PartyFiles.file(url, sign)
            .then<void>(
              (_) {},
              onError: (Object _) {
                _asked.remove(PartyFiles.keyOf(url));
              },
            )
            .whenComplete(() {
              _running--;
              _pump();
            }),
      );
    }
  }
}

/// The phone's copies of server pictures: a photo never changes once it's
/// on the Party Roll, so each is fetched once (by its path, whichever
/// address served it) and kept in the app's cache folder, which the phone
/// may clear when it's short of space.
abstract final class PartyFiles {
  static Directory? _dir;
  static final _pending = <String, Future<File>>{};

  /// The same name for a picture at either address: its path and query.
  static String keyOf(String url) {
    final u = Uri.parse(url);
    // (a photo ticket changes every 12 hours; the photo doesn't: kept by its
    // path and size alone)
    final q = u.hasQuery ? u.query.split('&').where((x) => !x.startsWith('t=')).join('&') : '';
    return '${u.path}${q.isEmpty ? '' : '?$q'}';
  }

  static Future<Directory> _folder() async {
    if (_dir != null) return _dir!;
    Directory base;
    try {
      base = await getApplicationCacheDirectory();
    } catch (_) {
      base = Directory.systemTemp; // (tests)
    }
    return _dir = await Directory('${base.path}/party').create(recursive: true);
  }

  /// Lets go of copies not looked at for [age] (an event's photos are on the
  /// server for 30 days after its reveal), and the oldest ones past
  /// [maxBytes] in all. Once a launch, in the background.
  static Future<void> prune({
    Duration age = const Duration(days: 35),
    int maxBytes = 400 * 1024 * 1024,
  }) async {
    try {
      final files = [
        for (final f in (await _folder()).listSync())
          if (f is File) (file: f, at: f.lastModifiedSync(), size: f.lengthSync()),
      ]..sort((a, b) => b.at.compareTo(a.at));
      final now = DateTime.now();
      var total = 0;
      for (final f in files) {
        total += f.size;
        if (now.difference(f.at) > age || total > maxBytes || f.file.path.endsWith('.part')) {
          await f.file.delete();
        }
      }
    } catch (_) {}
  }

  /// The copy's file, if it's on the phone already.
  static Future<File?> existing(String url) async {
    final f = File('${(await _folder()).path}/${_name(url)}');
    if (!f.existsSync()) return null;
    // (looked at: kept by [prune] for another while)
    if (DateTime.now().difference(f.lastModifiedSync()) > const Duration(days: 1)) {
      try {
        f.setLastModifiedSync(DateTime.now());
      } catch (_) {}
    }
    return f;
  }

  static String _name(String url) => '${keyOf(url).replaceAll(RegExp('[^A-Za-z0-9]+'), '_')}.jpg';

  /// The picture at [url] as a file on the phone, fetched the first time
  /// (once, however many ask at the same time).
  static Future<File> file(String url, PartySigner? sign) async {
    final have = await existing(url);
    if (have != null) return have;
    final key = keyOf(url);
    return _pending[key] ??= () async {
      try {
        final bytes = await PartyHttp._fetch(url, sign);
        final f = File('${(await _folder()).path}/${_name(url)}');
        final tmp = File('${f.path}.part');
        await tmp.writeAsBytes(bytes, flush: true);
        return await tmp.rename(f.path);
      } finally {
        _pending.remove(key)?.ignore();
      }
    }();
  }
}

/// A server picture, fetched through [PartyHttp] (NetworkImage would use
/// Dart's own connection, which some networks hold up).
@immutable
class PartyNetworkImage extends ImageProvider<PartyNetworkImage> {
  const PartyNetworkImage(this.url, {this.sign});

  final String url;

  /// The phone's signature (good for a few minutes); not part of the key,
  /// so a fresh signature doesn't load the picture again.
  final PartySigner? sign;

  @override
  Future<PartyNetworkImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(PartyNetworkImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1, debugLabel: url);

  Future<Codec> _load(PartyNetworkImage key, ImageDecoderCallback decode) async {
    try {
      // (timed into the Performance Report: where a slow photo's wait goes)
      final t = Stopwatch()..start();
      final f = await PartyFiles.file(key.url, key.sign);
      final got = t.elapsedMilliseconds;
      final c = await decode(await ImmutableBuffer.fromFilePath(f.path));
      PerfRecorder.event(
        'party photo${key.url.contains('thumb') ? ' (small)' : ''}: file $got ms, decoded ${t.elapsedMilliseconds} ms',
      );
      return c;
    } catch (_) {
      // (let it be tried again next time it's shown)
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  // (by the whole address: a new ticket is a fresh try after a refused one;
  // the file itself still comes from the phone's copy)
  @override
  bool operator ==(Object other) => other is PartyNetworkImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
