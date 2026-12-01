import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cronet_http/cronet_http.dart';
import 'package:cupertino_http/cupertino_http.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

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
  static Future<Uint8List> bytes(String url, Map<String, String>? headers) async =>
      (await PartyFiles.file(url, headers)).readAsBytes();

  static Future<Uint8List> _fetch(String url, Map<String, String>? headers) async {
    final res = await client.get(Uri.parse(url), headers: headers).timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', Uri.parse(url));
    return res.bodyBytes;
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
    return '${u.path}${u.hasQuery ? '?${u.query}' : ''}';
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

  /// The copy's file, if it's on the phone already.
  static Future<File?> existing(String url) async {
    final f = File('${(await _folder()).path}/${_name(url)}');
    return f.existsSync() ? f : null;
  }

  static String _name(String url) => '${keyOf(url).replaceAll(RegExp('[^A-Za-z0-9]+'), '_')}.jpg';

  /// The picture at [url] as a file on the phone, fetched the first time
  /// (once, however many ask at the same time).
  static Future<File> file(String url, Map<String, String>? headers) async {
    final have = await existing(url);
    if (have != null) return have;
    final key = keyOf(url);
    return _pending[key] ??= () async {
      try {
        final bytes = await PartyHttp._fetch(url, headers);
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
  const PartyNetworkImage(this.url, {this.headers});

  final String url;

  String get _key => PartyFiles.keyOf(url);

  /// The phone's signature (good for a few minutes); not part of the key,
  /// so a fresh signature doesn't load the picture again.
  final Map<String, String>? headers;

  @override
  Future<PartyNetworkImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(PartyNetworkImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(key, decode), scale: 1, debugLabel: url);

  Future<Codec> _load(PartyNetworkImage key, ImageDecoderCallback decode) async {
    try {
      final f = await PartyFiles.file(key.url, key.headers);
      return await decode(await ImmutableBuffer.fromFilePath(f.path));
    } catch (_) {
      // (let it be tried again next time it's shown)
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is PartyNetworkImage && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}
