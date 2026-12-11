import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/sfx.dart';

/// Haptics behind Settings > Haptics, silent when turned off.
///
/// The app asks for cues ([cue]): named events ("shutter.film",
/// "dial.zoom"...) that the haptics profile (`assets/haptics/profile.json`,
/// [HapticProfile]; docs/HAPTICS.md) maps to a moment: one of Darkroom's own
/// patterns, played on the phone's haptics engine (Core Haptics on iPhone,
/// vibration primitives on Android), one of the old presets ("light",
/// "medium", "heavy", "selection"), or nothing. A cue that comes with a
/// sound waits for the sound to really start, so the two land together
/// however long the sound takes. Debug > Haptics Lab plays them all and
/// loads the profile from the `speed-plan` branch, to tune without a build.
class Haptics {
  const Haptics._();

  static bool enabled = true;

  static Future<void> lightImpact() => enabled ? HapticFeedback.lightImpact() : Future.value();
  static Future<void> mediumImpact() => enabled ? HapticFeedback.mediumImpact() : Future.value();
  static Future<void> heavyImpact() => enabled ? HapticFeedback.heavyImpact() : Future.value();
  static Future<void> selectionClick() => enabled ? HapticFeedback.selectionClick() : Future.value();
  static Future<void> vibrate() => enabled ? HapticFeedback.vibrate() : Future.value();

  static const _channel = MethodChannel('darkroom/haptics');

  /// The profile in use (the app's own, or the Lab's from GitHub).
  static HapticProfile profile = HapticProfile.empty;

  /// What plays the moments: "core haptics", "primitives", "waveform",
  /// "basic" or "none" (then each moment's preset plays instead).
  static String engine = 'none';

  /// "ios" or "android": which of a profile's per-phone values apply.
  static String get platform => defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  /// The Lab's sync slider: overrides the profile's sync while set (ms).
  static int? syncOverride;

  static const _keptKey = 'haptics.profile';
  static Future<void>? _ready;

  /// Loads the profile and hands its moments to the phone (once; [play] and
  /// [cue] wait for it). A profile kept by the Lab wins over the app's.
  static Future<void> init() => _ready ??= () async {
    try {
      final caps = await _channel.invokeMapMethod<String, Object?>('caps');
      engine = '${caps?['kind'] ?? 'none'}';
    } catch (_) {
      engine = 'none';
    }
    try {
      final own = HapticProfile.parse(await rootBundle.loadString(HapticProfile.asset));
      builtIn = own;
      HapticProfile? kept;
      try {
        final text = (await SharedPreferences.getInstance()).getString(_keptKey);
        if (text != null) kept = own.under(HapticProfile.parse(text, fromGitHub: true));
      } catch (_) {}
      await use(kept ?? own);
    } catch (e) {
      debugPrint('Haptics: $e');
    }
  }();

  /// The app's own profile (once [init] has run).
  static HapticProfile builtIn = HapticProfile.empty;

  /// Keeps [text] (a profile from GitHub) in use after a restart, on this
  /// phone; null goes back to the app's own.
  static Future<void> keep(String? text) async {
    final prefs = await SharedPreferences.getInstance();
    if (text == null) {
      await prefs.remove(_keptKey);
    } else {
      await prefs.setString(_keptKey, text);
    }
  }

  /// Whether a Lab profile is kept.
  static Future<bool> get kept async {
    try {
      return (await SharedPreferences.getInstance()).containsKey(_keptKey);
    } catch (_) {
      return false;
    }
  }

