import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// HapticFeedback behind Settings > Haptics: the same calls, silent when
/// turned off. Plus Darkroom's own patterns ([play]): named moments
/// ("shutter.slr", "dial.end"...) played on the phone's haptics engine
/// (Core Haptics on iPhone, vibration primitives on Android), from
/// `assets/haptics/moments.json` ([HapticMoments]; Debug > Haptics Lab).
class Haptics {
  const Haptics._();

  static bool enabled = true;

  static Future<void> lightImpact() => enabled ? HapticFeedback.lightImpact() : Future.value();
  static Future<void> mediumImpact() => enabled ? HapticFeedback.mediumImpact() : Future.value();
  static Future<void> heavyImpact() => enabled ? HapticFeedback.heavyImpact() : Future.value();
  static Future<void> selectionClick() => enabled ? HapticFeedback.selectionClick() : Future.value();
  static Future<void> vibrate() => enabled ? HapticFeedback.vibrate() : Future.value();

  static const _channel = MethodChannel('darkroom/haptics');

  /// The moments in use (the app's own, or the Lab's from GitHub).
  static HapticMoments moments = HapticMoments.empty;

  /// What plays them: "core haptics", "primitives", "waveform", "basic" or
  /// "none" (then each moment's preset plays instead).
  static String engine = 'none';

  static Future<void>? _ready;

  /// Loads the app's moments and hands them to the phone (once; [play]
  /// waits for it).
  static Future<void> init() => _ready ??= () async {
    try {
      final caps = await _channel.invokeMapMethod<String, Object?>('caps');
      engine = '${caps?['kind'] ?? 'none'}';
    } catch (_) {
      engine = 'none';
    }
    try {
      await use(HapticMoments.parse(await rootBundle.loadString(HapticMoments.asset)));
    } catch (e) {
      debugPrint('Haptics: $e');
    }
  }();

  /// Makes [m] the moments in use, on the phone too.
  static Future<void> use(HapticMoments m) async {
    moments = m;
    if (engine == 'none') return;
    try {
      await _channel.invokeMethod<Object?>('define', {
        for (final x in m.all) x.name: {'events': x.wire, 'android': x.androidWire},
      });
    } catch (_) {}
  }

  /// Starts the haptics engine ahead of time (the camera screen), so the
  /// first shutter isn't late.
  static Future<void> warm() async {
    await init();
    if (engine == 'none') return;
    try {
      await _channel.invokeMethod<void>('warm');
    } catch (_) {}
  }

  /// Plays the moment [name], its strength times [scale] (lighter ticks
  /// when a dial spins fast). Unknown names do nothing.
  static Future<void> play(String name, {double scale = 1}) async {
    if (!enabled) return;
    if (_ready == null) unawaited(init());
    await _ready;
    final m = moments[name];
    if (m == null) return;
    if (engine == 'none') return preset(m.preset);
    try {
      await _channel.invokeMethod<Object?>('play', {'n': name, 's': scale});
    } catch (_) {
      await preset(m.preset);
    }
  }

  /// One of the old presets by name ("light", "medium", "heavy",
  /// "selection"), as moments fall back to.
  static Future<void> preset(String name) => switch (name) {
    'light' => lightImpact(),
    'medium' => mediumImpact(),
    'heavy' => heavyImpact(),
    'none' => Future.value(),
    _ => selectionClick(),
  };
}

/// One beat of a moment, [at] ms from its start: a tap (a single knock) or,
/// with [ms], a hum held that long, going from [intensity] to [to].
/// Strengths and [sharpness] are 0-1 (sharp: a crisp click; soft: a thud).
@immutable
class HapticBeat {
  const HapticBeat(this.at, this.intensity, this.sharpness, {this.ms = 0, this.to});

  final int at;
  final double intensity;
  final double sharpness;
  final int ms;
  final double? to;

  bool get isTap => ms <= 0;
}

/// An Android vibration primitive ("click", "tick", "low_tick", "thud",
/// "spin", "quick_rise", "slow_rise", "quick_fall") at [at] ms.
@immutable
class HapticPrimitive {
  const HapticPrimitive(this.name, this.scale, this.at);

  final String name;
  final double scale;
  final int at;

  static const names = ['click', 'tick', 'low_tick', 'thud', 'spin', 'quick_rise', 'slow_rise', 'quick_fall'];
}

/// A named haptic moment: its [beats] (both phones), optionally its own
/// Android primitives (else worked out from the beats, [android]), and the
/// old [preset] for phones without a haptics engine.
@immutable
class HapticMoment {
  const HapticMoment(this.name, this.about, this.beats, {this.preset = 'selection', this.given});

  final String name;
  final String about;
  final List<HapticBeat> beats;
  final String preset;

  /// Android primitives written in the file, if any.
  final List<HapticPrimitive>? given;

  /// The group it's listed under in the Lab ("shutter" for "shutter.slr").
  String get group => name.split('.').first;

  /// How long it lasts, in ms.
  int get length => [for (final b in beats) b.at + b.ms, 0].reduce((a, b) => a > b ? a : b);

