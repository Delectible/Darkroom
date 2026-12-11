import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

/// Tiny one-shot sound effects, played through the video_player plugin we
/// already ship (no extra native audio dependency). Mixes with whatever the
/// user is listening to instead of taking audio focus.
class Sfx {
  Sfx._(this._asset, {this.loop = false});

  /// The file's name without folder or extension ("shutter_film").
  String get name => _asset.split('/').last.split('.').first;

  /// The sound with file name [name] (the haptics profile's "sound"), if
  /// it has been made yet.
  static Sfx? named(String name) {
    for (final s in [
      cameraSwap, corkSwoosh, corkThud, keyDown, keyUp, shutterDigital, shutterFilm, shutterRun, //
      flipRiffle, studioSnap, ...windows98, w98Shutdown, crtOff, gameBop, gameBlip, gameLose, gameWin,
      cardSnap, cardRiffle, mineBoom, pinFlipper, pinBumper, pinChime, pinSling, pinDrop, pinWarp,
      pinLaunch, pinDrain, pinStart, zoomMotor,
    ]) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// The two camera bodies changing places (mode switch). Kept quiet.
  static final cameraSwap = Sfx._('assets/sfx/camera_swap.wav');

  /// The framed corkboard sliding in from the left (and back out).
  static final corkSwoosh = Sfx._('assets/sfx/cork_swoosh.wav');
  static final corkThud = Sfx._('assets/sfx/cork_thud.wav');

  // Projector deck piano keys: press (clunk) and release (lighter tick).
  static final keyDown = Sfx._('assets/sfx/deck_key_down.wav');
  static final keyUp = Sfx._('assets/sfx/deck_key_up.wav');

  // Shutters: quiet, so they never take over.
  static final shutterDigital = Sfx._('assets/sfx/shutter_digital.wav');
  static final shutterFilm = Sfx._('assets/sfx/shutter_film.wav');
  static final shutterRun = Sfx._('assets/sfx/shutter_run.wav');

  // Recorded (CC0, tool/sfx/import_recorded.sh): the Book's pages and the
  // Studio's snapshot.

  /// The Book's page turns: four takes, each a touch lower and higher (8),
  /// each on its own player, picked at random but never one of the last
  /// three (they may still be sounding), so quick turns overlap and no two
  /// in a row sound the same.
  static final pageTurns = [
    for (var i = 1; i <= 4; i++)
      for (final v in ['a', 'b']) Sfx._('assets/sfx/page_turn_$i$v.wav'),
  ];
  static final _recentPages = <int>[];
  static final _random = math.Random();
  static void pageTurn() {
    final free = [
      for (var i = 0; i < pageTurns.length; i++)
        if (!_recentPages.contains(i)) i,
    ];
    final pick = free[_random.nextInt(free.length)];
    _recentPages.add(pick);
    if (_recentPages.length > 3) _recentPages.removeAt(0);
    pageTurns[pick].play();
  }

  /// A stapled flip book's pile riffling back (pages flicking over fast).
  static final flipRiffle = Sfx._('assets/sfx/flip_riffle.wav');

  /// A Studio piece made: the old shutter's cha-chunk under the white flash.
  static final studioSnap = Sfx._('assets/sfx/studio_snap.wav');

  // Windows 98 (made by tool/sfx/make_sfx.py; all original sounds).
  static final w98Click = Sfx._('assets/sfx/w98_click.wav');
  static final w98Ding = Sfx._('assets/sfx/w98_ding.wav');
  static final w98Error = Sfx._('assets/sfx/w98_error.wav');
  static final w98Login = Sfx._('assets/sfx/w98_login.m4a');
  static final w98Exit = Sfx._('assets/sfx/w98_exit.m4a');
  static final w98Shutdown = Sfx._('assets/sfx/w98_shutdown.m4a');
  static final crtOff = Sfx._('assets/sfx/crt_off.m4a');
  static final w98Degauss = Sfx._('assets/sfx/w98_degauss.m4a');

  static List<Sfx> get windows98 => [w98Click, w98Ding, w98Error, w98Exit, w98Login, w98Degauss];

  // Games in Start > Run (tool/sfx/make_sfx.py game_* etc.).
  static final gameBop = Sfx._('assets/sfx/game_bop.wav');
  static final gameBlip = Sfx._('assets/sfx/game_blip.wav');
  static final gameLose = Sfx._('assets/sfx/game_lose.wav');
  static final gameWin = Sfx._('assets/sfx/game_win.wav');
  static final cardSnap = Sfx._('assets/sfx/card_snap.wav');
  static final cardRiffle = Sfx._('assets/sfx/card_riffle.wav');
  static final mineBoom = Sfx._('assets/sfx/mine_boom.wav');
  static final pinFlipper = Sfx._('assets/sfx/pin_flipper.wav');
  static final pinBumper = Sfx._('assets/sfx/pin_bumper.wav');
  static final pinChime = Sfx._('assets/sfx/pin_chime.wav');
  static final pinSling = Sfx._('assets/sfx/pin_sling.wav');
  static final pinDrop = Sfx._('assets/sfx/pin_drop.wav');
  static final pinWarp = Sfx._('assets/sfx/pin_warp.wav');
  static final pinLaunch = Sfx._('assets/sfx/pin_launch.wav');
  static final pinDrain = Sfx._('assets/sfx/pin_drain.wav');
  static final pinStart = Sfx._('assets/sfx/pin_start.m4a');

  /// Digital bodies' zoom motor: loops while the zoom moves.
  static final zoomMotor = Sfx._('assets/sfx/zoom_motor.wav', loop: true);

  // Each sound's own level is baked into its .wav (tool/sfx/make_sfx.py
  // LEVELS); the player volume is only the user's slider ([level]).

  /// Settings > Sound effects slider, 0 (off) .. 1. The player volume is
  /// level², so the slider feels even (half way = a quarter of full scale).
  static double level = 0.5;

  final String _asset;

  /// Loops until [stop] (a motor, not a one-shot).
  final bool loop;
  VideoPlayerController? _c;
  Future<void>? _ready;

  /// Loads ahead of time so the first play isn't late.
  Future<void> preload() => _ready ??= _init();

  Future<void> _init() async {
    final c = VideoPlayerController.asset(
      _asset,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    try {
      await c.initialize();
      await c.setVolume(level * level);
      if (loop) await c.setLooping(true);
      _c = c;
    } catch (e) {
      debugPrint('Sound $_asset unavailable: $e');
      await c.dispose();
    }
  }

  /// Bumped by every play / stop, so a stop that lands while a play is
  /// still loading wins.
  int _gen = 0;

  /// Plays it. [started] is told when it really starts (true), or that it
  /// won't be heard (false: sounds off, unavailable, or a newer play of it
  /// came first), so a haptic can land with it (Haptics.cue).
  void play({void Function(bool audible)? started}) {
    if (level <= 0) {
      started?.call(false);
      return;
    }
    final gen = ++_gen;
    unawaited(() async {
      await preload();
      final c = _c;
      if (c == null || gen != _gen) {
        started?.call(false);
        return;
      }
      try {
        await c.setVolume(level * level); // the slider may have moved
        await c.seekTo(Duration.zero);
        if (gen != _gen) {
          started?.call(false);
          return;
        }
        await c.play();
        started?.call(true);
      } catch (_) {
        // A missed click is never worth an error.
        started?.call(false);
      }
    }());
  }

  /// Stops a looping sound (or cuts a one-shot short).
  void stop() {
    _gen++;
    final c = _c;
    if (c == null) return;
    unawaited(c.pause().catchError((Object _) {}));
  }
}
