import 'dart:async';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../device/white_balance.dart';
import '../processing/fe2/fe2_engine.dart';
import '../processing/fe2/fe2_look.dart';
import '../processing/fe2/fe2_math.dart';
import '../processing/fe2/fe2_pack.dart';
import '../processing/fe2/fe2_photo.dart';

/// Which Film Engine 2 look the viewfinder shows: the pack's stock, the
/// Colour filter glass (null: none) and the light.
@immutable
class Fe2ViewKey {
  const Fe2ViewKey(this.stock, this.glass, this.light);

  final String stock;
  final String? glass;
  final String light;

  /// The key for a camera, or null when its photos don't go through Film
  /// Engine 2 (digital, video, the engine off).
  static Fe2ViewKey? of(String cameraId, String? glass, String light) {
    if (Fe2Engine.mode == Fe2Mode.off) return null;
    final s = Fe2App.stockFor(cameraId);
    return s == null ? null : Fe2ViewKey(s, glass, light);
  }

  @override
  bool operator ==(Object other) =>
      other is Fe2ViewKey && other.stock == stock && other.glass == glass && other.light == light;

  @override
  int get hashCode => Object.hash(stock, glass, light);

  @override
  String toString() => '$stock, ${glass ?? 'no glass'}, ${Fe2Light.name(light)} ($light)';
}

/// The viewfinder's Film Engine 2 LUTs (Fe2Look, built in an isolate, about
/// 0.1-0.4 s), the last few kept. Each caller gets its own handle
/// (ui.Image.clone) and disposes it when it's done.
class Fe2ViewLuts {
  Fe2ViewLuts._();

  static const keep = 8;
  static final _cache = <Fe2ViewKey, Future<ui.Image>>{};

  /// The last build, for Debug > Film Engine 2.
  static String? last;

  static Future<ui.Image> get(Fe2ViewKey key) async {
    var f = _cache.remove(key);
    f ??= _build(key);
    _cache[key] = f;
    while (_cache.length > keep) {
      final old = _cache.remove(_cache.keys.first)!;
      unawaited(old.then((i) => i.dispose(), onError: (Object _) {}));
    }
    try {
      return (await f).clone();
    } catch (_) {
      if (identical(_cache[key], f)) _cache.remove(key)?.ignore();
      rethrow;
    }
  }

  static Future<ui.Image> _build(Fe2ViewKey key) async {
    final t = Stopwatch()..start();
    final json = await Fe2Engine.packJson();
    final px = await Isolate.run(
      () => Fe2Look.strip(Fe2Pack.parse(json), key.stock, glass: key.glass, light: key.light),
      debugName: 'fe2-look',
    );
    const n = Fe2Look.size;
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, n * n, n, ui.PixelFormat.rgba8888, c.complete);
    final img = await c.future;
    last = '$key: ${t.elapsedMilliseconds} ms';
    return img;
  }
}

/// The light for the viewfinder: the phone's white balance, read every
/// [every] while a Film Engine 2 viewfinder shows (the shot itself reads it
/// again at the shutter). Kept in steps ([step] mired, with a margin
/// before it moves) so the LUT is only rebuilt when the light really
/// changes.
class Fe2LiveLight {
  Fe2LiveLight._();

  static final light = ValueNotifier<String>('day');
  static const every = Duration(seconds: 2);
  static const step = 15.0, margin = 10.0;
  static const duvStep = 0.002;

  static int _users = 0;
  static Timer? _timer;
  static (double, double)? _now;

  static void hold() {
    if (_users++ > 0) return;
    unawaited(_read());
    _timer = Timer.periodic(every, (_) => unawaited(_read()));
  }

  static void release() {
    if (--_users > 0) return;
    _users = 0;
    _timer?.cancel();
    _timer = null;
  }

  static Future<void> _read() async {
    try {
      final r = await WhiteBalance.read().timeout(const Duration(milliseconds: 500));
      if (r == null) return;
      final v = next(_now, r.$1, r.$2);
      if (v == null) return;
      _now = (v.$1, v.$2);
      light.value = v.$3;
    } catch (_) {
      // no reading: keep the last light
    }
  }

  /// The new (mired, Duv, light) for a reading, or null to keep [now]
  /// (the current mired and Duv).
  @visibleForTesting
  static (double, double, String)? next((double, double)? now, double kelvin, double duv) {
    final m = 1e6 / kelvin.clamp(1500.0, 12000.0);
    final d = (duv / duvStep).round() * duvStep;
    if (now != null && (m - now.$1).abs() < step / 2 + margin && (d - now.$2).abs() < 2 * duvStep - 1e-9) {
      return null;
    }
    final q = (m / step).round() * step;
    return (q, d, Fe2Light.measured(1e6 / q, d));
  }
}
