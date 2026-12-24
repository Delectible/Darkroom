import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../performance/quality.dart';
import 'launch_timer.dart';
import 'perf_recorder.dart';
import 'probe.dart';
import 'speed_tests.dart';

/// A part of a step: what it does, about how long that takes (for the
/// countdown), and whether it's about motion (judged on the frames drawn
/// while something moved) or the screen at rest (all its frames).
class _Phase {
  const _Phase(this.name, this.seconds, this.act, {this.motion = true, this.measure = true});

  final String name;
  final double seconds;
  final Future<void> Function(NavigatorState nav) act;
  final bool motion;

  /// False for a plan's moves between measurements (a tap, opening a
  /// screen): run, but given no row.
  final bool measure;
}

/// One step of the run: phases on one screen, with switches on (and Fancy
/// graphics off for [classic]).
class _Step {
  const _Step(
    this.name,
    this.phases, {
    this.flags = const [],
    this.classic = false,
    this.variant = false,
    this.part = _Part.app,
    this.scale3d = 1,
    this.numbers = const {},
    this.settle,
  });

  /// Seconds to let things settle before its phases (null: the usual).
  final double? settle;

  /// The 3D model's size for this step (SpeedTests.scale3d).
  final double scale3d;

  /// From a plan: switches and numbers set by name (SpeedTests.set).
  final Map<String, Object?> numbers;

  final String name;
  final List<_Phase> phases;
  final List<ValueNotifier<bool>> flags;
  final bool classic;

  /// In the second part: the camera swipe again, with a switch on.
  final bool variant;

  /// Which section of the results its rows go in.
  final _Part part;
}

/// The results' sections: round the app, the camera swipe with each
/// switch, the corkboard scrolled with each switch, Darkroom 98 browsed
/// with each switch.
enum _Part { app, camera, board, win98, plan }

/// Debug > Performance > Run Speed Test: the same few minutes on every
/// phone, hands off. Part one goes through the app as a person would (the
/// camera at rest and swiped between the bodies, the film picker, the
/// settings, the corkboard and Darkroom 98 sliding in, scrolling, sliding
/// out); part two swipes the camera again with each speed switch on its
/// own, all of them, and the drawn bodies. Moving parts are judged on the
/// frames drawn while something moved (frame rate against the screen's,
/// share of frames dropped); still screens on all their frames. A panel on
/// top shows the step, a countdown and the live frame rate (it changes
/// once a second). At the end, one compact text to copy and send.
class SpeedTestRun {
  SpeedTestRun._();

  /// What's on the panel (null when idle). Tapping the panel stops the run.
  static final status = ValueNotifier<SpeedTestStatus?>(null);

  /// Darkroom 98 redraws its screen every frame while true.
  static final pulse = ValueNotifier<bool>(false);

  /// Set by the camera screen: which way (+1 right, -1 left) a swipe tosses
  /// the camera in hand to the other one.
  static int Function()? tossDirection;

  /// Set by the camera screen: slides 'win98' or 'corkboard' in, or opens
  /// 'picker' / 'settings' (completes once it's on its way).
  static Future<void> Function(String screen)? open;

  /// Set by the camera screen: Fancy graphics on or off, and whether it's on.
  static Future<void> Function(bool on)? setFancy;
  static bool Function()? fancy;

  /// Extra lines for the results' header (the app version, the 3D textures),
  /// set by the Debug window.
  static String Function()? header;

  /// The last run's results (this app session), for Debug to show again.
  /// Every run's are also kept on the phone ([SpeedTestHistory]).
  static String? lastResults;

  /// Set by the corkboard: its scroll (to start each pass from the top).
  static ScrollController? Function()? boardScroll;

  /// Set by Darkroom 98's explorer: shows the drive with the most files,
  /// window open, in [view] ('large', 'small', 'details'; null: as it is).
  /// Returns the view it was in, to put back afterwards.
  static String? Function(String? view)? explorerShow;

  /// Set by the explorer: the file list's scroll.
  static ScrollController? Function()? explorerScroll;

  static bool _stop = false;
  static void stop() => _stop = true;

  static bool get running => status.value != null;

  // ---- what it does

  static final _rest = _Phase('rest', 5, (_) => _wait(5), motion: false);
  static final _swipes = _Phase('swipe', 12, (_) async {
    for (var k = 0; k < 4 && !_stop; k++) {
      await _swipe(Offset(0.75 * _toss(), 0), 320);
      await _wait(1.5);
    }
    for (var k = 0; k < 2 && !_stop; k++) {
      await _swipe(Offset(0.25 * _toss(), 0), 700, slow: true);
      await _wait(1.0);
    }
  });

  /// Opens [screen] and closes it again, twice (sheets that slide up).
  static _Phase _openClose(String screen) => _Phase('open/close', 6.5, (nav) async {
    for (var k = 0; k < 2 && !_stop; k++) {
      await _open(screen);
      await _wait(1.6);
      await nav.maybePop();
      await _wait(1.6);
    }
  });

  static _Phase _slideIn(String screen) => _Phase('slide in', 3, (_) async {
    await _open(screen);
    await _wait(1.2);
  });

  static _Phase _slideOut() => _Phase('slide out', 2.5, (nav) async {
    nav.popUntil((r) => r.isFirst);
    await _wait(2.5);
  });

  /// The corkboard scrolled by finger from the top: down three screens'
  /// worth and back up (flicks, so the fling's frames count too).
  static final _boardScroll = _Phase('scroll', 9, (_) async {
    final c = boardScroll?.call();
    if (c != null && c.hasClients) c.jumpTo(0);
    await _wait(0.4);
    for (final dy in [-0.5, -0.5, -0.5, 0.5, 0.5, 0.5]) {
      if (_stop) break;
      await _swipe(Offset(0, dy), 300);
      await _wait(1.0);
    }
  });

  /// Darkroom 98's file list scrolled down and back, in [view] (null: as
  /// it is).
  static _Phase _browse([String? view]) => _Phase('browse', 7.5, (_) async {
    final was = explorerShow?.call(view);
    _viewBefore ??= was;
    await _wait(1.0);
    final c = explorerScroll?.call();
    if (c == null || !c.hasClients || c.positions.last.maxScrollExtent < 40) {
      _notes.add('win98 ${view ?? ''}: no list long enough to scroll');
      await _wait(6);
      return;
    }
    for (final to in [0.5, 1.0, 0.35, 0.0]) {
      if (_stop) break;
      final p = c.positions.last;
      await c.animateTo(
        p.maxScrollExtent * to,
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeInOut,
      );
      await _wait(0.4);
    }
  });

  /// The explorer's view before the run changed it.
  static String? _viewBefore;

  /// Problems met on the way (a screen that wouldn't open), for the results.
  static final _notes = <String>[];

  static Future<void> _open(String screen) async {
    final o = open;
    if (o == null) return _notes.add('$screen: no camera screen to open it from');
    try {
      await o(screen);
    } catch (e) {
      _notes.add('$screen: $e');
    }
  }

