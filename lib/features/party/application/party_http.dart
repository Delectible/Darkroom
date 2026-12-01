import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cronet_http/cronet_http.dart';
import 'package:cupertino_http/cupertino_http.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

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

  /// The bytes at [url] (a signed picture).
  static Future<Uint8List> bytes(String url, Map<String, String>? headers) async {
    final res = await client.get(Uri.parse(url), headers: headers).timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', Uri.parse(url));
    return res.bodyBytes;
  }
}

/// A server picture, fetched through [PartyHttp] (NetworkImage would use
/// Dart's own connection, which some networks hold up).
@immutable
class PartyNetworkImage extends ImageProvider<PartyNetworkImage> {
  const PartyNetworkImage(this.url, {this.headers});

  final String url;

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
      final b = await PartyHttp.bytes(key.url, key.headers);
      return await decode(await ImmutableBuffer.fromUint8List(b));
    } catch (_) {
      // (let it be tried again next time it's shown)
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is PartyNetworkImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