  /// Android's primitives: given, or from the beats (sharp taps click,
  /// softer ones tick, soft ones thud; rising hums rise, falling ones fall,
  /// steady ones are a run of low ticks).
  List<HapticPrimitive> get android {
    if (given case final g?) return g;
    final out = <HapticPrimitive>[];
    for (final b in beats) {
      final to = b.to ?? b.intensity;
      if (b.isTap) {
        final p = b.sharpness >= 0.65
            ? 'click'
            : b.sharpness >= 0.35
            ? 'tick'
            : 'thud';
        out.add(HapticPrimitive(p, b.intensity, b.at));
      } else if (to > b.intensity + 0.05) {
        out.add(HapticPrimitive(b.ms >= 250 ? 'slow_rise' : 'quick_rise', to, b.at));
      } else if (to < b.intensity - 0.05) {
        out.add(HapticPrimitive('quick_fall', b.intensity, b.at));
      } else {
        for (var t = b.at; t < b.at + b.ms; t += 35) {
          out.add(HapticPrimitive('low_tick', b.intensity, t));
        }
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// As sent to the phone: [at, intensity, sharpness, ms, to or -1].
  List<List<double>> get wire => [
    for (final b in beats) [b.at.toDouble(), b.intensity, b.sharpness, b.ms.toDouble(), b.to ?? -1],
  ];

  List<List<Object>> get androidWire => [
    for (final p in android) [p.name, p.scale, p.at],
  ];
}

/// Every moment, from `assets/haptics/moments.json` (built in) or the same
/// file on the `speed-plan` branch (the Lab, to tune without a build).
///
/// The file: {"about", "moments": {"shutter.slr": {"about", "preset":
/// "medium", "beats": [{"t": 0, "tap": 1, "sharp": 0.9}, {"t": 30, "hum":
/// 0.4, "sharp": 0.2, "ms": 300, "to": 0.8}], "android": [{"p": "click",
/// "s": 1, "t": 0}]}}}. "android" is optional.
class HapticMoments {
  HapticMoments(this.all, {this.about = '', this.fromGitHub = false, this.problems = const []});

  static final empty = HapticMoments(const []);

  static const asset = 'assets/haptics/moments.json';
  static const _api = 'https://api.github.com/repos/delectible/darkroom/contents/$asset?ref=speed-plan';

  final List<HapticMoment> all;
  final String about;
  final bool fromGitHub;

  /// Lines that couldn't be used.
  final List<String> problems;

  HapticMoment? operator [](String name) {
    for (final m in all) {
      if (m.name == name) return m;
    }
    return null;
  }

  /// The `speed-plan` branch's file, else null (no connection, no file).
  static Future<HapticMoments?> fromRepository() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse('$_api&t=${DateTime.now().millisecondsSinceEpoch}'));
      req.headers.set('Accept', 'application/vnd.github.raw+json');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return parse(body, fromGitHub: true);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static HapticMoments parse(String text, {bool fromGitHub = false}) {
    final raw = jsonDecode(text);
    if (raw is! Map || raw['moments'] is! Map) throw 'no moments';
    double num01(Object? v, [double or = 0]) => v is num ? v.toDouble().clamp(0, 1) : or;
    int ms(Object? v) => v is num ? v.round().clamp(0, 10000) : 0;
    final problems = <String>[];
    final out = <HapticMoment>[];
    for (final MapEntry(key: name, value: m) in (raw['moments'] as Map).entries) {
      if (m is! Map || m['beats'] is! List) {
        problems.add('$name: no beats');
        continue;
      }
      final beats = <HapticBeat>[];
      for (final b in m['beats'] as List) {
        if (b is! Map) continue;
        if (b['tap'] != null) {
          beats.add(HapticBeat(ms(b['t']), num01(b['tap']), num01(b['sharp'], 0.5)));
        } else if (b['hum'] != null && ms(b['ms']) > 0) {
          beats.add(
            HapticBeat(
              ms(b['t']),
              num01(b['hum']),
              num01(b['sharp'], 0.5),
              ms: ms(b['ms']),
              to: b['to'] == null ? null : num01(b['to']),
            ),
          );
        } else {
          problems.add('$name: a beat without "tap" or "hum" and "ms"');
        }
      }
      List<HapticPrimitive>? android;
      if (m['android'] is List) {
        android = [];
        for (final p in m['android'] as List) {
          if (p is Map && HapticPrimitive.names.contains(p['p'])) {
            android.add(HapticPrimitive(p['p'] as String, num01(p['s'], 1), ms(p['t'])));
          } else {
            problems.add('$name: Android primitive ${jsonEncode(p)}');
          }
        }
      }
      out.add(
        HapticMoment(
          '$name',
          '${m['about'] ?? ''}',
          beats,
          preset: '${m['preset'] ?? 'selection'}',
          given: android,
        ),
      );
    }
    return HapticMoments(out, about: '${raw['about'] ?? ''}', fromGitHub: fromGitHub, problems: problems);
  }
}