  /// A swipe with the stronger request to Android for the full refresh rate.
  static final _strongVote = _Phase('swipe', 13, (nav) async {
    await _channel('strongVote', true);
    await _wait(1);
    await _swipes.act(nav);
    await _channel('strongVote', false);
  });

  /// A by-hand step's instruction (the banner shows it, big).
  static final _hand = ValueNotifier<String?>(null);

  /// Keeps the screen from timing out (and locking) while a run is under
  /// way: no taps reach Android or iOS during it, only the run's own.
  static Future<void> keepAwake(bool on) async {
    try {
      await MethodChannel(Platform.isIOS ? 'darkroom/device' : 'darkroom/display')
          .invokeMethod<void>('keepAwake', on)
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  static Future<Object?> _channel(String method, [Object? args]) async {
    if (!Platform.isAndroid) return null;
    try {
      return await const MethodChannel('darkroom/display')
          .invokeMethod<Object?>(method, args)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
    }
  }

  /// Battery saver, heat, Smooth display, free memory: one line (never
  /// throws: a phone's odd value reads as "?").
  static Future<String?> _state() async {
    try {
      final m = await _channel('deviceState');
      return m is Map ? stateLine(m) : null;
    } catch (e) {
      return 'phone state unreadable ($e)';
    }
  }

  /// [m] from Android as one line. Smooth display's top rate can be
  /// Infinity ("as fast as the screen goes", Pixels): "max".
  static String stateLine(Map<Object?, Object?> m) {
    String hz(Object? v) {
      if (v is! num || v.isNaN || v <= 0) return '?';
      return v.isInfinite ? 'max' : '${v.round()}';
    }

    const heat = ['none', 'light', 'moderate', 'severe', 'critical', 'emergency', 'shutdown'];
    final t = m['thermal'];
    return 'battery saver ${m['powerSave'] == true ? 'ON' : 'off'}, '
        'heat ${t is int && t >= 0 && t < heat.length ? heat[t] : '?'}, '
        'smooth display ${hz(m['minHz'])}-${hz(m['peakHz'])} Hz, '
        'free RAM ${m['freeMb'] ?? '?'} MB${m['lowMemory'] == true ? ' (low)' : ''}';
  }

  static List<_Step> get _plan => [
    _Step('camera', [_rest, _swipes]),
    _Step('picker', [_openClose('picker')]),
    _Step('settings', [_openClose('settings')]),
    _Step('corkboard', [_slideIn('corkboard'), _restAt('rest'), _boardScroll, _slideOut()]),
    _Step('win98', [
      _slideIn('win98'),
      _restAt('rest'),
      _Phase('redraw', 4, (_) async {
        pulse.value = true;
        await _wait(4);
        pulse.value = false;
      }),
      _browse(),
      _slideOut(),
    ]),
    _Step('no look', [_swipes], flags: [SpeedTests.noLook], variant: true),
    _Step('grain 12', [_rest], flags: [SpeedTests.slowGrain], variant: true),
    _Step('live vf', [_swipes], flags: [SpeedTests.liveSwipe], variant: true),
    _Step('no strap', [_swipes], flags: [SpeedTests.noStrap], variant: true),
    _Step('fxaa', [_swipes], flags: [SpeedTests.cheapEdges], variant: true),
    _Step('3D 70%', [_swipes], flags: [SpeedTests.small3d], variant: true),
    _Step(
      'all light',
      [_swipes],
      flags: [
        SpeedTests.noLook,
        SpeedTests.slowGrain,
        SpeedTests.noStrap,
        SpeedTests.cheapEdges,
        SpeedTests.small3d,
      ],
      variant: true,
    ),
    _Step('drawn bodies', [_swipes], classic: true, variant: true),
    _Step('no 3D', [_swipes], flags: [SpeedTests.no3d], variant: true),
    _Step('pace 3D', [_swipes], flags: [SpeedTests.pace3d], variant: true),
    _Step('no copy', [_swipes], flags: [SpeedTests.noCopy], variant: true),
    _Step('3D half rate', [_swipes], flags: [SpeedTests.half3d], variant: true),
    _Step('no face', [_swipes], flags: [SpeedTests.noFace], variant: true),
    _Step('no desk shadow', [_swipes], flags: [SpeedTests.noDeskShadow], variant: true),
    _Step('3D 50%', [_swipes], scale3d: 0.5, variant: true),
    _Step('strong 120 ask', [_strongVote], variant: true),
    // Part three: the corkboard scrolled with each of its costs taken away.
    _Step('board', [_slideIn('corkboard'), _restAt('rest'), _boardScroll], part: _Part.board),
    for (final (name, flags) in _boardSwitches) _Step(name, [_boardScroll], flags: flags, part: _Part.board),
    _Step('as usual again', [_boardScroll], part: _Part.board),
    _Step('board out', [_slideOut()], part: _Part.board),
    // Part four: Darkroom 98's files browsed in each view, then with each
    // of its costs taken away (in Large Icons, thumbnails and all).
    _Step('win98', [_slideIn('win98'), _restAt('rest')], part: _Part.win98),
    _Step('details', [_browse('details')], part: _Part.win98),
    _Step('small icons', [_browse('small')], part: _Part.win98),
    _Step('large icons', [_browse('large')], part: _Part.win98),
    for (final (name, flags) in _win98Switches)
      _Step(name, [_browse('large')], flags: flags, part: _Part.win98),
    _Step('as usual again', [_browse('large')], part: _Part.win98),
    _Step('win98 out', [_slideOut()], part: _Part.win98),
  ];

  static _Phase _restAt(String name) => _Phase(name, 4, (_) => _wait(4), motion: false);

  static final _boardSwitches = <(String, List<ValueNotifier<bool>>)>[
    ('old dog-ears', [SpeedTests.oldEars]),
    ('no dog-ears', [SpeedTests.noEars]),
    ('no corner clip', [SpeedTests.noCornerClip]),
    ('old paper', [SpeedTests.oldPaper]),
    ('no paper wear', [SpeedTests.noWear]),
    ('no yellowing', [SpeedTests.noYellowing]),
    ('no thumbprints', [SpeedTests.noThumbprint]),
    ('no sheet clip', [SpeedTests.noSheetClip]),
    ('no shadows', [SpeedTests.noPrintShadows]),
    ('no tilt', [SpeedTests.noTilt]),
    ('no sheen', [SpeedTests.noSheen]),
    ('no pins', [SpeedTests.noPins]),
    ('no photos', [SpeedTests.noPhotos]),
    ('flat cork', [SpeedTests.flatCork]),
    ('no wood frame', [SpeedTests.noWoodFrame]),
    ('no top strips', [SpeedTests.noStrips]),
    (
      'bare prints',
      [
        SpeedTests.noEars,
        SpeedTests.noWear,
        SpeedTests.noPrintShadows,
        SpeedTests.noTilt,
        SpeedTests.noSheen,
        SpeedTests.noPins,
      ],
    ),
    (
      'empty board',
      [
        SpeedTests.noEars,
        SpeedTests.noWear,
        SpeedTests.noPrintShadows,
        SpeedTests.noTilt,
        SpeedTests.noSheen,
        SpeedTests.noPins,
        SpeedTests.noPhotos,
        SpeedTests.flatCork,
        SpeedTests.noWoodFrame,
        SpeedTests.noStrips,
      ],
    ),
  ];

  static final _win98Switches = <(String, List<ValueNotifier<bool>>)>[
    ('no bulge', [SpeedTests.noBulge]),
    ('no pixels', [SpeedTests.noPixels]),
    ('no colour', [SpeedTests.noColour]),
    ('no scan lines', [SpeedTests.noScanLines]),
    ('no glass', [SpeedTests.noGlass]),
    ('no screen clip', [SpeedTests.noScreenClip]),
    ('no bezel', [SpeedTests.noBezel]),
    ('old icons', [SpeedTests.oldIcons]),
    ('no icons', [SpeedTests.noIcons]),
    ('no thumbnails', [SpeedTests.noThumbs]),
    (
      'flat screen',
      [
        SpeedTests.noBulge,
        SpeedTests.noPixels,
        SpeedTests.noColour,
        SpeedTests.noScanLines,
        SpeedTests.noGlass,
        SpeedTests.noScreenClip,
      ],
    ),
    (
      'bare',
      [
        SpeedTests.noBulge,
        SpeedTests.noPixels,
        SpeedTests.noColour,
        SpeedTests.noScanLines,
        SpeedTests.noGlass,
        SpeedTests.noScreenClip,
        SpeedTests.noBezel,
        SpeedTests.noIcons,
        SpeedTests.noThumbs,
      ],
    ),
  ];

  /// Settling time before each step, and Fancy graphics changing.
  static const _settle = 0.8, _fancyTime = 4.0;

  /// A drawing switch redraws the whole app from scratch: a little longer.
  static double _settleOf(_Step s) =>
      s.settle ?? (s.part == _Part.app || s.part == _Part.camera || s.part == _Part.plan ? _settle : 1.5);

  static double get _plannedSeconds => _secondsOf(_plan);

  static double _secondsOf(List<_Step> steps) {
    var t = 1.5;
    for (final s in steps) {
      t += _settleOf(s) + s.phases.fold(0.0, (a, p) => a + p.seconds);
      if (s.classic) t += _fancyTime + 3;
    }
    return t;
  }

  /// About how long a run takes, in minutes (for the confirmation).
  static int get minutes => (_plannedSeconds / 60).ceil();

  /// Runs the plan from the camera screen ([navigator] is popped to it
  /// first), then calls [done] with the results (also when stopped early).
  ///
  /// With [plan] (a test plan loaded from the repository, SpeedPlan), its
  /// steps instead of the usual ones. [keep] false: not among the earlier
  /// results (it goes into a longer report, PhoneCheck).
  static Future<void> run(
    NavigatorState navigator, {
    required void Function(String results) done,
    SpeedPlan? plan,
    bool keep = true,
  }) async {
    if (running) return;
    _stop = false;
    _notes.clear();
    final steps = plan?._steps ?? _plan;
    final total = _secondsOf(steps);
    final clock = Stopwatch()..start();
    final rows = {for (final p in _Part.values) p: <String>[]};
    final details = <String>[], probeRows = <String>[];
    _qualityBefore = (Quality.gpu, Quality.ui);
    PerfRecorder.cpu3dMs.clear();
    PerfRecorder.gpu3dMs.clear();
    _viewBefore = null;
    SpeedTests.watch();
    var stepNo = 0;
    var stage = 'Getting ready';
    void show() => status.value = SpeedTestStatus(
      step: stepNo,
      of: steps.length,
      stage: stage,
      left: math.max(0, total - clock.elapsedMilliseconds / 1000),
      live: PerfRecorder.lastSecond(),
      hand: _hand.value,
    );
    void onHand() => show();
    _hand.addListener(onHand);
    // The panel first: nothing below may keep the run from showing it.
    show();
    final tick = Timer.periodic(const Duration(seconds: 1), (_) => show());
    // (the quality manager holds still: the run steps through its own
    // switches, and its own swipes aren't the person's)
    Quality.paused = true;
    unawaited(keepAwake(true));
    String? before, head;
    var wasFancy = true;
    try {
      before = await _state();
      try {
        head = header?.call();
      } catch (e) {
        _notes.add('header: $e');
      }
      SpeedTests.allOff();
      wasFancy = fancy?.call() ?? true;
      navigator.popUntil((r) => r.isFirst);
      await _wait(1.5);
      PerfRecorder.clear();
      for (final s in steps) {
        if (_stop) break;
        stepNo++;
        for (final f in s.flags) {
          f.value = true;
        }
        SpeedTests.scale3d.value = s.scale3d;
        for (final MapEntry(:key, :value) in s.numbers.entries) {
          if (!await _apply(key, value)) _notes.add('${s.name}: no setting "$key" = $value');
        }
        if (s.classic) {
          stage = 'Fancy graphics off';
          show();
          await setFancy?.call(false);
          await _wait(_fancyTime);
        }
        await _wait(_settleOf(s));
        for (final p in s.phases) {
          if (_stop) break;
          stage = switch (s.part) {
            _Part.app => '${s.variant ? 'swipe, ${s.name}' : s.name}: ${p.name}',
            _Part.camera => 'swipe, ${s.name}',
            _Part.board => 'corkboard, ${s.name}: ${p.name}',
            _Part.win98 => 'Darkroom 98, ${s.name}: ${p.name}',
            _Part.plan => '${s.name}: ${p.name}',
          };
          show();
          if (!p.measure) {
            try {
              await p.act(navigator);
            } catch (e) {
              _notes.add('${s.name} ${p.name}: $e');
            }
            continue;
          }
          final key = 'step $stepNo ${p.name}';
          final probesBefore = Probes.snapshot();
          Probes.resetMax();
          final renders = PerfRecorder.scene3d;
          final cpuFrom = PerfRecorder.cpu3dMs.length, gpuFrom = PerfRecorder.gpu3dMs.length;
          final time = Stopwatch()..start();
          PerfRecorder.test = key;
          final hz = <double>[];
          final sampler = Timer.periodic(const Duration(milliseconds: 700), (_) async {
            final v = await _displayHz();
            if (v != null) hz.add(v);
          });
          try {
            await p.act(navigator);
          } catch (e) {
            _notes.add('${s.name} ${p.name}: $e');
          }
          sampler.cancel();
          PerfRecorder.test = null;
          final perSecond = (PerfRecorder.scene3d - renders) / math.max(0.1, time.elapsedMilliseconds / 1000);
          final measured = s.phases.where((q) => q.measure).length;
          final name = s.variant || measured == 1 ? s.name : '${s.name} ${p.name}';
          final part = s.variant ? _Part.camera : s.part;
          rows[part]!.add(
            _row(name, PerfRecorder.detailOf(key), motion: p.motion, renders3d: perSecond, displayHz: hz),
          );
          // (the GPU's answers come a little after the step: a moment's grace)
          await Future<void>.delayed(const Duration(milliseconds: 150));
          final frames = PerfRecorder.framesOf(key);
          final probes = Probes.since(probesBefore, frames.where((f) => f.moving || !p.motion).length);
          if (probes.isNotEmpty) {
            probeRows.add(
              '${name.padRight(_nameWidth)} ${[for (final q in probes.take(part == _Part.plan ? 12 : 4)) '${q.name} ${q.perFrame.toStringAsFixed(2)}'].join(', ')}',
            );
          }
          if (part != _Part.board && part != _Part.win98) {
            details.add(
              _detail(
                name,
                PerfRecorder.detailOf(key),
                motion: p.motion,
                cpu: PerfRecorder.cpu3dMs.sublist(math.min(cpuFrom, PerfRecorder.cpu3dMs.length)),
                gpu: PerfRecorder.gpu3dMs.sublist(math.min(gpuFrom, PerfRecorder.gpu3dMs.length)),
              ),
            );
          }
        }
        SpeedTests.allOff();
        await _unapply();
        if (s.classic) {
          stage = 'Fancy graphics back on';
          show();
          await setFancy?.call(wasFancy);
          await _wait(3);
        }
      }
    } catch (e) {
      // (a run that breaks still ends with results, saying where)
      _notes.add('run stopped: $e');
    } finally {
      PerfRecorder.test = null;
      pulse.value = false;
      tick.cancel();
      // (the explorer's view as it was)
      final view = _viewBefore;
      if (view != null) explorerShow?.call(view);
      Quality.paused = false;
      SpeedTests.allOff();
      await _unapply();
      if ((fancy?.call() ?? wasFancy) != wasFancy) await setFancy?.call(wasFancy);
      navigator.popUntil((r) => r.isFirst);
      status.value = null;
      await _channel('strongVote', false);
      await keepAwake(false);
      _hand
        ..removeListener(onHand)
        ..value = null;
      final after = await _state();
      try {
        head ??= header?.call();
      } catch (_) {}
      String text;
      try {
        text = await _results(
          rows,
          stopped: _stop,
          seconds: clock.elapsed.inSeconds,
          states: [if (before != null) 'start: $before', if (after != null) 'end: $after'],
          head: head,
          details: details,
          probes: probeRows,
          plan: plan,
        );
      } catch (e, st) {
        // (whatever happens, the run ends with something to send)
        text =
            'DARKROOM SPEED TEST: the results failed ($e)\n$st\n\n${[...rows.values.expand((r) => r), ..._notes].join('\n')}';
      }
      lastResults = text;
      if (keep) await SpeedTestHistory.add(text);
      done(text);
    }
  }

  @visibleForTesting
  static String rowForTest(
    String name,
    List<({double ui, double gpu, int vsync, bool moving})> frames, {
    bool motion = true,
  }) => _row(
    name,
    [
      for (final f in frames)
        (ui: f.ui, gpu: f.gpu, vsync: f.vsync, moving: f.moving, wait: 0.0, span: f.gpu, animating: true),
    ],
    motion: motion,
    renders3d: 0,
  );

  static double _toss() => (tossDirection?.call() ?? 1).toDouble();

  /// The screen's refresh rate (60 if the phone reports something odd).
  static double get _hz {
    final r = ui.PlatformDispatcher.instance.implicitView?.display.refreshRate ?? 60;
    return r.isFinite && r >= 20 && r <= 1000 ? r : 60;
  }

  static const _nameWidth = 17;

  /// One line of results. Moving: the frame rate while moving and the share
  /// of the screen's refreshes that got no new frame (dropped), from the
  /// frames drawn while something moved. At rest: frames a second overall
  /// (the camera's own rate) and no drop figure. Then UI and GPU ms
  /// (average/90th percentile) and the 3D camera's renders a second.
  static String _row(
    String name,
    List<({double ui, double gpu, int vsync, bool moving, double wait, double span, bool animating})> all, {
    required bool motion,
    required double renders3d,
    List<double> displayHz = const [],
  }) {
    final fs = motion ? all.where((f) => f.moving).toList() : all;
    final head = name.padRight(_nameWidth);
    if (fs.length < 3) return '$head(too few frames: ${all.length}, moving ${fs.length})';
    final period = 1e6 / _hz;
    var gapSum = 0, gaps = 0, slots = 0, dropped = 0, slots60 = 0, dropped60 = 0;
    final gapList = <int>[];
    for (var i = 1; i < fs.length; i++) {
      final g = fs[i].vsync - fs[i - 1].vsync;
      if (g <= 0 || g > (motion ? 250000 : 1000000)) continue; // (a new burst of motion)
      if (motion && _idleGap(fs[i - 1], period / 1000)) continue;
      gapSum += g;
      gaps++;
      gapList.add(g);
      final n = math.max(1, (g / period).round());
      slots += n;
      dropped += n - 1;
      // (the same counted against 60 Hz: refreshes missed even at the rate
      // Android holds the screen to while the camera runs)
      final n60 = math.max(1, (g / (1e6 / 60)).round());
      slots60 += n60;
      dropped60 += n60 - 1;
    }
    final fps = gaps == 0 ? 0 : (1e6 * gaps / gapSum).round();
    String ap(Iterable<double> v) {
      final s = v.toList()..sort();
      final avg = s.reduce((a, b) => a + b) / s.length;
      final p90 = s[math.min(s.length - 1, (s.length * 0.9).floor())];
      return '${avg.toStringAsFixed(1)}/${p90.toStringAsFixed(1)}';
    }

    // Moving: refreshes dropped. At rest: "a" and the share of frames drawn
    // with an animation running (should be 0: a loop left running costs
    // battery and frames).
    final drop = motion
        ? (slots > 0 ? '${(100 * dropped / slots).round()}%' : '-')
        : 'a${(100 * all.where((f) => f.moving).length / all.length).round()}%';
    final drop60 = motion && slots60 > 0 ? '${(100 * dropped60 / slots60).round()}%' : '-';
    // The fastest frames came: the rate frames can arrive at (60 here on a
    // 120 Hz screen = something holds the app to 60; 120 with drops = the
    // app misses frames).
    gapList.sort();
    final quick = gapList.isEmpty ? null : gapList[(gapList.length * 0.1).floor()];
    final vsync = !motion || quick == null ? '-' : '${(1e6 / quick).round()}';
    final gpus = fs.map((f) => f.gpu).toList()..sort();
    final g99 = gpus[math.min(gpus.length - 1, (gpus.length * 0.99).floor())];
    return '$head${fps.toString().padLeft(4)}${drop.padLeft(5)}${drop60.padLeft(5)}${ap(fs.map((f) => f.ui)).padLeft(10)}'
        '${ap(fs.map((f) => f.gpu)).padLeft(10)}${g99.toStringAsFixed(1).padLeft(6)}'
        '${renders3d.round().toString().padLeft(5)}'
        '${vsync.padLeft(5)}${(displayHz.isEmpty ? '?' : _hzRange(displayHz)).padLeft(7)}';
  }

  /// One line of TIMING for a phase: when frames started and finished
  /// against their vsync, the 3D render's costs, and what came before each
  /// skipped refresh.
  static String _detail(
    String name,
    List<({double ui, double gpu, int vsync, bool moving, double wait, double span, bool animating})> all, {
    required bool motion,
    required List<double> cpu,
    required List<double> gpu,
  }) {
    final fs = motion ? all.where((f) => f.moving).toList() : all;
    final head = name.padRight(_nameWidth);
    if (fs.length < 3) return '$head-';
    String ap(Iterable<double> v) {
      final s = v.toList()..sort();
      if (s.isEmpty) return '-';
      final avg = s.reduce((a, b) => a + b) / s.length;
      final p90 = s[math.min(s.length - 1, (s.length * 0.9).floor())];
      return '${avg.toStringAsFixed(1)}/${p90.toStringAsFixed(1)}';
    }

    final period = 1000 / _hz;
    final late = fs.where((f) => f.span > 2 * period).length;
    // Each skipped refresh, put down to the frame before it.
    var byUi = 0, byGpu = 0, other = 0;
    for (var i = 1; i < fs.length; i++) {
      final g = (fs[i].vsync - fs[i - 1].vsync) / 1000;
      if (g <= 0 || g > (motion ? 250 : 1000)) continue;
      final n = math.max(1, (g / period).round()) - 1;
      if (n == 0) continue;
      final before = fs[i - 1];
      if (motion && _idleGap(before, period)) continue;
      if (before.wait + before.ui > period) {
        byUi += n;
      } else if (before.span > 2 * period) {
        byGpu += n;
      } else {
        other += n;
      }
    }
    return '$head${ap(fs.map((f) => f.wait)).padLeft(9)}${ap(fs.map((f) => f.span)).padLeft(10)}'
        '${'${(100 * late / fs.length).round()}%'.padLeft(5)}${ap(cpu).padLeft(10)}${ap(gpu).padLeft(10)}'
        '${'$byUi/$byGpu/$other'.padLeft(16)}';
  }

  /// Whether the refreshes after [f] went without a frame because nothing
  /// asked for one: only a finger on the screen, holding still (the test's
  /// finger before the swipe takes, or pausing before it lifts), no
  /// animation running, and the frame on time on both threads. Not a drop:
  /// nothing on the screen would have changed. ([period] in ms.)
  static bool _idleGap(
    ({double ui, double gpu, int vsync, bool moving, double wait, double span, bool animating}) f,
    double period,
  ) => !f.animating && f.wait + f.ui <= period && f.span <= 2 * period;

  static (int, int) _qualityBefore = (0, 0);
  static bool _strong = false;

  /// The settings a plan can set besides the switches (SpeedTests): which
  /// probes to hide, the quality manager's steps, and Android's stronger
  /// request for the full refresh rate.
  static bool _known(String key, Object? value) => switch (key) {
    'hide' => value is List && value.every((v) => v is String),
    'quality gpu' || 'quality ui' => value is num,
    'strong 120' => value is bool,
    '3D scale' => value is num && value > 0.1 && value <= 2,
    _ => SpeedTests.byName(key) != null && value is bool,
  };

  static Future<bool> _apply(String key, Object? value) async {
    if (!_known(key, value)) return false;
    switch (key) {
      case 'hide':
        Probes.hide((value as List).cast<String>());
      case 'quality gpu':
        Quality.debugSteps((value as num).round(), Quality.ui);
      case 'quality ui':
        Quality.debugSteps(Quality.gpu, (value as num).round());
      case 'strong 120':
        _strong = value == true;
        await _channel('strongVote', _strong);
      default:
        return SpeedTests.set(key, value);
    }
    return true;
  }

  /// Everything a step set put back.
  static Future<void> _unapply() async {
    Probes.hide(const []);
    if ((Quality.gpu, Quality.ui) != _qualityBefore) Quality.debugSteps(_qualityBefore.$1, _qualityBefore.$2);
    if (_strong) {
      _strong = false;
      await _channel('strongVote', false);
    }
  }

  /// A plan's phase: a name (_phaseNamed), or one with numbers:
  /// {"swipe": {"distance": 0.75, "ms": 320, "times": 6, "slow": false}},
  /// {"rest": 5}, {"wait": 2}, {"scroll": {"distance": 0.5, "ms": 300, "times": 6}},
  /// {"tap": [0.5, 0.9]}, {"drag": {"from": [0.5, 0.8], "to": [0.5, 0.2], "ms": 300}},
  /// {"open": "picker"}, {"back": true}, {"home": true}. Fractions of the
  /// screen; ms real time. Null if it isn't one.
  static _Phase? _phaseFrom(Object? d) {
    if (d is String) return _phaseNamed(d);
    if (d is! Map || d.length != 1) return null;
    final MapEntry(:key, :value) = d.entries.first;
    final m = value is Map ? value : const {};
    double n(String k, double or) => m[k] is num ? (m[k] as num).toDouble() : or;
    Offset? at(Object? v) => v is List && v.length == 2 && v.every((x) => x is num)
        ? Offset((v[0] as num).toDouble(), (v[1] as num).toDouble())
        : null;
    switch (key) {
      case 'swipe':
        final dist = n('distance', 0.75), ms = n('ms', 320).round(), times = n('times', 6).round();
        final slow = m['slow'] == true;
        return _Phase('swipe', times * (ms / 1000 + (slow ? 0.75 : 0.9)) + 0.5, (_) async {
          for (var i = 0; i < times && !_stop; i++) {
            await _swipe(Offset(dist * _toss(), 0), ms, slow: slow);
            await _wait(slow ? 0.6 : 0.9);
          }
        });
      case 'scroll':
        final dist = n('distance', 0.5), ms = n('ms', 300).round(), times = n('times', 6).round();
        return _Phase('scroll', times * (ms / 1000 + 0.5), (_) async {
          for (var i = 0; i < times && !_stop; i++) {
            await _swipe(Offset(0, i.isEven ? -dist : dist), ms);
            await _wait(0.5);
          }
        });
      case 'rest' when value is num:
        return _Phase('rest', value.toDouble(), (_) => _wait(value.toDouble()), motion: false);
      case 'wait' when value is num:
        return _Phase('wait', value.toDouble(), (_) => _wait(value.toDouble()), measure: false);
      // Your turn: a few seconds of the real thing by hand (a real finger
      // gets what the test's can't: Android's boost of the processor and
      // the screen's rate on a touch). 3 s to get ready first.
      case 'by hand':
        final secs = value is num ? value.toDouble() : n('seconds', 10);
        final say = m['say'] is String ? m['say'] as String : 'Swipe between the cameras';
        return _Phase('by hand', secs + 3, (_) async {
          for (var k = 3; k > 0 && !_stop; k--) {
            _hand.value = 'GET READY ($k): $say';
            await _wait(1);
          }
          final clock = Stopwatch()..start();
          while (!_stop && clock.elapsedMilliseconds < secs * 1000) {
            _hand.value = 'YOUR TURN (${(secs - clock.elapsedMilliseconds / 1000).ceil()} s): $say';
            await _wait(0.25);
          }
          _hand.value = null;
        });
      case 'tap':
        final p = at(value);
        if (p == null) return null;
        return _Phase('tap', 0.6, (_) async {
          await _drag(p, p, 60);
          await _wait(0.5);
        }, measure: false);
      case 'drag':
        final from = at(m['from']), to = at(m['to']);
        if (from == null || to == null) return null;
        final ms = n('ms', 300).round();
        return _Phase('drag', ms / 1000 + 0.6, (_) async {
          await _drag(from, to, ms);
          await _wait(0.5);
        });
      case 'open' when value is String:
        return _Phase('open $value', 1.5, (_) async {
          await _open(value);
          await _wait(1);
        }, measure: false);
      case 'back':
        return _Phase('back', 1, (nav) async {
          await nav.maybePop();
          await _wait(0.8);
        }, measure: false);
      case 'home':
        return _Phase('home', 1, (nav) async {
          nav.popUntil((r) => r.isFirst);
          await _wait(0.8);
        }, measure: false);
    }
    return null;
  }

  /// A plain drag from [from] to [to] (fractions of the screen) over [ms]:
  /// one move a frame; a tap when they're the same.
  static Future<void> _drag(Offset from, Offset to, int ms) async {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null || _stop) return;
    final size = view.physicalSize / view.devicePixelRatio;
    Offset px(Offset f) => Offset(size.width * f.dx, size.height * f.dy);
    final binding = GestureBinding.instance;
    final pointer = 900 + _pointers++;
    var stamp = const Duration(seconds: 2000);
    var at = px(from);
    binding.handlePointerEvent(PointerDownEvent(pointer: pointer, position: at, timeStamp: stamp));
    if (from != to) {
      final steps = math.max(4, (ms / 1000 * _hz).round());
      for (var k = 1; k <= steps && !_stop; k++) {
        await SchedulerBinding.instance.endOfFrame;
        final next = px(Offset.lerp(from, to, k / steps)!);
        stamp += Duration(microseconds: ms * 1000 ~/ steps);
        binding.handlePointerEvent(
          PointerMoveEvent(pointer: pointer, position: next, delta: next - at, timeStamp: stamp),
        );
        at = next;
      }
    } else {
      await Future<void>.delayed(Duration(milliseconds: ms));
      stamp += Duration(milliseconds: ms);
    }
    binding.handlePointerEvent(PointerUpEvent(pointer: pointer, position: at, timeStamp: stamp));
  }

  /// A plan's phase by its name (SpeedPlan): null if there's none.
  static _Phase? _phaseNamed(String name) => switch (name) {
    'rest' => _rest,
    'swipe' => _swipes,
    'strong swipe' => _strongVote,
    'picker' => _openClose('picker'),
    'settings' => _openClose('settings'),
    'board in' => _slideIn('corkboard'),
    'win98 in' => _slideIn('win98'),
    'out' => _slideOut(),
    'still' => _restAt('rest'),
    'board scroll' => _boardScroll,
    'browse' => _browse(),
    'browse details' => _browse('details'),
    'browse small' => _browse('small'),
    'browse large' => _browse('large'),
    'redraw' => _Phase('redraw', 4, (_) async {
      pulse.value = true;
      await _wait(4);
      pulse.value = false;
    }),
    _ => null,
  };

  /// The display's rates seen during a phase: "120", or "60-120".
  static String _hzRange(List<double> v) {
    final lo = v.reduce(math.min).round(), hi = v.reduce(math.max).round();
    return lo == hi ? '$lo' : '$lo-$hi';
  }

  static Future<double?> _displayHz() async {
    final v = await _channel('displayHz');
    return v is num && v.isFinite && v > 0 ? v.toDouble() : null;
  }

  static const _legend = 'fps: frames a second ';

  /// A run's results without the explanation of the columns at the end.
  static String brief(String results) {
    final at = results.lastIndexOf('\n$_legend');
    return at < 0 ? results : results.substring(0, at).trimRight();
  }

  static Future<String> _results(
    Map<_Part, List<String>> rows, {
    required bool stopped,
    required int seconds,
    List<String> states = const [],
    String? head,
    List<String> details = const [],
    List<String> probes = const [],
    SpeedPlan? plan,
  }) async {
    final view = ui.PlatformDispatcher.instance.implicitView;
    var device = Platform.isIOS ? 'iPhone' : '?';
    if (Platform.isAndroid) {
      try {
        device = (await _channel('device'))?.toString() ?? '?';
      } catch (_) {}
    }
    final px = view?.physicalSize;
    final extra = head;
    final columns =
        '${'fps'.padLeft(4)}${'drop'.padLeft(5)}${'d60'.padLeft(5)}${'ui ms'.padLeft(10)}${'gpu ms'.padLeft(10)}${'g99'.padLeft(6)}'
        '${'3D/s'.padLeft(5)}${'max'.padLeft(5)}${'disp'.padLeft(7)}';
    return [
      'DARKROOM SPEED TEST${stopped ? ' (stopped early)' : ''}, ${seconds}s',
      if (plan != null) 'plan: ${plan.name}',
      '$device, ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'screen ${px?.width.round()}x${px?.height.round()} @${view?.devicePixelRatio.toStringAsFixed(2)}x, '
          '${_hz.round()} Hz, ${Platform.numberOfProcessors} cores',
      ?extra,
      ...states,
      'launch: ${LaunchTimer.lastSummary() ?? '?'}',
      '',
      '${'AROUND THE APP'.padRight(_nameWidth)}$columns',
      ...rows[_Part.app]!,
      if (rows[_Part.camera]!.isNotEmpty) ...[
        '',
        'CAMERA SWIPE WITH (or at rest, for grain)',
        ...rows[_Part.camera]!,
      ],
      if (rows[_Part.board]!.isNotEmpty) ...[
        '',
        '${'CORKBOARD SCROLL'.padRight(_nameWidth)}$columns',
        ...rows[_Part.board]!,
      ],
      if (rows[_Part.win98]!.isNotEmpty) ...[
        '',
        '${'DARKROOM 98'.padRight(_nameWidth)}$columns',
        ...rows[_Part.win98]!,
      ],
      if (rows[_Part.plan]!.isNotEmpty) ...[
        '',
        '${'PLAN'.padRight(_nameWidth)}$columns',
        ...rows[_Part.plan]!,
      ],
      if (details.isNotEmpty) ...[
        '',
        '${'TIMING'.padRight(_nameWidth)}${'wait'.padLeft(9)}${'span'.padLeft(10)}${'late'.padLeft(5)}'
            '${'3D cpu'.padLeft(10)}${'3D gpu'.padLeft(10)}${'drops ui/gpu/?'.padLeft(16)}',
        ...details,
      ],
      if (probes.isNotEmpty) ...['', 'PROBES (UI-thread paint ms a frame, costliest first)', ...probes],
      if (_notes.isNotEmpty) ...['', 'PROBLEMS', ..._notes],
      '',
      '${_legend}while moving (at rest: all frames, the camera\'s rate). '
          'drop: refreshes with no new frame while moving (the screen is ${_hz.round()} Hz; not counted: '
          'a finger holding still with no animation running, nothing to draw). '
          'd60: the same counted against 60 Hz (0% = smooth at 60; the rest of drop is the screen held at 60 '
          'or frames missed at the full rate: see disp and max). '
          'a% (at rest): frames drawn with an animation running (should be 0). '
          'ms: average/90%. g99: the slowest 1% of GPU frames (ms). 3D/s: 3D camera renders a second. '
          'max: the fastest rate frames came while moving (below the screen = held back). '
          'disp: the rate Android let apps draw at then (Android only). '
          'TIMING (ms, average/90%): wait: vsync to the UI thread starting the frame; span: vsync to '
          'the GPU thread done with it; late: frames done over two refreshes after their vsync; '
          '3D cpu: the UI thread encoding one 3D render; 3D gpu: from handing a 3D render over until the GPU '
          'had done it; drops: what each skipped refresh followed (ui: the frame before ran past the next '
          'vsync on the UI thread; gpu: it was done over two refreshes late; ?: neither).',
    ].join('\n');
  }

  static Future<void> _swipe(Offset fraction, int ms, {bool slow = false}) async {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null || _stop) return;
    final size = view.physicalSize / view.devicePixelRatio;
    final distance = Offset(size.width * fraction.dx, size.height * fraction.dy);
    // starts on the side it moves away from (clear of the screen's edges)
    final start = Offset(
      size.width * (fraction.dx > 0 ? 0.3 : (fraction.dx < 0 ? 0.7 : 0.5)),
      size.height * (fraction.dy > 0 ? 0.3 : (fraction.dy < 0 ? 0.7 : 0.5)),
    );
    final binding = GestureBinding.instance;
    final pointer = 900 + _pointers++;
    // The same gesture on every phone: a move a frame at the screen's rate
    // (at least 8), each stamped as if exactly on time, so the swipe's speed
    // (and whether it tosses) doesn't depend on how the phone's frames run;
    // only how long it takes in real time does.
    final steps = math.max(8, (ms / 1000 * _hz).round());
    final stepTime = Duration(microseconds: ms * 1000 ~/ steps);
    var stamp = const Duration(seconds: 1000);
    var at = start;
    binding.handlePointerEvent(PointerDownEvent(pointer: pointer, position: at, timeStamp: stamp));
    for (var k = 1; k <= steps && !_stop; k++) {
      await SchedulerBinding.instance.endOfFrame;
      final t = k / steps;
      // eased out when slow: the finger stops before it lifts
      final eased = slow ? 1 - (1 - t) * (1 - t) : t;
      final next = start + distance * eased;
      stamp += stepTime;
      binding.handlePointerEvent(
        PointerMoveEvent(pointer: pointer, position: next, delta: next - at, timeStamp: stamp),
      );
      at = next;
    }
    // A flick lifts right after its last move; a slow swipe stops first.
    var lift = stamp + const Duration(milliseconds: 1);
    if (slow) {
      await _wait(0.15);
      lift = stamp + const Duration(milliseconds: 150);
    }
    binding.handlePointerEvent(PointerUpEvent(pointer: pointer, position: at, timeStamp: lift));
  }

