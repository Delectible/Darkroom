import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_scene/scene.dart' as fs show takeMemoryReport;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../party/presentation/moderator_screen.dart';
import '../../../../core/app_info.dart';
import '../../../../core/device/battery.dart';
import '../../../../core/device/device_memory.dart';
import '../../../../core/processing/fe2/fe2_engine.dart';
import '../../../../core/processing/fe2/fe2_jank.dart';
import '../../../../core/diagnostics/crash_log.dart';
import '../../../../core/diagnostics/develop_stats.dart';
import '../../../../core/diagnostics/fps_meter.dart';
import '../../../../core/diagnostics/sample_feed.dart';
import '../../../../core/diagnostics/screenshot_hide.dart';
import '../../../../core/diagnostics/lag_watch.dart';
import '../../../../core/diagnostics/launch_timer.dart';
import '../../../../core/diagnostics/net_log.dart';
import '../../../../core/diagnostics/perf_recorder.dart';
import '../../../../core/diagnostics/phone_check.dart';
import '../../../../core/diagnostics/speed_test_run.dart';
import '../../../../core/diagnostics/speed_tests.dart';
import '../../../../core/performance/quality.dart';
import '../../../../core/monetization/allowance.dart';
import '../../../../core/monetization/pro.dart';
import '../../../../core/processing/capture_decode.dart';
import '../../../../core/processing/capture_processor.dart';
import '../../../../core/providers.dart';
import '../../../../core/skins/camera_skins.dart';
import '../../../../core/review/review_prompt.dart';
import '../../../camera/application/camera_session_controller.dart';
import '../../../studio/studio_readback_check.dart';
import '../../../camera/application/camera_ui_state.dart' show PrefKeys;
import '../../../cameras/domain/camera_spec.dart';
import '../../../camera/presentation/body_quality.dart';
import '../../../camera/presentation/whole_body.dart';
import '../../../settings/application/settings_controllers.dart';
import '../../../onboarding/onboarding_screen.dart';
import '../../application/sd_card_controller.dart';
import 'win98_display.dart';
import 'explorer_dialogs.dart';
import 'haptics_lab.dart';
import 'pixel_icons.dart';
import 'win98_widgets.dart';

/// One tool in the Debug window. [on] makes it a switch (shown On / Off).
class _Tool {
  const _Tool(this.icon, this.name, this.about, this.run, {this.on, this.opens = false});

  final PixelIcon icon;
  final String name;
  final String about;
  final Future<void> Function(BuildContext context, WidgetRef ref) run;
  final bool Function(WidgetRef ref)? on;

  /// Opens a window of its own (the button says Open, not Run).
  final bool opens;
}

/// Reads a provider (a widget's ref, or the app's container once the Debug
/// window has closed).
typedef _Read = T Function<T>(ProviderListenable<T> provider);

/// Debug > Speed Tests: (name, switch, what it does).
final _speedTests = <(String, ValueNotifier<bool>, String)>[
  (
    'No Viewfinder Look',
    SpeedTests.noLook,
    'The viewfinder shows the plain camera feed, without the film or digital look.',
  ),
  ('Grain at 12 fps', SpeedTests.slowGrain, 'Film grain moves 12 times a second instead of 24.'),
  (
    'Live Viewfinder in Swipes',
    SpeedTests.liveSwipe,
    'Swipes keep the camera running under the moving body (the old way) instead of a still viewfinder. '
        'Slower: on a Pixel the running camera holds the screen at 60 Hz.',
  ),
  (
    'No Strap in Swipes',
    SpeedTests.noStrap,
    'No hanging strap while you swipe (its rope is worked out every frame).',
  ),
  (
    'Cheaper 3D Edges',
    SpeedTests.cheapEdges,
    "The 3D camera's edges smoothed by a cheap filter (FXAA) instead of multisampling.",
  ),
  ('3D at 70%', SpeedTests.small3d, 'The 3D camera drawn at 70% of its size and scaled up.'),
];

