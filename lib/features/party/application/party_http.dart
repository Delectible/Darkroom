import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cronet_http/cronet_http.dart';
import 'package:cupertino_http/cupertino_http.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../../../core/diagnostics/net_log.dart';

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
        final c = CronetClient.fromCronetEngine(
          CronetEngine.build(
            cacheMode: CacheMode.disabled,
            enableHttp2: true,
            enableQuic: true,
            // (lists come compressed: Brotli is smaller than gzip for JSON)
            enableBrotli: true,
          ),
          closeEngine: true,
        );
        NetLog.client = "Cronet (Chrome's network stack: HTTP/2, HTTP/3, Brotli)";
        return c;
      } catch (_) {
        // (no Cronet on this phone, e.g. without Google Play services)
      }
    }
    if (!kIsWeb && (Platform.isIOS || Platform.isMacOS)) {
      try {
        final c = CupertinoClient.fromSessionConfiguration(
          URLSessionConfiguration.ephemeralSessionConfiguration(),
          // (the Network Report: HTTP/2 or HTTP/3, a connection already open)
          onMetrics: (request, task, metrics) {
            final t = NetTry.of(request);
            final x = metrics.transactionMetrics.lastOrNull;
            if (t == null || x == null) return;
            t.protocol = x.networkProtocolName ?? t.protocol;
            t.reused = x.reusedConnection;
          },
        );
        NetLog.client = "URLSession (the iPhone's network stack, ephemeral)";
        return c;
      } catch (_) {}
    }
    NetLog.client = "Dart's HttpClient";
    return IOClient(HttpClient()..connectionTimeout = const Duration(seconds: 8));
  }

  /// The protocol the answer came over, when the stack says (Cronet).
  static String? protocolOf(http.StreamedResponse r) =>
      r is CronetStreamedResponse ? r.negotiatedProtocol : null;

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
    String? why,
  }) {
    final order = bases.isEmpty ? const <String>[] : List.of(bases);
    if (order.isEmpty) return Future.error(const SocketException('no address'));
    final call = NetLog.start('GET', path, why: why);
    final done = Completer<http.Response>();
    var failed = 0;
    var others = false;
    Timer? soon;
    late void Function() askOthers;
    Future<void> ask(String b) async {
      final t = call.ask(b);
      try {
        final req = http.Request('GET', Uri.parse('$b$path'));
        if (headers != null) req.headers.addAll(await headers());
        t.link(req);
        final streamed = await client.send(req).timeout(timeout);
        t.headers(streamed, protocol: protocolOf(streamed));
        if (done.isCompleted) {
          // (another address answered first: this body isn't downloaded)
          t.lost = true;
          unawaited(streamed.stream.listen(null).cancel());
          return;
        }
        final res = await t.receive(streamed, timeout: timeout);
        if (done.isCompleted) {
          t.lost = true;
          return;
        }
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
        call.answered(t);
        done.complete(res);
      } catch (e) {
        t.failed(e);
        failed++;
        if (done.isCompleted) return;
        if (failed == order.length) {
          call.failed(e);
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

  static Future<Uint8List> _fetch(String url, PartySigner? sign, String? why) async {
    final path = _pathAtBase(url);
    final http.Response res;
    if (path != null && bases.length > 1) {
      // (raced like any read: a picture never waits on a held-up address)
      res = await raceGet(path, sign, timeout: const Duration(seconds: 60), why: why);
    } else {
      final u = Uri.parse(url);
      final call = NetLog.start('GET', u.hasQuery ? '${u.path}?${u.query}' : u.path, why: why);
      final t = call.ask('${u.scheme}://${u.authority}');
      try {
        final req = http.Request('GET', u);
        if (sign != null) req.headers.addAll(await sign());
        t.link(req);
        final streamed = await client.send(req).timeout(const Duration(seconds: 60));
        t.headers(streamed, protocol: protocolOf(streamed));
        res = await t.receive(streamed, timeout: const Duration(seconds: 60));
        call.answered(t);
      } catch (e) {
        t.failed(e);
        call.failed(e);
        rethrow;
      }
    }
    if (res.statusCode != 200) {
      if (res.statusCode == 403 && url.contains('/api/f/')) {
        NetLog.ticketsRefused++;
        NetLog.note('photo ticket refused (run out): the list is asked again for a new one');
        onTicketRefused?.call(url);
      }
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
    NetLog.preloadWaiting = () => _queue.length + _running;
    for (final p in pictures) {
      if (_asked.add(PartyFiles.keyOf(p.$1))) {
        _queue.add(p);
        NetLog.preloadAsked++;
      }
    }
    _pump();
  }

  static void _pump() {
    while (_running < 2 && _queue.isNotEmpty) {
      final (url, sign) = _queue.removeAt(0);
      _running++;
      unawaited(
        PartyFiles.file(url, sign, why: 'ahead')
            .then<void>(
              (_) => NetLog.preloadDone++,
              onError: (Object _) {
                NetLog.preloadFailed++;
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
  static Future<File> file(String url, PartySigner? sign, {String? why}) async {
    final have = await existing(url);
    if (have != null) {
      NetLog.pictureFile(fromPhone: true);
      return have;
    }
    final key = keyOf(url);
    return _pending[key] ??= () async {
      try {
        final Uint8List bytes;
        try {
          bytes = await PartyHttp._fetch(url, sign, why);
        } catch (_) {
          NetLog.picFailed++;
          rethrow;
        }
        NetLog.pictureFile(fromPhone: false, bytes: bytes.length);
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
      // (timed into the Network Report: where a slow photo's wait goes)
      final t = Stopwatch()..start();
      final had = await PartyFiles.existing(key.url);
      if (had != null) NetLog.pictureFile(fromPhone: true);
      final f = had ?? await PartyFiles.file(key.url, key.sign, why: 'shown');
      final got = t.elapsedMilliseconds;
      final c = await decode(await ImmutableBuffer.fromFilePath(f.path));
      NetLog.pictureShown(
        key.url.contains('thumb')
            ? 'small'
            : RegExp(r'[?&]v(&|$)').hasMatch(key.url)
            ? 'screen'
            : 'full',
        fileMs: got,
        ms: t.elapsedMilliseconds,
        fetched: had == null,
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