  static int _pointers = 0;

  @visibleForTesting
  static Future<void> swipeForTest(double fraction, Duration time) =>
      _swipe(Offset(fraction * _toss(), 0), time.inMilliseconds);

  static Future<void> _wait(double seconds) async {
    final until = DateTime.now().add(Duration(milliseconds: (seconds * 1000).round()));
    while (!_stop && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

/// Every speed test's results, kept on the phone (the newest first, the
/// last [keep]), so closing the window or the app loses none: Debug > Run
/// Speed Test > Earlier Results.
class SpeedTestHistory {
  SpeedTestHistory._();

  static const keep = 12;

  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/speed_test_results.json');

  /// Adds [text] as the newest (never throws: a result that can't be kept
  /// is still shown).
  static Future<void> add(String text, {DateTime? at}) async {
    try {
      final list = await all();
      list.insert(0, (at: at ?? DateTime.now(), text: text));
      final f = await _file().timeout(const Duration(seconds: 3));
      await f.writeAsString(
        jsonEncode([
          for (final r in list.take(keep)) {'at': r.at.millisecondsSinceEpoch, 'text': r.text},
        ]),
      );
    } catch (_) {}
  }

  /// The kept results, newest first (empty if none, or unreadable).
  static Future<List<({DateTime at, String text})>> all() async {
    try {
      final f = await _file().timeout(const Duration(seconds: 3));
      if (!await f.exists()) return [];
      final raw = jsonDecode(await f.readAsString());
      if (raw is! List) return [];
      return [
        for (final r in raw)
          if (r is Map && r['at'] is int && r['text'] is String)
            (at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int), text: r['text'] as String),
      ];
    } catch (_) {
      return [];
    }
  }
}

/// What the speed test panel shows.
class SpeedTestStatus {
  const SpeedTestStatus({
    required this.step,
    required this.of,
    required this.stage,
    required this.left,
    this.live,
    this.hand,
  });

  final int step, of;
  final String stage;

  /// A by-hand step's instruction, or null (hands off).
  final String? hand;

  /// Seconds left, about.
  final double left;

  /// The last second: frames, average UI / GPU ms.
  final ({int fps, double ui, double gpu})? live;
}

/// Inside Darkroom 98's screen: while a speed test runs, a speck that
/// changes every frame, so the whole screen (under its glass and filters)
/// redraws the way it does whenever anything on it moves.
class SpeedTestPulse extends StatefulWidget {
  const SpeedTestPulse({super.key});

  @override
  State<SpeedTestPulse> createState() => _SpeedTestPulseState();
}

class _SpeedTestPulseState extends State<SpeedTestPulse> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => setState(() => _n++));
  int _n = 0;