  /// Makes [p] the profile in use, on the phone too.
  static Future<void> use(HapticProfile p) async {
    profile = p;
    if (engine == 'none') return;
    try {
      await _channel.invokeMethod<Object?>('define', {
        for (final x in p.moments.values) x.name: {'events': x.wireFor(platform), 'android': x.androidWire},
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

  /// Plays the moment [name] (or a preset by name), its strength times
  /// [scale]. Unknown names do nothing.
  static Future<void> play(String name, {double scale = 1}) async {
    if (!enabled) return;
    if (HapticProfile.presets.contains(name)) return preset(name);
    if (_ready == null) unawaited(init());
    await _ready;
    final m = profile.moments[name];
    if (m == null) return;
    if (engine == 'none') return preset(m.preset);
    try {
      await _channel.invokeMethod<Object?>('play', {'n': name, 's': scale});
    } catch (_) {
      await preset(m.preset);
    }
  }

  /// One of the old presets by name ("light", "medium", "heavy",
  /// "selection").
  static Future<void> preset(String name) => switch (name) {
    'light' => lightImpact(),
    'medium' => mediumImpact(),
    'heavy' => heavyImpact(),
    'selection' => selectionClick(),
    _ => Future.value(),
  };

  static final _lastFired = <String, int>{};
  static final _clock = Stopwatch()..start();

  /// The event [name] happened: plays its [sound], if any, and the moment
  /// the profile gives it, lined up with the sound (see [HapticProfile.sync]).
  /// [variant] (a camera id...) picks a more specific cue when the profile
  /// has one ("shutter.film.velvia50" before "shutter.film"). [scale] makes
  /// it lighter or stronger (a dial spun fast).
  static void cue(String name, {Sfx? sound, String? variant, double scale = 1}) {
    if (_ready == null) unawaited(init());
    final c = profile.cue(name, variant: variant);
    final moment = enabled ? c?.momentFor(platform) : null;
    if (moment == null) {
      sound?.play();
      return;
    }
    // (never closer together than the cue's gap: a fast dial stays ticks,
    // not a buzz)
    final now = _clock.elapsedMilliseconds;
    final key = c!.name;
    if (c.gap > 0 && now - (_lastFired[key] ?? -1 << 30) < c.gap) {
      sound?.play();
      return;
    }
    _lastFired[key] = now;
    final s = scale * c.scale;
    final delay = c.delayFor(platform);
    if (sound == null || !c.sync) {
      sound?.play();
      _after(delay, moment, s);
      return;
    }
    var done = false;
    void go(bool audible) {
      if (done) return;
      done = true;
      _after(delay + (audible ? (syncOverride ?? profile.syncFor(platform)) : 0), moment, s);
    }

    // (Sfx.play always answers: started, or won't be heard; a first play
    // waits for the sound to load, and the haptic with it)
    sound.play(started: go);
  }

  static void _after(int ms, String moment, double scale) {
    if (ms <= 0) {
      unawaited(play(moment, scale: scale));
    } else {
      Timer(Duration(milliseconds: ms), () => unawaited(play(moment, scale: scale)));
    }
  }
}

/// A value that may differ per phone: a plain value, or {"ios": ..,
/// "android": ..} (a missing one falls back to "default", else none).
Object? _perPhone(Object? v, String platform) =>
    v is Map ? (v.containsKey(platform) ? v[platform] : v['default']) : v;

/// One beat of a moment, [at] ms from its start: a tap (a single knock) or,
/// with [ms], a hum held that long, going from [intensity] to [to] and from
/// [sharpness] to [sharpTo]. Strengths and sharpness are 0-1 (sharp: a
/// crisp click; soft: a thud).
@immutable
class HapticBeat {
  const HapticBeat(this.at, this.intensity, this.sharpness, {this.ms = 0, this.to, this.sharpTo});

  final int at;
  final double intensity;
  final double sharpness;
  final int ms;
  final double? to;
  final double? sharpTo;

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

/// A named haptic pattern: its [beats], optionally its own iPhone beats and
/// Android primitives (else worked out from the beats, [android]), and the
/// old [preset] for phones without a haptics engine.
@immutable
class HapticMoment {
  const HapticMoment(
    this.name,
    this.about,
    this.beats, {
    this.preset = 'selection',
    this.given,
    this.iosBeats,
  });

  final String name;
  final String about;
  final List<HapticBeat> beats;
  final String preset;

  /// Android primitives written in the file, if any.
  final List<HapticPrimitive>? given;

  /// iPhone-only beats written in the file, if any.
  final List<HapticBeat>? iosBeats;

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

  /// As sent to the phone: [at, intensity, sharpness, ms, to or -1,
  /// sharpTo or -1].
  List<List<double>> wireFor(String platform) => [
    for (final b in (platform == 'ios' ? iosBeats : null) ?? beats)
      [b.at.toDouble(), b.intensity, b.sharpness, b.ms.toDouble(), b.to ?? -1, b.sharpTo ?? -1],
  ];

  List<List<double>> get wire => wireFor('android');

  List<List<Object>> get androidWire => [
    for (final p in android) [p.name, p.scale, p.at],
  ];
}

/// An event in the app and what it plays: a [moment] per phone (a moment's
/// name, a preset, or null for nothing), [delay] ms after the event (or
/// after its sound starts), [scale] on its strength, never twice within
/// [gap] ms; [sync] false plays it at the event even when it has a sound.
/// [sound] (a file in assets/sfx, informational) is what the app plays
/// with it, for the Lab.
@immutable
class HapticCue {
  const HapticCue(
    this.name, {
    this.about = '',
    this.moment,
    this.delay,
    this.scale = 1,
    this.gap = 0,
    this.sync = true,
    this.sound,
  });

  final String name;
  final String about;
  final Object? moment;
  final Object? delay;
  final double scale;
  final int gap;
  final bool sync;
  final String? sound;

  String? momentFor(String platform) {
    final m = _perPhone(moment, platform);
    return m is String && m.isNotEmpty && m != 'none' ? m : null;
  }

  int delayFor(String platform) {
    final d = _perPhone(delay, platform);
    return d is num ? d.round() : 0;
  }

  String get group => name.split('.').first;
}

/// The haptics profile: every moment (pattern) and cue (event), plus how
/// long after a sound starts its haptic should land ([sync], per phone:
/// sounds come out of the speaker a little after they start).
///
/// `assets/haptics/profile.json` (built in) or the same file on the
/// `speed-plan` branch (the Lab; what it lacks comes from the app's). The
/// format is in docs/HAPTICS.md.
class HapticProfile {
  HapticProfile({
    this.moments = const {},
    this.cues = const {},
    this.sync,
    this.about = '',
    this.fromGitHub = false,
    this.problems = const [],
  });

  static final empty = HapticProfile();

  static const asset = 'assets/haptics/profile.json';
  static const _api = 'https://api.github.com/repos/delectible/darkroom/contents/$asset?ref=speed-plan';

  /// Moment names that play the old presets.
  static const presets = ['light', 'medium', 'heavy', 'selection'];

  final Map<String, HapticMoment> moments;
  final Map<String, HapticCue> cues;
  final Object? sync;
  final String about;
  final bool fromGitHub;

  /// Lines that couldn't be used.
  final List<String> problems;

  int syncFor(String platform) {
    final s = _perPhone(sync, platform);
    return s is num ? s.round() : 0;
  }

  /// The cue for [name]: "[name].[variant]" if there is one, else [name].
  HapticCue? cue(String name, {String? variant}) =>
      (variant == null ? null : cues['$name.$variant']) ?? cues[name];

  /// [over] laid on this one: its moments and cues win, the rest stay.
  HapticProfile under(HapticProfile over) => HapticProfile(
    moments: {...moments, ...over.moments},
    cues: {...cues, ...over.cues},
    sync: over.sync ?? sync,
    about: over.about,
    fromGitHub: over.fromGitHub,
    problems: over.problems,
  );

  /// The `speed-plan` branch's file as text, else null (no connection, no
  /// file).
  static Future<String?> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse('$_api&t=${DateTime.now().millisecondsSinceEpoch}'));
      req.headers.set('Accept', 'application/vnd.github.raw+json');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
      return res.statusCode == 200 ? body : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static HapticProfile parse(String text, {bool fromGitHub = false}) {
    final raw = jsonDecode(text);
    if (raw is! Map) throw 'not a profile';
    double num01(Object? v, [double or = 0]) => v is num ? v.toDouble().clamp(0, 1) : or;
    int ms(Object? v) => v is num ? v.round().clamp(0, 10000) : 0;
    final problems = <String>[];

    List<HapticBeat> beatsOf(String name, List<Object?> list) {
      final beats = <HapticBeat>[];
      for (final b in list) {
        if (b is! Map) continue;
        HapticBeat? one(int at, double fade) {
          if (b['tap'] != null) {
            return HapticBeat(at, num01(b['tap']) * fade, num01(b['sharp'], 0.5));
          }
          if (b['hum'] != null && ms(b['ms']) > 0) {
            return HapticBeat(
              at,
              num01(b['hum']) * fade,
              num01(b['sharp'], 0.5),
              ms: ms(b['ms']),
              to: b['to'] == null ? null : num01(b['to']) * fade,
              sharpTo: b['sharpTo'] == null ? null : num01(b['sharpTo']),
            );
          }
          return null;
        }

        // "repeat": n, "every": ms, "fadeTo": 0-1 (the last one's strength,
        // relative to the first)
        final n = (b['repeat'] is num ? (b['repeat'] as num).round() : 1).clamp(1, 100);
        final every = ms(b['every']);
        final fadeTo = b['fadeTo'] is num ? (b['fadeTo'] as num).toDouble().clamp(0.0, 2.0) : 1.0;
        for (var i = 0; i < n; i++) {
          final x = one(ms(b['t']) + i * every, n == 1 ? 1 : 1 + (fadeTo - 1) * i / (n - 1));
          if (x == null) {
            problems.add('$name: a beat without "tap" or "hum" and "ms"');
            break;
          }
          beats.add(x);
        }
      }
      return beats;
    }

    final moments = <String, HapticMoment>{};
    if (raw['moments'] case final Map<Object?, Object?> all) {
      for (final MapEntry(key: name, value: m) in all.entries) {
        if (m is! Map || m['beats'] is! List) {
          problems.add('$name: no beats');
          continue;
        }
        List<HapticPrimitive>? android;
        if (m['android'] is List) {
          android = [];
          for (final p in m['android'] as List) {
            if (p is Map && HapticPrimitive.names.contains(p['p'])) {
              final n = (p['repeat'] is num ? (p['repeat'] as num).round() : 1).clamp(1, 100);
              for (var i = 0; i < n; i++) {
                android.add(
                  HapticPrimitive(p['p'] as String, num01(p['s'], 1), ms(p['t']) + i * ms(p['every'])),
                );
              }
            } else {
              problems.add('$name: Android primitive ${jsonEncode(p)}');
            }
          }
        }
        moments['$name'] = HapticMoment(
          '$name',
          '${m['about'] ?? ''}',
          beatsOf('$name', m['beats'] as List),
          preset: '${m['preset'] ?? 'selection'}',
          given: android,
          iosBeats: m['ios'] is List ? beatsOf('$name (ios)', m['ios'] as List) : null,
        );
      }
    }

    final cues = <String, HapticCue>{};
    if (raw['cues'] case final Map<Object?, Object?> all) {
      for (final MapEntry(key: name, value: c) in all.entries) {
        if (c is! Map) {
          problems.add('$name: not a cue');
          continue;
        }
        cues['$name'] = HapticCue(
          '$name',
          about: '${c['about'] ?? ''}',
          moment: c['moment'],
          delay: c['delay'],
          scale: c['scale'] is num ? (c['scale'] as num).toDouble().clamp(0, 2) : 1,
          gap: ms(c['gap']),
          sync: c['sync'] != false,
          sound: c['sound'] is String ? c['sound'] as String : null,
        );
      }
    }
    return HapticProfile(
      moments: moments,
      cues: cues,
      sync: raw['sync'],
      about: '${raw['about'] ?? ''}',
      fromGitHub: fromGitHub,
      problems: problems,
    );
  }

  /// Moments and presets a cue names that don't exist.
  List<String> get missing => [
    for (final c in cues.values)
      for (final p in const ['ios', 'android'])
        if (c.momentFor(p) case final m? when !presets.contains(m) && !moments.containsKey(m))
          '${c.name}: no moment "$m"',
  ];
}