final _tools = <_Tool>[
  _Tool(
    PixelIcon.info,
    'Phone Check',
    'After an update: about ${PhoneCheck.minutes} minutes, hands off, one report to copy. The camera swipe '
        'and the corkboard, the Decode Test, then ten made-up photos through the film engine: speeds, '
        'heat, memory and anything that fails. Nothing lands on the corkboard. It doesn\'t test the '
        'camera itself.',
    (context, ref) async {
      final go = await showWin98MessageBox(
        context,
        title: 'Phone Check',
        message:
            'Takes about ${PhoneCheck.minutes} minutes, longer on a slow phone. Turn battery saver off, '
            'put the phone down upright and leave the app open. The report is there to copy at the end.',
        icon: Win98MessageIcon.question,
        buttons: const ['Start', 'Cancel'],
      );
      if (go != 0 || !context.mounted) return;
      final container = ProviderScope.containerOf(context, listen: false);
      SpeedTestRun.header = () => _testHeader(container.read);
      final navigator = Navigator.of(context);
      final check = PhoneCheck();
      var open = false;
      unawaited(() async {
        final text = await check.run(
          navigator,
          showStatus: () {
            if (!navigator.mounted) return;
            open = true;
            unawaited(
              showPhoneCheckStatus(navigator.context, check).whenComplete(() {
                open = false;
                // (closed by hand; after the end it changes nothing)
                check.stop();
              }),
            );
          },
        );
        if (!navigator.mounted) return;
        if (open) navigator.pop();
        await _showResults(navigator.context, text, title: 'Phone Check Result');
      }());
    },
  ),
  _Tool(
    PixelIcon.views,
    'Run Speed Test',
    'The one to send: about ${SpeedTestRun.minutes} minutes, hands off. The app swipes between the cameras '
        'and through the corkboard and Darkroom 98 by itself, trying each speed setting in turn, with live '
        'numbers on top. At the end it shows a short result to copy and send. Every result is kept '
        '(Earlier Results), so closing the window loses nothing. Run Plan: a list of shorter tests, '
        'each aimed at one thing (the camera swipe, Darkroom 98...), loaded from the internet so '
        'they can change without an update.',
    (context, ref) async {
      final kept = await SpeedTestHistory.all();
      if (!context.mounted) return;
      final go = await showWin98MessageBox(
        context,
        title: 'Speed Test',
        message:
            'Takes about ${SpeedTestRun.minutes} minutes. Put the phone down upright (portrait, '
            'not sideways) and don\'t touch it: the app swipes and switches screens by itself. '
            'Turn battery saver off first. The panel at the top shows how long is left '
            '(tap it to stop).',
        icon: Win98MessageIcon.question,
        buttons: ['Start', 'Run Plan', if (kept.isNotEmpty) 'Earlier Results', 'Cancel'],
      );
      if (!context.mounted) return;
      if (go == 2 && kept.isNotEmpty) return _earlierResults(context, kept);
      if (go != 0 && go != 1) return;
      // Run Plan: the steps written in the repository for this round
      // (SpeedPlan), loaded now.
      SpeedPlan? plan;
      if (go == 1) {
        final unreadable = <String>[];
        final plans = await SpeedPlan.loadAll(unreadable: unreadable);
        if (!context.mounted) return;
        if (plans.isEmpty) {
          await showWin98MessageBox(
            context,
            title: 'Speed Test',
            message:
                'No test plans could be loaded.${unreadable.isEmpty ? '' : ' ${unreadable.join('; ')}.'}',
            icon: Win98MessageIcon.error,
            buttons: const ['OK'],
          );
          return;
        }
        plan = await _pickPlan(context, plans, unreadable);
        if (plan == null || !context.mounted) return;
        if (plan.problems.isNotEmpty) {
          final ok = await showWin98MessageBox(
            context,
            title: 'Speed Test Plan',
            message:
                'Some of "${plan.name}" can\'t run on this version and will be skipped: '
                '${plan.problems.join('; ')}.',
            icon: Win98MessageIcon.warning,
            buttons: const ['Start', 'Cancel'],
          );
          if (ok != 0 || !context.mounted) return;
        }
      }
      final container = ProviderScope.containerOf(context, listen: false);
      SpeedTestRun.header = () => _testHeader(container.read);
      final navigator = Navigator.of(context);
      unawaited(
        SpeedTestRun.run(
          navigator,
          plan: plan,
          done: (text) {
            final c = navigator.context;
            if (c.mounted) unawaited(_showResults(c, text));
          },
        ),
      );
    },
  ),
  _Tool(
    PixelIcon.views,
    'Quality Manager',
    'How much drawing this phone gets, steered by how its moving frames run: the steps taken on '
        'the graphics and processor sides, recent verdicts and every step. Step it by hand, turn it '
        'off, or reset it to full quality.',
    (context, _) => _qualityWindow(context),
  ),
  _Tool(
    PixelIcon.rabbit,
    'Darkroom Pro',
    'On: unlimited film and battery, as if Pro was bought. Off: the free version with its daily roll '
        'and battery. Only changes this phone.',
    (_, ref) => ref.read(proProvider.notifier).set(!ref.read(proProvider)),
    on: (ref) => ref.watch(proProvider),
  ),
  _Tool(
    PixelIcon.camera,
    'Party Roll Moderator',
    "Make this phone a moderator device (with the review page's key), then see and answer Party Roll "
        'reports here, with an alert for each. Once it is one: opens the reports.',
    (context, ref) => openModeration(context, ref),
    on: (ref) => ref.watch(partyModeratorProvider),
  ),
  _Tool(
    PixelIcon.camera,
    'Refill Film & Battery',
    "Gives the free version today's roll and a full battery again, as if it were tomorrow morning.",
    (context, ref) async {
      ref.read(allowanceProvider.notifier).refill();
      if (context.mounted) await _done(context, 'A fresh roll and a full battery are waiting.');
    },
  ),
  _Tool(
    PixelIcon.hourglass,
    'Darkroom Development',
    'On: film takes ${CameraSpec.defaultDevelopTime.inMinutes} minutes to develop (instant prints under a minute). '
        'Off: film develops instantly, and anything in the darkroom is finished now.',
    (_, ref) => ref
        .read(globalSettingsProvider.notifier)
        .setDarkroomEnabled(!ref.read(globalSettingsProvider).darkroomEnabled),
    on: (ref) => ref.watch(globalSettingsProvider).darkroomEnabled,
  ),
  _Tool(
    PixelIcon.views,
    'Performance Report',
    'Everything in one report to copy and send: this phone and its settings, the last launches step by '
        'step, every frame since the app started (by activity, with any Speed Tests on), the 3D camera\'s '
        'quality and memory. Clear starts a fresh recording.',
    (context, ref) => _perfReport(context, ref.read),
    opens: true,
  ),
  _Tool(
    PixelIcon.transfer,
    'Network Report',
    'Everything Party Roll asked the server, to copy and send: which address answered and how fast '
        '(and how much of that was the server), errors as the phone gave them, the race between the two '
        'addresses, pictures from the phone or fetched, the "Waiting on server" messages shown, invite '
        'steps, this phone\'s connection, and what is kept on the phone. The last launches are kept too. '
        'Clear starts afresh.',
    (context, _) => _netReport(context),
    opens: true,
  ),
  _Tool(
    PixelIcon.hourglass,
    'Development Stats',
    'How long film shots take to process on this phone, and how many missed their darkroom timer. '
        'All time, or since you last reset. Plus the cores at work right now.',
    (context, _) => showWin98Window<void>(
      context,
      title: 'Development Stats',
      width: 320,
      icon: const PixelIconView(PixelIcon.hourglass),
      builder: (context) => const _DevelopStatsView(),
    ),
    opens: true,
  ),
  _Tool(
    PixelIcon.imageFile,
    'Film Engine 2',
    'The film engine for photos (video stays on the old one): CPU (the default), GPU (Debug only, falls '
        'back to the CPU) or Off (the old engine). Every shot\'s path, exposure and light, the live light '
        'reading, the viewfinder\'s look, the GPU check and slow frames, kept across launches, to copy and send.',
    (context, _) => showWin98Window<void>(
      context,
      title: 'Film Engine 2',
      width: 340,
      icon: const PixelIconView(PixelIcon.imageFile),
      builder: (context) => const _Fe2View(),
    ),
    opens: true,
  ),
  _Tool(
    PixelIcon.camera,
    'Camera Log',
    'Recent camera session events: opens, closes, errors. Screenshot it when the viewfinder misbehaves.',
    (context, _) => showCameraLog(context),
    opens: true,
  ),
  _Tool(
    PixelIcon.imageFile,
    'Picture Readback Test',
    'Makes pictures the ways the Studio and Photo Room do (drawn, from your photos, from the screen) and '
        'reads them back from the graphics chip, counting any that come back '
        'as coloured snow (what some saved cards and flip books were). Takes a few seconds; the result is '
        'copied, to paste into a message.',
    (context, ref) async {
      final report = await studioReadbackReport(
        photos: [
          for (final m in ref.read(cDriveFilesProvider).where((m) => !m.isVideo).take(6)) ?m.outputPath,
        ],
        screen: context.findAncestorRenderObjectOfType<RenderRepaintBoundary>(),
        screenRatio: MediaQuery.devicePixelRatioOf(context),
      );
      await Clipboard.setData(ClipboardData(text: report));
      if (!context.mounted) return;
      await showWin98MessageBox(context, title: 'Picture Readback Test', message: '$report\n\n(Copied.)');
    },
  ),
  _Tool(
    PixelIcon.error,
    'Crash Reports',
    'Crashes kept on this phone, newest first. Copy them into a message.',
    (context, _) => showCrashReports(context),
    opens: true,
  ),
  _Tool(
    PixelIcon.rabbit,
    'Welcome Tour',
    'Plays the first-run tour now, exactly as a new user sees it.',
    (context, _) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => OnboardingScreen(onDone: () => Navigator.of(context).pop()),
      ),
    ),
  ),
  _Tool(
    PixelIcon.question,
    'Tour On Next Start',
    'Forgets that the tour was seen, so it opens the next time the app starts from scratch.',
    (context, ref) async {
      await ref.read(sharedPrefsProvider).remove(PrefKeys.onboarded);
      if (context.mounted) await _done(context, 'The tour will show on the next start.');
    },
  ),
  _Tool(
    PixelIcon.hourglass,
    'Develop Everything Now',
    'Every print and reel still in the darkroom is finished at once.',
    (context, ref) async {
      await ref.read(darkroomEngineProvider).developEverythingNow();
      if (context.mounted) await _done(context, 'The darkroom is empty. Everything is on the corkboard.');
    },
  ),
  _Tool(
    PixelIcon.views,
    'FPS Counter',
    'Frames drawn per second, live, with the last 15 seconds as a chart and the slowest recent frame. '
        'Flutter only draws when something changes; the counter itself redraws 4 times a second, so a '
        'still screen reads about 4.',
    (_, ref) async => ref.read(fpsMeterProvider.notifier).toggle(),
    on: (ref) => ref.watch(fpsMeterProvider),
  ),
  _Tool(
    PixelIcon.imageFile,
    'Hide Photos',
    'A Hide button on the corkboard and in the Darkroom 98 toolbar: press it, tap the photos to hide, press it '
        'again and they are left out, for clean screenshots. Turning this off shows everything again.',
    (_, ref) async {
      ref.read(hidePhotosButtonProvider.notifier).toggle();
      if (ref.read(hideModeProvider)) ref.read(hideModeProvider.notifier).toggle();
    },
    on: (ref) => ref.watch(hidePhotosButtonProvider),
  ),
  _Tool(
    PixelIcon.camera,
    'Sample Viewfinder',
    'Photo viewers (corkboard and C:) get a "Use in viewfinder" button: the camera then shows that picture '
        'instead of the live feed, for screen recordings. Turning this off goes back to the live camera.',
    (_, ref) async {
      ref.read(sampleFeedButtonProvider.notifier).toggle();
      if (!ref.read(sampleFeedButtonProvider)) ref.read(sampleFeedProvider.notifier).use(null);
    },
    on: (ref) => ref.watch(sampleFeedButtonProvider),
  ),
  _Tool(
    PixelIcon.views,
    'Lag Prompt',
    'Shows the "Things feeling slow?" sheet now (normally once, only if the 3D cameras keep the screen under '
        '20 fps for a while); Smooth it out turns Fancy graphics off.',
    (context, ref) async {
      if (await showLagSheet(context)) await ref.read(globalSettingsProvider.notifier).setControls3d(false);
    },
  ),
  _Tool(
    PixelIcon.hourglass,
    'Slow Motion',
    'Every animation runs 5x slower: swaps, slide-ins, the shutter. Good for checking how they move.',
    (_, _) async => timeDilation = timeDilation == 1 ? 5 : 1,
    on: (_) => timeDilation != 1,
  ),
  _Tool(
    PixelIcon.rabbit,
    'Rating Prompt',
    'Shows the "Give us a shoutout!" sheet now (normally once, after the 5th launch and the 10th developed '
        "print); Yea! asks the store for its prompt. Google only shows that to installs from Play; Apple never "
        'shows it in TestFlight.',
    (context, _) => ReviewPrompt.ask(context),
  ),
  _Tool(
    PixelIcon.camera,
    'Unlock All Skins',
    'Every camera skin owned (or none again, game progress kept).',
    (_, ref) async {
      final n = ref.read(unlockedSkinsProvider.notifier);
      ref.read(unlockedSkinsProvider).isEmpty ? await n.unlockAll() : await n.lockAll();
    },
    on: (ref) => ref.watch(unlockedSkinsProvider).isNotEmpty,
  ),
  _Tool(
    PixelIcon.joystick,
    'Haptics Lab',
    'Every haptic moment (shutters, dials, film advance...) with a play button, and a test dial. The '
        'patterns load from the internet, so they can be tuned without an update.',
    (context, _) => showHapticsLab(context),
  ),
  _Tool(PixelIcon.warning, 'Test Crash', 'Throws a harmless error, to check that Crash Reports catches it.', (
    context,
    _,
  ) async {
    scheduleMicrotask(() => throw StateError('Test crash from the Debug window'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (context.mounted) await _done(context, 'Thrown. It should be at the top of Crash Reports.');
  }),
  for (final (name, flag, about) in _speedTests)
    _Tool(
      PixelIcon.views,
      name,
      '$about Frames are labelled [${SpeedTests.nameOf(flag)}] in the Performance Report. Resets when the app restarts.',
      (_, _) async => flag.value = !flag.value,
      on: (_) => flag.value,
    ),
];

/// Debug > Performance Report: the phone, the launches, the frames, the 3D
/// camera and memory, in one text to copy.
Future<void> _perfReport(BuildContext context, _Read read) async {
  final (battery, state) = await (Battery.level(), _phoneState()).wait;
  if (!context.mounted) return;
  String all() => [
    _phoneReport(read, battery, state),
    PerfRecorder.report(),
    LaunchTimer.report(),
    'QUALITY MANAGER\n${Quality.report()}',
    '3D QUALITY\n${BodyQuality.report()}',
    'MEMORY\n${_memoryReport(read)}',
  ].join('\n\n');
  await showWin98Window<void>(
    context,
    title: 'Performance Report - Notepad',
    width: 340,
    icon: const PixelIconView(PixelIcon.info),
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final text = all();
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: Win98Bevel(
                  style: BevelStyle.sunken,
                  color: W98.white,
                  padding: const EdgeInsets.all(6),
                  child: SingleChildScrollView(child: Text(text, style: W98.text.copyWith(fontSize: 10))),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Win98Button(
                    minWidth: 64,
                    onPressed: () {
                      PerfRecorder.clear();
                      setState(() {});
                    },
                    child: const Text('Clear'),
                  ),
                  const SizedBox(width: 6),
                  Win98Button(
                    minWidth: 64,
                    onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: text))),
                    child: const Text('Copy'),
                  ),
                  const SizedBox(width: 6),
                  Win98Button(
                    minWidth: 64,
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('OK'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Debug > Network Report (NetLog): Party Roll's requests, in one text to copy.
Future<void> _netReport(BuildContext context) async {
  var text = await NetLog.report();
  if (!context.mounted) return;
  await showWin98Window<void>(
    context,
    title: 'Network Report - Notepad',
    width: 340,
    icon: const PixelIconView(PixelIcon.transfer),
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Future<void> again({bool clear = false}) async {
          if (clear) await NetLog.clear();
          text = await NetLog.report();
          if (context.mounted) setState(() {});
        }

        return Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: Win98Bevel(
                  style: BevelStyle.sunken,
                  color: W98.white,
                  padding: const EdgeInsets.all(6),
                  child: SingleChildScrollView(child: Text(text, style: W98.text.copyWith(fontSize: 10))),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Win98Button(
                    minWidth: 60,
                    onPressed: () => unawaited(again(clear: true)),
                    child: const Text('Clear'),
                  ),
                  const SizedBox(width: 6),
                  Win98Button(
                    minWidth: 60,
                    onPressed: () => unawaited(again()),
                    child: const Text('Refresh'),
                  ),
                  const SizedBox(width: 6),
                  Win98Button(
                    minWidth: 60,
                    onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: text))),
                    child: const Text('Copy'),
                  ),
                  const SizedBox(width: 6),
                  Win98Button(
                    minWidth: 60,
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('OK'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// The phone's model, heat, battery saver, refresh rate and free memory, as
/// one line (Android: darkroom/display; iPhone: darkroom/device). Never
/// throws; "?" for what the phone won't say.
Future<String> _phoneState() async {
  Future<Object?> call(String channel, String method) async {
    try {
      return await MethodChannel(channel).invokeMethod<Object?>(method).timeout(const Duration(seconds: 2));
    } catch (_) {
      return null;
    }
  }

  if (Platform.isAndroid) {
    final (model, state, hz) = await (
      call('darkroom/display', 'device'),
      call('darkroom/display', 'deviceState'),
      call('darkroom/display', 'displayHz'),
    ).wait;
    return '${model ?? '?'}; ${state is Map ? SpeedTestRun.stateLine(state) : 'state ?'}; '
        'drawing at ${hz is num ? hz.round() : '?'} Hz now';
  }
  if (Platform.isIOS) {
    final m = await call('darkroom/device', 'state');
    if (m is! Map) return 'state ?';
    const heat = ['nominal', 'fair', 'serious', 'critical'];
    final t = m['thermal'];
    return '${m['model'] ?? '?'}; low power ${m['lowPower'] == true ? 'ON' : 'off'}, '
        'heat ${t is int && t >= 0 && t < heat.length ? heat[t] : '?'}, '
        'free RAM for the app ${m['freeMb'] ?? '?'} MB, '
        'screen max ${m['maxHz'] ?? '?'} Hz';
  }
  return '';
}

String _phoneReport(_Read read, int? battery, String state) {
  final settings = read(globalSettingsProvider);
  final preview = read(cameraSessionProvider).controller?.value.previewSize;
  return [
    'PHONE',
    '${AppInfo.name} ${AppInfo.version}, ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    state,
    'RAM ${DeviceMemory.gb?.toStringAsFixed(1) ?? '?'} GB${DeviceMemory.low ? ' (low: lighter settings)' : ''}, '
        '${Platform.numberOfProcessors} cores, battery ${battery == null ? '?' : '$battery%'}',
    'Fancy graphics ${settings.controls3d ? 'on' : 'off'}, performance mode ${settings.performance ? 'on' : 'off'}, '
        'screen: ${PerfRecorder.screen}',
    'Camera stream: ${preview == null ? 'closed' : '${preview.width.round()} x ${preview.height.round()}'}',
    'Prints and reels: ${read(filmItemsProvider).value?.length ?? '?'}, '
        'SD card files: ${read(sdCardFilesProvider).length}, crash reports: ${CrashLog.reports.length}',
  ].join('\n');
}

String _memoryReport(_Read read) {
  final cache = PaintingBinding.instance.imageCache;
  String mb(int b) => (b / (1 << 20)).toStringAsFixed(1);
  final b = StringBuffer()
    ..writeln('Prints developing at once: up to ${CaptureProcessor.maxWorkers}')
    ..writeln(
      'Picture cache: ${cache.currentSize} pictures, ${mb(cache.currentSizeBytes)} of '
      '${mb(cache.maximumSizeBytes)} MB',
    )
    ..writeln()
    ..writeln('3D cameras:');
  final art = read(wholeArtProvider).value;
  for (final MapEntry(key: mode, value: body) in (art?.bodies ?? const <AppMode, WholeBody>{}).entries) {
    final live = body.live;
    b.writeln(
      live == null
          ? '  ${mode.name}: not loaded'
          : '  ${mode.name}: ${mb(live.textureBytes())} MB of textures (skin ${live.finish}; '
                '${live.textureFormats()})',
    );
  }
  b.writeln(_compressionSupport());
  b.writeln('Engine caches:');
  try {
    b.writeln(fs.takeMemoryReport());
  } catch (e) {
    b.writeln('  not loaded ($e)');
  }
  return b.toString();
}

/// Debug > Film Engine 2: the switch, the GPU check and the last shots.
class _Fe2View extends StatefulWidget {
  const _Fe2View();

  @override
  State<_Fe2View> createState() => _Fe2ViewState();
}

class _Fe2ViewState extends State<_Fe2View> {
  bool _busy = false;
  var _tab = Fe2Section.shots;

  /// The Memory Test's text while it runs and after (null: the tab).
  String? _test;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    // (the queue and the viewfinder's light are live)
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _work(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _button(String label, VoidCallback? onPressed) => Padding(
    padding: const EdgeInsets.only(left: 6),
    child: Win98Button(minWidth: 56, onPressed: onPressed, child: Text(label)),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Fe2Engine.changed,
      builder: (context, _, _) {
        final text = _test ?? Fe2Engine.report(_tab);
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                runSpacing: 6,
                children: [
                  for (final m in const [Fe2Mode.cpu, Fe2Mode.gpu, Fe2Mode.off]) ...[
                    Win98Button(
                      minWidth: 56,
                      onPressed: () async {
                        await Fe2Engine.setMode(m);
                        Fe2Engine.changed.value++;
                      },
                      child: Text(Fe2Engine.mode == m ? '[${m.label}]' : m.label),
                    ),
                    const SizedBox(width: 6),
                  ],
                  // (how the CPU makes a print: tap to change)
                  Win98Button(
                    minWidth: 64,
                    onPressed: () async {
                      const ways = Fe2CpuWay.values;
                      await Fe2Engine.setCpuWay(ways[(Fe2Engine.cpuWay.index + 1) % ways.length]);
                      Fe2Engine.changed.value++;
                    },
                    child: Text(Fe2Engine.cpuWay.label),
                  ),
                  const SizedBox(width: 6),
                  // (who decodes a capture: tap to change)
                  Win98Button(
                    minWidth: 64,
                    onPressed: () async {
                      const ways = DecodeWay.values;
                      await Fe2Engine.setDecodeWay(ways[(Fe2Engine.decodeWay.index + 1) % ways.length]);
                      Fe2Engine.changed.value++;
                    },
                    child: Text(Fe2Engine.decodeWay.label),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Win98TabStrip(
                tabs: [for (final t in Fe2Section.values) Win98Tab(t.label)],
                selected: _tab.index,
                onSelect: (i) => setState(() {
                  _tab = Fe2Section.values[i];
                  _test = null;
                }),
              ),
              Win98Bevel(
                style: BevelStyle.window,
                padding: const EdgeInsets.all(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 120, maxHeight: 260),
                  child: SingleChildScrollView(child: Text(text, style: W98.text.copyWith(fontSize: 10))),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                runSpacing: 6,
                children: [
                  if (_tab == Fe2Section.shots)
                    _button('Clear', _busy ? null : () => unawaited(_work(Fe2Engine.clearLog))),
                  if (_tab == Fe2Section.light)
                    _button(
                      _busy ? 'Reading...' : 'Read Now',
                      _busy ? null : () => unawaited(_work(Fe2Engine.readLight)),
                    ),
                  if (_tab == Fe2Section.engine) ...[
                    _button(
                      _busy && _test == null ? 'Checking...' : 'Check GPU',
                      _busy ? null : () => unawaited(_work(Fe2Engine.recheck)),
                    ),
                    if (_test == null)
                      _button(
                        'Decode Test',
                        _busy
                            ? null
                            : () {
                                _test = 'Decode Test: running (a few seconds)...';
                                unawaited(
                                  _work(() async {
                                    final r = await Fe2Engine.decodeTest();
                                    if (mounted) setState(() => _test = 'Decode Test\n$r');
                                  }),
                                );
                              },
                      ),
                    _button(
                      _test != null && !_busy ? 'Back' : 'Memory Test',
                      _busy
                          ? null
                          : () {
                              if (_test != null) return setState(() => _test = null);
                              _test = 'Memory Test: running (about a minute; keep the app open)...';
                              unawaited(
                                _work(() async {
                                  final r = await Fe2Engine.memoryTest((t) {
                                    if (mounted) setState(() => _test = 'Memory Test: $t...');
                                  });
                                  if (mounted) setState(() => _test = r);
                                }),
                              );
                            },
                    ),
                  ],
                  if (_tab == Fe2Section.frames)
                    _button('Clear', () {
                      Fe2Jank.clear();
                      setState(() {});
                    }),
                  _button(
                    'Copy All',
                    () => unawaited(Clipboard.setData(ClipboardData(text: _test ?? Fe2Engine.report()))),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DevelopStatsView extends ConsumerStatefulWidget {
  const _DevelopStatsView();

  @override
  ConsumerState<_DevelopStatsView> createState() => _DevelopStatsViewState();
}

class _DevelopStatsViewState extends ConsumerState<_DevelopStatsView> {
  int _tab = 0;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    // The queue lines are live.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  static String _secs(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

  String _text(DevelopTally t) {
    final p = ref.read(captureProcessorProvider);
    final n = t.shots, ok = n - t.late;
    String pct(int v) => n == 0 ? '-' : '${(100 * v / n).toStringAsFixed(0)}%';
    final d = t.since;
    return [
      if (_tab == 1) 'Since ${d.day}/${d.month} ${d.hour}:${d.minute.toString().padLeft(2, '0')}',
      'Film shots developed: $n',
      'On time: $ok (${pct(ok)})',
      'Missed the timer: ${t.late} (${pct(t.late)})',
      if (t.late > 0) 'Average delay when late: ${_secs(t.lateMs ~/ t.late)}',
      'Average processing: ${n == 0 ? '-' : _secs(t.workMs ~/ n)}',
      'Average shot to print: ${n == 0 ? '-' : _secs(t.totalMs ~/ n)}',
      'Longest queue: ${t.maxQueue} waiting',
      '',
      'Cores: ${Platform.numberOfProcessors}, RAM: ${DeviceMemory.gb?.toStringAsFixed(1) ?? '?'} GB, '
          'developing on up to ${CaptureProcessor.maxWorkers}',
      'Now: ${p.busy} developing, ${p.waiting} waiting',
      if (t.shots >= DevelopStats.minShots && t.lateShare > DevelopStats.warnShare)
        'Over ${(DevelopStats.warnShare * 100).round()}% late: this phone is the bottleneck.',
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final stats = ref.read(developStatsProvider);
    final text = _text(_tab == 0 ? stats.allTime : stats.recent);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Win98TabStrip(
            tabs: const [Win98Tab('All Time'), Win98Tab('Since Reset')],
            selected: _tab,
            onSelect: (i) => setState(() => _tab = i),
          ),
          Win98Bevel(
            style: BevelStyle.window,
            padding: const EdgeInsets.all(8),
            child: Text(text, style: W98.text.copyWith(fontSize: 10)),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_tab == 1) ...[
                Win98Button(
                  minWidth: 64,
                  onPressed: () async {
                    await stats.clearRecent();
                    if (mounted) setState(() {});
                  },
                  child: const Text('Reset'),
                ),
                const SizedBox(width: 6),
              ],
              Win98Button(
                minWidth: 64,
                onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: text))),
                child: const Text('Copy'),
              ),
              const SizedBox(width: 6),
              Win98Button(
                minWidth: 64,
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _done(BuildContext context, String text) =>
    showWin98MessageBox(context, title: 'Debug', message: text);

/// Help > Debug: a scrolling list of developer tools (room for more), the
/// picked one's description, and Run. Double-tap a tool to run it.
/// The Debug password comes from the build (CI secret `DEBUG_PASSWORD`),
/// never from the source, and only as a salted hash (`--dart-define
/// DEBUG_KEY`), so the app itself doesn't hold it. Without one the window
/// stays shut. Asked for once on a phone: after that it opens straight
/// away (until the password changes).
class DebugGate {
  const DebugGate._();

  static String key = const String.fromEnvironment('DEBUG_KEY');
  static bool unlocked = false;

  static String hashOf(String password) => sha256.convert(utf8.encode('darkroom-debug:$password')).toString();

  static bool accepts(String typed) => key.isNotEmpty && hashOf(typed.trim()) == key.toLowerCase();
}

Future<void> showDebugMenu(BuildContext context) async {
  final container = ProviderScope.containerOf(context);
  SharedPreferencesWithCache? prefs;
  try {
    prefs = container.read(sharedPrefsProvider);
  } catch (_) {
    // (none in widget tests: asked each time)
  }
  // (remembered as the key it was opened with: a new password asks again)
  if (DebugGate.key.isNotEmpty && prefs?.getString(PrefKeys.debugUnlocked) == DebugGate.key) {
    DebugGate.unlocked = true;
  }
  if (!DebugGate.unlocked) {
    final typed = await _askPassword(context);
    if (typed == null || !context.mounted) return;
    if (!DebugGate.accepts(typed)) {
      await showWin98MessageBox(
        context,
        title: 'Debug',
        message: 'Incorrect password.',
        icon: Win98MessageIcon.error,
      );
      return;
    }
    DebugGate.unlocked = true;
    await prefs?.setString(PrefKeys.debugUnlocked, DebugGate.key);
  }
  if (!context.mounted) return;
  await showWin98Window<void>(
    context,
    title: 'Debug',
    width: 320,
    icon: const PixelIconView(PixelIcon.computer),
    builder: (context) => const _DebugMenu(),
  );
}

Future<String?> _askPassword(BuildContext context) {
  final ctrl = TextEditingController();
  return showWin98Window<String>(
    context,
    title: 'Enter Password',
    width: 300,
    icon: const PixelIconView(PixelIcon.computer),
    builder: (context) => Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Type the password for the Debug tools.'),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('Password:  '),
              Expanded(
                child: Win98Bevel(
                  style: BevelStyle.sunken,
                  color: W98.window,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: TextField(
                    controller: ctrl,
                    autofocus: true,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: W98.text,
                    cursorColor: W98.windowInk,
                    decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                    onSubmitted: (v) => Navigator.of(context).pop(v),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Win98Button(
                minWidth: 76,
                onPressed: () => Navigator.of(context).pop(ctrl.text),
                child: const Text('OK'),
              ),
              const SizedBox(width: 6),
              Win98Button(
                minWidth: 76,
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _DebugMenu extends ConsumerStatefulWidget {
  const _DebugMenu();

  @override
  ConsumerState<_DebugMenu> createState() => _DebugMenuState();
}

/// The Debug window's folders, in order, and the tools in each (by name).
/// A tool left out lands in Other.
final _groups = <(String, List<String>)>[
  (
    'Performance',
    ['Phone Check', 'Run Speed Test', 'Performance Report', 'Quality Manager', 'FPS Counter', 'Slow Motion'],
  ),
  ('Darkroom', ['Darkroom Development', 'Develop Everything Now', 'Development Stats', 'Film Engine 2']),
  ('Pro & Unlocks', ['Darkroom Pro', 'Refill Film & Battery', 'Unlock All Skins']),
  ('Party Roll', ['Network Report', 'Party Roll Moderator']),
  ('Speed Test Switches', [for (final (name, _, _) in _speedTests) name]),
  ('Diagnostics', ['Camera Log', 'Picture Readback Test', 'Crash Reports', 'Test Crash', 'Haptics Lab']),
  ('Marketing', ['Sample Viewfinder', 'Hide Photos']),
  ('First Run & Prompts', ['Welcome Tour', 'Tour On Next Start', 'Rating Prompt', 'Lag Prompt']),
];

/// Folder name -> indexes into [_tools].
final Map<String, List<int>> _folders = () {
  final out = <String, List<int>>{};
  final placed = <int>{};
  for (final (name, tools) in _groups) {
    final ids = [
      for (final t in tools)
        if (_tools.indexWhere((x) => x.name == t) case final i when i >= 0) i,
    ];
    out[name] = ids;
    placed.addAll(ids);
  }
  final rest = [
    for (var i = 0; i < _tools.length; i++)
      if (!placed.contains(i)) i,
  ];
  if (rest.isNotEmpty) out['Other'] = rest;
  return out;
}();

class _DebugMenuState extends ConsumerState<_DebugMenu> {
  final _scroll = ScrollController();
  final _aboutScroll = ScrollController();
  (int?, String?) _shown = (null, null);

  /// The picked tool (index into [_tools]), or a folder ([_folder]).
  int? _picked;
  String? _folder;

  /// (Performance open from the start: the speed test is the first thing there)
  final _open = <String>{'Performance'};

  @override
  void dispose() {
    _scroll.dispose();
    _aboutScroll.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final i = _picked;
    if (i == null) return;
    await _tools[i].run(context, ref);
    if (mounted) setState(() {}); // switches show their new state
  }

  void _toggle(String folder) => setState(() {
    _folder = folder;
    _picked = null;
    if (!_open.remove(folder)) _open.add(folder);
  });

  Widget _row({
    required bool picked,
    required double indent,
    required List<Widget> children,
    VoidCallback? onTap,
    VoidCallback? onDoubleTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: SizedBox(
        height: 26,
        child: Row(
          children: [
            SizedBox(width: indent),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                color: picked ? W98.navy : null,
                child: Row(children: children),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked;
    final tool = picked == null ? null : _tools[picked];
    final on = tool?.on?.call(ref);
    final rows = <Widget>[];
    for (final MapEntry(key: name, value: ids) in _folders.entries) {
      final open = _open.contains(name);
      final sel = _folder == name && picked == null;
      rows.add(
        _row(
          picked: sel,
          indent: 0,
          onTap: () => _toggle(name),
          children: [
            _PlusBox(open: open),
            const SizedBox(width: 4),
            PixelIconView(open ? PixelIcon.folderOpen : PixelIcon.folder),
            const SizedBox(width: 6),
            Expanded(
              child: Text(name, style: W98.text.copyWith(color: sel ? W98.selectInk : W98.windowInk)),
            ),
          ],
        ),
      );
      if (!open) continue;
      for (final i in ids) {
        final t = _tools[i];
        final sel = i == picked;
        final state = t.on?.call(ref);
        rows.add(
          _row(
            picked: sel,
            indent: 24,
            onTap: () => setState(() {
              _picked = i;
              _folder = name;
            }),
            onDoubleTap: () {
              setState(() => _picked = i);
              unawaited(_run());
            },
            children: [
              PixelIconView(t.icon),
              const SizedBox(width: 6),
              Expanded(
                child: Text(t.name, style: W98.text.copyWith(color: sel ? W98.selectInk : W98.windowInk)),
              ),
              if (state != null)
                Text(state ? 'On' : 'Off', style: W98.text.copyWith(color: sel ? W98.white : W98.shadow)),
            ],
          ),
        );
      }
    }
    final folderTools = _folder == null ? const <int>[] : _folders[_folder]!;
    if ((_picked, _folder) != _shown) {
      _shown = (_picked, _folder);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_aboutScroll.hasClients) _aboutScroll.jumpTo(0);
      });
    }
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Tools:'),
          const SizedBox(height: 4),
          Win98Bevel(
            style: BevelStyle.sunken,
            color: W98.white,
            child: SizedBox(
              height: 220,
              child: Win98Scrollbar(
                controller: _scroll,
                child: ListView(controller: _scroll, padding: const EdgeInsets.all(2), children: rows),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Win98GroupBox(
            label: tool?.name ?? _folder ?? 'Debug',
            // Long descriptions scroll (back to the top for each pick).
            child: SizedBox(
              height: 60,
              child: Win98Scrollbar(
                controller: _aboutScroll,
                child: SingleChildScrollView(
                  controller: _aboutScroll,
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    tool?.about ??
                        (_folder == null
                            ? 'Open a folder to see its tools.'
                            : [for (final i in folderTools) _tools[i].name].join(', ')),
                    style: W98.text.copyWith(fontSize: 11),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Win98Button(
                minWidth: 76,
                onPressed: tool == null
                    ? (_folder == null ? null : () => _toggle(_folder!))
                    : () => unawaited(_run()),
                child: Text(
                  tool == null
                      ? (_folder != null && _open.contains(_folder) ? 'Collapse' : 'Expand')
                      : on == null
                      ? (tool.opens ? 'Open' : 'Run')
                      : (on ? 'Turn Off' : 'Turn On'),
                ),
              ),
              const SizedBox(width: 6),
              Win98Button(
                minWidth: 76,
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The tree's [+] / [-] box.
class _PlusBox extends StatelessWidget {
  const _PlusBox({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(9, 9), painter: _PlusPainter(open, W98.shadow, W98.windowInk));
}

class _PlusPainter extends CustomPainter {
  _PlusPainter(this.open, this.frame, this.ink);

  final bool open;
  final Color frame, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final f = Paint()
      ..color = frame
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(const Rect.fromLTWH(0.5, 0.5, 8, 8), f);
    final p = Paint()..color = ink;
    canvas.drawRect(const Rect.fromLTWH(2, 4, 5, 1), p);
    if (!open) canvas.drawRect(const Rect.fromLTWH(4, 2, 1, 5), p);
  }

  @override
  bool shouldRepaint(_PlusPainter old) => old.open != open || old.frame != frame || old.ink != ink;
}

/// Which block-compressed texture families this phone's GPU reports (the 3D
/// textures load as the first of ASTC / BC / ETC2 it has, else rgba8).
String _compressionSupport() {
  try {
    final c = gpu.gpuContext;
    String yes(bool v) => v ? 'yes' : 'no';
    return 'GPU texture compression: '
        'ASTC ${yes(c.supportsTextureCompression(gpu.TextureCompressionFamily.astc))} '
        '(format ${yes(c.supportsTextureFormat(gpu.PixelFormat.astc4x4LDR))}), '
        'BC ${yes(c.supportsTextureCompression(gpu.TextureCompressionFamily.bc))}, '
        'ETC2 ${yes(c.supportsTextureCompression(gpu.TextureCompressionFamily.etc2))}';
  } catch (e) {
    return 'GPU texture compression: unknown ($e)';
  }
}

/// The speed test's own header lines: the app, Fancy graphics, the 3D
/// textures (format and size) and what compression the GPU offers.
/// Debug > Performance > Quality Manager.
Future<void> _qualityWindow(BuildContext context) => showWin98Window<void>(
  context,
  title: 'Quality Manager',
  width: 360,
  icon: const PixelIconView(PixelIcon.views),
  builder: (context) => StatefulBuilder(
    builder: (context, setState) {
      Widget button(String label, VoidCallback onPressed) =>
          Win98Button(minWidth: 64, onPressed: () => setState(onPressed), child: Text(label));
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: Win98Bevel(
                style: BevelStyle.sunken,
                color: W98.white,
                padding: const EdgeInsets.all(6),
                child: SingleChildScrollView(
                  child: Text(Quality.report(), style: W98.text.copyWith(fontSize: 10)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                button('GPU step', () => Quality.stepDown(gpuSide: true)),
                button('UI step', () => Quality.stepDown(gpuSide: false)),
                button('Step up', Quality.stepUp),
                button(Quality.auto ? 'Auto: on' : 'Auto: off', () => Quality.auto = !Quality.auto),
                button('Reset', Quality.reset),
                Win98Button(
                  minWidth: 64,
                  onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: Quality.report()))),
                  child: const Text('Copy'),
                ),
                Win98Button(
                  minWidth: 64,
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  ),
);

String _testHeader(_Read read) {
  final art = read(wholeArtProvider).value;
  final tex = [
    for (final MapEntry(key: mode, value: body) in (art?.bodies ?? const <AppMode, WholeBody>{}).entries)
      if (body.live case final live?)
        '${mode.name} ${(live.textureBytes() / (1 << 20)).round()} MB (${live.textureFormats()})',
  ];
  return [
    '${AppInfo.name} ${AppInfo.version}, RAM ${DeviceMemory.gb?.toStringAsFixed(1) ?? '?'} GB'
        '${DeviceMemory.low ? ' (low)' : ''}, fancy graphics ${read(globalSettingsProvider).controls3d ? 'on' : 'off'}',
    '3D textures: ${tex.isEmpty ? 'not loaded' : tex.join('; ')}',
    'swipe viewfinder: ${SpeedTests.liveSwipe.value ? 'live (switch)' : 'still'}',
    'darkroom 98: ${switch (Win98Display.current.value) {
      final d => '${d.crt ? 'CRT' : 'flat panel'}, ${d.res.label}, ${d.tint.name}'
          '${d.matrix == null ? '' : ', colour filter'}',
    }}, view ${read(explorerPrefsProvider).view.name}',
    Quality.line,
    'camera stream: ${switch (read(cameraSessionProvider).controller?.value.previewSize) {
      final s? => '${s.width.round()}x${s.height.round()}',
      null => 'closed',
    }}',
    _compressionSupport().replaceFirst('GPU texture compression: ', 'GPU compression: '),
  ].join('\n');
}

/// Run Plan: the test plans to choose from (SpeedPlan), each a button
/// with how long it takes and what it's for. Null if none was chosen.
Future<SpeedPlan?> _pickPlan(
  BuildContext context,
  List<SpeedPlan> plans,
  List<String> unreadable,
) => showWin98Window<SpeedPlan>(
  context,
  title: 'Test Plans',
  width: 320,
  icon: const PixelIconView(PixelIcon.views),
  builder: (context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${plans.first.builtIn ? 'The plans built into this version (GitHub didn\'t answer)' : 'The latest plans'}. '
          'Put the phone down upright and don\'t touch it once one starts.',
          style: W98.text,
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in plans)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Win98Button(
                      onPressed: () => Navigator.of(context).pop(p),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${p.name}, ~${p.minutes} min',
                              style: W98.text.copyWith(fontWeight: FontWeight.bold),
                            ),
                            if (p.about.isNotEmpty) Text(p.about, style: W98.text),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (unreadable.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Not readable: ${unreadable.join('; ')}', style: W98.text),
        ],
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: Win98Button(
            minWidth: 64,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
      ],
    ),
  ),
);

/// The kept speed test results, newest first: tap one to see and copy it.
Future<void> _earlierResults(BuildContext context, List<({DateTime at, String text})> kept) =>
    showWin98Window<void>(
      context,
      title: 'Earlier Results',
      width: 320,
      icon: const PixelIconView(PixelIcon.info),
      builder: (context) => Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('The last ${SpeedTestHistory.keep} speed tests, newest first.', style: W98.text),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final r in kept)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Win98Button(
                          onPressed: () => _showResults(context, r.text),
                          child: Text(
                            _resultLabel(r.at, r.text),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Win98Button(
                minWidth: 64,
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );

/// "3 Dec 14:05, 2.5.14, 9 min" (from the result's own first lines).
String _resultLabel(DateTime at, String text) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int v) => v.toString().padLeft(2, '0');
  final version = RegExp(r'Darkroom (\d+\.\d+\.\d+)').firstMatch(text)?.group(1);
  final secs = int.tryParse(
    RegExp(r'(?:SPEED TEST|PHONE CHECK)[^,]*, (\d+)s').firstMatch(text)?.group(1) ?? '',
  );
  return [
    if (text.startsWith('DARKROOM PHONE CHECK')) 'Phone Check',
    '${at.day} ${months[at.month - 1]} ${two(at.hour)}:${two(at.minute)}',
    ?version,
    if (secs != null) '${(secs / 60).round()} min',
    if (text.contains('stopped early')) 'stopped',
  ].join(', ');
}

/// Phone Check at work: what it's doing, and Stop.
@visibleForTesting
Future<void> showPhoneCheckStatus(BuildContext context, PhoneCheck check) => showWin98Window<void>(
  context,
  title: 'Phone Check',
  width: 300,
  icon: const PixelIconView(PixelIcon.info),
  builder: (context) => Padding(
    padding: const EdgeInsets.all(10),
    child: ValueListenableBuilder(
      valueListenable: check.status,
      builder: (context, s, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.$1, style: W98.text.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Keep the app open. The report comes at the end.', style: W98.text),
          const SizedBox(height: 8),
          Win98ProgressBar(value: s.$2),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Win98Button(
              minWidth: 64,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Stop'),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// The speed test's result, with a big Copy button.
Future<void> _showResults(BuildContext context, String text, {String title = 'Speed Test Result'}) =>
    showWin98Window<void>(
      context,
      title: title,
      width: 360,
      icon: const PixelIconView(PixelIcon.info),
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          var copied = false;
          return StatefulBuilder(
            builder: (context, setInner) => Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    copied
                        ? 'Copied. Paste it into a message to whoever asked for it.'
                        : 'Done. Copy this and send it (it fits in one message).',
                    style: W98.text.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: Win98Bevel(
                      style: BevelStyle.sunken,
                      color: W98.white,
                      padding: const EdgeInsets.all(6),
                      child: SingleChildScrollView(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Text(text, style: W98.text.copyWith(fontSize: 9, fontFamily: 'monospace')),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Win98Button(
                          onPressed: () {
                            unawaited(Clipboard.setData(ClipboardData(text: text)));
                            setInner(() => copied = true);
                          },
                          child: Text(copied ? 'Copied!' : 'Copy to Clipboard'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Win98Button(
                        minWidth: 64,
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