  @override
  void initState() {
    super.initState();
    SpeedTestRun.pulse.addListener(_onPulse);
  }

  void _onPulse() {
    if (SpeedTestRun.pulse.value) {
      if (!_ticker.isActive) unawaited(_ticker.start());
    } else {
      _ticker.stop();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    SpeedTestRun.pulse.removeListener(_onPulse);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!SpeedTestRun.pulse.value) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomRight,
      child: SizedBox(
        width: 2,
        height: 2,
        child: ColoredBox(color: Color(_n.isEven ? 0x22808080 : 0x23808080)),
      ),
    );
  }
}

/// Over the whole app while a speed test runs: the step, a countdown, the
/// live frame rate; tapping it stops the run.
class SpeedTestBanner extends StatelessWidget {
  const SpeedTestBanner({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<SpeedTestStatus?>(
    valueListenable: SpeedTestRun.status,
    builder: (context, s, _) {
      if (s == null) return const SizedBox.shrink();
      final left = s.left.round();
      final live = s.live;
      const ink = TextStyle(
        fontFamily: 'monospace',
        fontSize: 11,
        color: Color(0xE6FFFFFF),
        decoration: TextDecoration.none,
        height: 1.35,
      );
      return Directionality(
        textDirection: TextDirection.ltr,
        child: GestureDetector(
          onTap: SpeedTestRun.stop,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
            decoration: BoxDecoration(color: const Color(0xD9000000), borderRadius: BorderRadius.circular(6)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      'SPEED TEST  ${s.step}/${s.of}',
                      style: ink.copyWith(fontWeight: FontWeight.w700, color: const Color(0xFF6BFF7A)),
                    ),
                    const Spacer(),
                    Text('${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')} left', style: ink),
                  ],
                ),
                Text(s.stage, style: ink),
                Text(
                  live == null
                      ? 'measuring...'
                      : '${live.fps} fps, UI ${live.ui.toStringAsFixed(1)} ms, GPU ${live.gpu.toStringAsFixed(1)} ms',
                  style: ink.copyWith(color: const Color(0xB3FFFFFF)),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: s.of == 0 ? 0 : (s.step - 1).clamp(0, s.of) / s.of,
                    minHeight: 3,
                    color: const Color(0xFF6BFF7A),
                    backgroundColor: const Color(0x33FFFFFF),
                  ),
                ),
                const SizedBox(height: 3),
                if (s.hand case final hand?)
                  Text(
                    hand,
                    style: ink.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFFFD54A),
                    ),
                  )
                else
                  Text('Hands off the phone. Tap here to stop.', style: ink.copyWith(fontSize: 10)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// A speed test plan: a few minutes of steps aimed at one thing (the
/// camera swipe, Darkroom 98...), written in the repository so a new set of
/// measurements needs no new build. Plans are the `.json` files in
/// `assets/speed_plans/`: the phone lists the folder as it is on the
/// `speed-plan` branch (GitHub), else as built into the app.
///
/// A plan: {"name", "about", "steps": [...]}. A step: {"name", "do": [phases]
/// (SpeedTestRun._phaseFrom: "swipe", {"rest": 5}, {"tap": [x, y]}...),
/// "set": {settings by label: "no 3D": true, "3D scale": 0.6, "hide":
/// ["body.face"], "quality gpu": 3, "strong 120": true}, "classic": true
/// (Fancy graphics off), "repeat": 3, "settle": 2}. Everything set is put
/// back after the step.
class SpeedPlan {
  SpeedPlan._(this.name, this.about, this._steps, this.problems, {this.builtIn = false});

  final String name;

  /// What it's for, a line.
  final String about;
  final List<_Step> _steps;

  /// Loaded from the app itself (no connection, or GitHub didn't answer).
  final bool builtIn;

  /// How many steps it has.
  int get length => _steps.length;

  /// Lines of the plan that couldn't be used (shown before it runs).
  final List<String> problems;

  /// Phone Check's part of a run: the camera swipe and the corkboard.
  static final phoneCheck = parse('''
{"name": "Phone Check", "about": "The camera swipe and the corkboard.", "steps": [
  {"name": "camera rest", "do": [{"rest": 3}]},
  {"name": "camera swipe", "do": [{"swipe": {"times": 6}}]},
  {"name": "corkboard", "do": ["board in", "board scroll", "out"]}
]}''', builtIn: true);

  static const folder = 'assets/speed_plans';
  static const _api = 'https://api.github.com/repos/delectible/darkroom/contents/$folder?ref=speed-plan';

  /// About how long it takes, in minutes.
  int get minutes => (SpeedTestRun._secondsOf(_steps) / 60).ceil();

  /// Every plan, by name: the repository's (the `speed-plan` branch) if it
  /// answers, else the app's own. Plans that can't be read are left out,
  /// named in [unreadable].
  static Future<List<SpeedPlan>> loadAll({List<String>? unreadable}) async {
    final texts = await _fromGitHub().catchError((Object _) => <String, String>{});
    final builtIn = texts.isEmpty;
    if (builtIn) texts.addAll(await _fromApp());
    final plans = <SpeedPlan>[];
    for (final MapEntry(key: file, value: text) in texts.entries) {
      try {
        plans.add(parse(text, builtIn: builtIn));
      } catch (e) {
        unreadable?.add('$file: $e');
      }
    }
    plans.sort((a, b) => a.name.compareTo(b.name));
    return plans;
  }

  static Future<Map<String, String>> _fromGitHub() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    Future<String> get(String url) async {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) throw 'GitHub said ${res.statusCode}';
      return body;
    }

    try {
      final list = jsonDecode(await get(_api));
      if (list is! List) throw 'no folder';
      final files = [
        for (final f in list)
          if (f is Map && '${f['name']}'.endsWith('.json') && f['download_url'] is String)
            ('${f['name']}', f['download_url'] as String),
      ];
      // (a new address each time: the files are served through a cache)
      final t = DateTime.now().millisecondsSinceEpoch;
      final bodies = await Future.wait([for (final (_, url) in files) get('$url?t=$t')]);
      return {for (var i = 0; i < files.length; i++) files[i].$1: bodies[i]};
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, String>> _fromApp() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final files = manifest.listAssets().where((a) => a.startsWith('$folder/') && a.endsWith('.json'));
      return {for (final f in files) f.split('/').last: await rootBundle.loadString(f)};
    } catch (_) {
      return {};
    }
  }

  @visibleForTesting
  static SpeedPlan parse(String text, {bool builtIn = false}) {
    final raw = jsonDecode(text);
    if (raw is! Map || raw['steps'] is! List) throw 'the plan has no steps';
    final problems = <String>[];
    final steps = <_Step>[];
    for (final st in raw['steps'] as List) {
      if (st is! Map || st['name'] is! String) {
        problems.add('a step without a name');
        continue;
      }
      final name = st['name'] as String;
      final doing = st['do'];
      final phases = <_Phase>[];
      for (final d in doing is List ? doing : [doing ?? 'swipe']) {
        final p = SpeedTestRun._phaseFrom(d);
        if (p == null) {
          problems.add('$name: no phase ${jsonEncode(d)}');
        } else {
          phases.add(p);
        }
      }
      if (phases.isEmpty) continue;
      final set = st['set'];
      final values = <String, Object?>{};
      if (set is Map) {
        for (final MapEntry(:key, :value) in set.entries) {
          if (SpeedTestRun._known('$key', value)) {
            values['$key'] = value;
          } else {
            problems.add('$name: no setting "$key" = ${jsonEncode(value)}');
          }
        }
      }
      final repeat = st['repeat'] is int ? (st['repeat'] as int).clamp(1, 20) : 1;
      for (var r = 1; r <= repeat; r++) {
        steps.add(
          _Step(
            repeat == 1 ? name : '$name #$r',
            phases,
            numbers: values,
            classic: st['classic'] == true,
            settle: st['settle'] is num ? (st['settle'] as num).toDouble() : null,
            part: _Part.plan,
          ),
        );
      }
    }
    if (steps.isEmpty) throw 'none of the plan\'s steps can run';
    return SpeedPlan._(
      '${raw['name'] ?? 'unnamed'}',
      '${raw['about'] ?? ''}',
      steps,
      problems,
      builtIn: builtIn,
    );
  }
}
