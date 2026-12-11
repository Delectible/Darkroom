import 'dart:async';

import '../../../core/diagnostics/probe.dart';

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/note_box.dart';

import '../../../core/audio/sfx.dart';
import '../../../core/device/app_shortcuts.dart';
import '../../../core/device/system_gestures.dart';
import '../../../core/device/volume_keys.dart';
import '../../../core/device/upright.dart';
import '../../../core/monetization/allowance.dart';
import '../../../core/monetization/pro.dart' show proProvider;
import '../../../core/providers.dart';
import '../../../core/skins/camera_skins.dart';
import '../../../core/theme/retro_theme.dart';
import '../../../core/theme/surfaces.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../cameras/presentation/stock_selector_screen.dart';
import '../../../core/shaders/shader_library.dart';
import '../../corkboard/presentation/corkboard_screen.dart';
import '../../darkroom/application/auto_save.dart';
import '../../darkroom/application/darkroom_controller.dart';
import '../../monetization/pro_sheet.dart';
import '../../sd_card/presentation/win98/explorer_screen.dart';
import '../../settings/application/settings_controllers.dart';
import '../../settings/presentation/settings_sheet.dart';
import '../../../core/settings/settings_repository.dart';
import '../application/camera_log.dart';
import '../application/camera_session_controller.dart';
import '../application/camera_ui_state.dart';
import '../application/capture_controller.dart';
import '../application/lens_controller.dart';
import '../application/zoom_controller.dart';
import 'body_swap.dart';
import 'photo_body.dart';
import 'viewfinder_shut.dart';
import '../../corkboard/application/sample_prints.dart';
import '../../corkboard/presentation/print_frames.dart';
import 'viewport.dart';
import 'body_quality.dart';
import 'launch_picture.dart';
import 'whole_body.dart';
import 'whole_face.dart';
import 'widgets/camera_controls.dart';
import '../../../core/device/device_memory.dart';
import '../../../core/device/camera_control.dart';
import '../../../core/device/haptics.dart';
import '../../../core/navigation/back_to_camera.dart';
import '../../../core/startup/launch_curtain.dart';
import '../../../core/diagnostics/launch_timer.dart';
import '../../../core/diagnostics/perf_recorder.dart';
import '../../../core/diagnostics/speed_test_run.dart';
import '../../../core/diagnostics/speed_tests.dart';
import '../../party/application/party_state.dart';
import '../../party/presentation/moderator_screen.dart';
import '../../party/presentation/party_board_screen.dart';
import '../../party/presentation/party_event_screen.dart';
import '../../party/presentation/party_join_screen.dart';

class CameraScreen extends ConsumerStatefulWidget {
  const CameraScreen({super.key});

  /// Pages pushed over the camera (MaterialApp's observers): one the camera
  /// screen didn't open itself (Event Info from the Party chip, say) still
  /// stops the camera while it's up, or a Pixel holds it at 60 Hz.
  static final pages = RouteObserver<PageRoute<dynamic>>();

  @override
  ConsumerState<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends ConsumerState<CameraScreen> with TickerProviderStateMixin, RouteAware {
  // ---- Film <-> Digital: toss one camera aside, grab the other -------------
  //
  // Drag the body sideways (or tap the other camera peeking in from the
  // edge): it follows the thumb, and a flick or a long enough drag tosses it
  // off while the other body comes in on the same motion (SwapStage). Until
  // the toss commits, the live UI is the leaving body and the arriving one
  // is a picture of it from last time; on commit the leaving body becomes a
  // picture and the live UI switches mode in the arriving slot.

  final _bodyKey = GlobalKey();

  /// Swap progress: 0 = current body in hand, 1 = the other one.
  late final AnimationController _swap = AnimationController.unbounded(vsync: this);

  /// Physical feel of the settle: a little overshoot, no wobble.
  static const _spring = SpringDescription(mass: 1, stiffness: 170, damping: 21);

  /// Picture of the body that is leaving, once the toss has committed.
  ui.Image? _outgoing;

  /// The viewfinder as it looked at rest, per body, shown in place of the
  /// live one while the body is tossed (CameraViewport.freeze): a shader
  /// filter under the toss's 3D transform only moves its input, so the
  /// Super 8 strip's sprocket hole slid about on its own. Only the
  /// viewfinder is frozen; the controls stay live (the shutter's cap shifts
  /// against its base for depth, BodyYaw).
  final Map<AppMode, ui.Image> _lastFrame = {};

  void _snapMoving() {
    if (CameraViewport.freeze.value != null) return;
    try {
      final boundary = CameraViewport.snapKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || boundary.debugNeedsPaint) return;
      final mode = ref.read(appModeProvider);
      final still = boundary.toImageSync(pixelRatio: _stillRatio(context));
      final old = _lastFrame[mode];
      _lastFrame[mode] = still;
      CameraViewport.freeze.value = still;
      old?.dispose();
    } catch (_) {}
  }

  /// The stills a page or sheet opens over (the viewfinder's, and with
  /// [cover] the whole screen's, see _coverScreen), taken before it starts
  /// to move and ready once the GPU has drawn them. Taken on the slide's
  /// first frame (toImageSync), the GPU drew them in that frame: the
  /// Corkboard's first frame took ~38 ms on the Pixel, the picker's and
  /// Settings' 25-30 ms (2.5.20 Every animation plan). Falls back to that
  /// after 250 ms.
  Future<void> _stillsFirst({required bool cover, required String why}) async {
    final mode = ref.read(appModeProvider);
    Future<ui.Image?> grab(GlobalKey key, double ratio) async {
      final b = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null || !b.hasSize || b.debugNeedsPaint) return null;
      try {
        return await b.toImage(pixelRatio: ratio).timeout(const Duration(milliseconds: 250));
      } catch (_) {
        return null;
      }
    }

    final ratio = MediaQuery.devicePixelRatioOf(context);
    final vf = CameraViewport.freeze.value == null
        ? grab(CameraViewport.snapKey, _stillRatio(context))
        : null;
    final screen = cover && _cover == null ? grab(_screenKey, ratio) : null;
    final (still, picture) = (await vf, await screen);
    if (!mounted) {
      still?.dispose();
      picture?.dispose();
      return;
    }
    if (still != null && CameraViewport.freeze.value == null) {
      final old = _lastFrame[mode];
      _lastFrame[mode] = still;
      CameraViewport.freeze.value = still;
      old?.dispose();
    } else {
      still?.dispose();
      _snapMoving();
    }
    if (!cover) return picture?.dispose();
    if (picture != null && _cover == null) {
      CameraLog.add('screen still up ($why)');
      _coverShut = _shutRect();
      setState(() => _cover = picture);
    } else {
      picture?.dispose();
      _coverScreen(why);
    }
  }

  /// Stills of the camera (the viewfinder while it moves, a body as it
  /// passes): at the screen's own resolution, like everything around them
  /// (they were 60%, and read soft beside the live controls); the slowest
  /// phones 80%.
  static double _stillRatio(BuildContext context) =>
      MediaQuery.devicePixelRatioOf(context) * (DeviceMemory.lowest ? 0.8 : 1);

  /// The viewfinder shuts while the camera's picture is stopped and held,
  /// and opens when it's live again (viewfinder_shut.dart).
  late final _shutter = AnimationController(
    vsync: this,
    duration: ViewfinderShutter.close,
    reverseDuration: ViewfinderShutter.open,
  );

  void _syncShutter() {
    final shut = !_live || (CameraViewport.freeze.value != null && !CameraViewport.liveUnder.value);
    ViewfinderShutter.cameraOff = !_live;
    if (shut) {
      if (_shutter.status != AnimationStatus.forward && _shutter.status != AnimationStatus.completed) {
        _dropWaking();
        _shutter.forward();
      }
    } else if (_shutter.value > 0 && _shutter.status != AnimationStatus.reverse && !_waking) {
      if (ref.read(appModeProvider) == AppMode.film) {
        _shutter.reverse();
        return;
      }
      // Digital: a frame for the live picture to be drawn (under the shut
      // LCD), a still of it to pixelate as the screen wakes, then open.
      _waking = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _waking = false;
        if (!mounted) return;
        final shut = !_live || (CameraViewport.freeze.value != null && !CameraViewport.liveUnder.value);
        if (shut || _shutter.value == 0 || _shutter.status == AnimationStatus.reverse) return;
        ui.Image? still;
        try {
          final b = CameraViewport.snapKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
          if (b != null && b.hasSize) still = b.toImageSync(pixelRatio: _stillRatio(context) * 0.5);
        } catch (_) {}
        _dropWaking();
        ViewfinderShutter.waking.value = still;
        // (completed or cut short, e.g. by a toss to film or a flip: a
        // waking still left up stayed over the live picture for good, the
        // digital screen over a film camera, 2.2.2)
        _shutter.reverse().whenCompleteOrCancel(() {
          if (ViewfinderShutter.waking.value == still) _dropWaking();
        });
      });
      SchedulerBinding.instance.scheduleFrame();
    }
  }

  bool _waking = false;

  /// Lets go of the digital screen's waking still (after the frame that
  /// stopped drawing it).
  void _dropWaking() {
    final still = ViewfinderShutter.waking.value;
    if (still == null) return;
    ViewfinderShutter.waking.value = null;
    SchedulerBinding.instance.addPostFrameCallback((_) => still.dispose());
  }

  /// The camera's picture is live with its look loaded, so the viewfinder
  /// may open. False at launch (the curtain lifts onto the viewfinder shut,
  /// and it opens like a camera powering up), whenever the camera restarts
  /// (back from the background, a new stock), and until a stock's look is
  /// in (no plain picture flashing first).
  bool _live = false;
  Timer? _liveWatch;
  DateTime? _readySince;
  int _offPolls = 0;

  /// Polls (100 ms) the camera can be off, in plain view and untouched,
  /// before a note says it's starting (a slow camera; left alone, a shut
  /// viewfinder for a second or two just reads as the camera powering up).
  static const _slowCamera = 30;

  void _watchLive() {
    _liveWatch ??= Timer.periodic(const Duration(milliseconds: 100), (_) => _checkLive());
  }

  void _checkLive() {
    if (!mounted) return;
    final session = ref.read(cameraSessionProvider);
    final problem = switch (session.status) {
      SessionStatus.permissionDenied || SessionStatus.noCamera || SessionStatus.error => true,
      _ => false,
    };
    var open = problem; // (its message is in the viewfinder)
    if (session.isReady) {
      LaunchTimer.after('camera open');
      if (_lookReady()) {
        LaunchTimer.after('look loaded');
        // the stream's first frames take a moment to come
        _readySince ??= DateTime.now();
        open = DateTime.now().difference(_readySince!) >= const Duration(milliseconds: 350);
      }
    } else {
      _readySince = null;
    }
    if (open) {
      _liveWatch?.cancel();
      _liveWatch = null;
      _offPolls = 0;
      _live = true;
      LaunchTimer.after('viewfinder opens');
      _syncShutter();
      return;
    }
    // A camera that should be on (not stopped for a swipe or a panel) and
    // still isn't after a few seconds in plain view: say so, once.
    final inView =
        LaunchCurtain.isGone &&
        CameraViewport.freeze.value == null &&
        ModalRoute.of(context)?.isCurrent == true;
    if (inView && ++_offPolls == _slowCamera) _noteCamera();
  }

  /// The camera in hand's look is loaded (its shaders; film: its stock's
  /// colour table and grain).
  /// (Done loading, or failed: the picture shows either way.)
  bool _lookReady() {
    if (ref.read(shaderProgramsProvider).isLoading) return false;
    final spec = ref.read(activeSpecProvider);
    if (spec.film == null) return true;
    return !ref.read(filmLutImageProvider(spec.id)).isLoading && !ref.read(grainImageProvider).isLoading;
  }

  /// The camera is still starting and you tried to use it (or it's slow):
  /// the note over the viewfinder says so.
  void _noteCamera() {
    if (!mounted) return;
    final film = ref.read(appModeProvider) == AppMode.film;
    CameraNote.show(film ? 'Winding on…' : 'Warming up…');
  }

  void _cameraStopped() {
    if (!_live) return;
    _live = false;
    _readySince = null;
    _offPolls = 0;
    _syncShutter();
    _watchLive();
  }

  void _dropMoving() {
    BodyQuality.moving(false);
    _stopMirror();
    _earlyCamera?.cancel();
    _earlyCamera = null;
    if (_cameraEarly) {
      // (started as the toss was committed: let go once it's live)
      _cameraEarly = false;
      _dropWhenLive();
      return;
    }
    if (_pausedForSwipe) {
      // The stream was stopped for the swipe: start it again (the new body's
      // camera, after a toss) and let go of the still once it's live.
      _pausedForSwipe = false;
      ref.read(cameraSessionProvider.notifier).setScreenVisible(true);
      _dropWhenLive();
      return;
    }
    CameraViewport.freeze.value = null;
  }

  /// The camera's stream is stopped for this swipe.
  bool _pausedForSwipe = false;

  /// A committed toss starts the new body's camera while the body is still
  /// flying in (a moment after the commit: a quick swipe back cancels it,
  /// so spamming swipes doesn't queue camera restarts).
  Timer? _earlyCamera;
  bool _cameraEarly = false;
  static const _earlyCameraAfter = Duration(milliseconds: 150);

  /// 3D on: the viewfinder stays live while the body turns. The live
  /// picture keeps running under a still of itself, retaken flat every
  /// frame (the look shader can't run under the turn itself, see
  /// [_lastFrame]). Performance mode: one still.
  bool _mirroring = false;

  void _startMoving() {
    BodyQuality.moving(true);
    // Swipes show a still viewfinder and stop the camera's stream until the
    // camera lands (2.0.15): a running camera held the Pixel's screen at
    // 60 Hz (107 fps swiping with it stopped) and cost a slow tablet most of
    // its frames (30 fps against 84). After a toss the stream restarts for
    // the new body anyway. Debug > Live Viewfinder in Swipes: the old way.
    if (!SpeedTests.liveSwipe.value && !ref.read(captureControllerProvider).isRecording) {
      _snapMoving();
      _earlyCamera?.cancel();
      _earlyCamera = null;
      if (_cameraEarly) {
        // (it had started early for the last toss: stopped again)
        _cameraEarly = false;
        _pausedForSwipe = false;
      }
      if (!_pausedForSwipe) {
        _pausedForSwipe = true;
        ref.read(cameraSessionProvider.notifier).setScreenVisible(false);
      }
      return;
    }
    if (ref.read(globalSettingsProvider).performance) return _snapMoving();
    if (_mirroring) return;
    _mirroring = true;
    CameraViewport.liveUnder.value = true;
    _mirrorFrame();
  }

  void _mirrorFrame() {
    if (!_mirroring || !mounted) return;
    try {
      final boundary = CameraViewport.snapKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary != null && boundary.hasSize) {
        final mode = ref.read(appModeProvider);
        final still = boundary.toImageSync(pixelRatio: _stillRatio(context));
        final old = _lastFrame[mode];
        _lastFrame[mode] = still;
        CameraViewport.freeze.value = still;
        old?.dispose();
      }
    } catch (_) {}
    SchedulerBinding.instance.addPostFrameCallback((_) => _mirrorFrame());
    SchedulerBinding.instance.scheduleFrame();
  }

  void _stopMirror() {
    _mirroring = false;
    CameraViewport.liveUnder.value = false;
  }

  /// Performance mode: the body being dragged, as one picture (the live body
  /// under a 3D transform redraws every shadow and control each frame).
  ui.Image? _dragFace;

  /// Where the viewfinder is in [_dragFace] (and in [_outgoing], made from
  /// it): its shutter is drawn there over the picture, so it still shuts as
  /// the body moves (the picture was taken before it began to, 2D only).
  Rect? _dragShut;

  void _snapBody() {
    if (_dragFace != null || !ref.read(globalSettingsProvider).performance) return;
    try {
      final boundary = _bodyKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || boundary.debugNeedsPaint) return;
      _dragFace = boundary.toImageSync(pixelRatio: _stillRatio(context));
      final vf = CameraViewport.shutKey.currentContext?.findRenderObject() as RenderBox?;
      _dragShut = vf == null || !vf.hasSize
          ? null
          : MatrixUtils.transformRect(vf.getTransformTo(boundary), Offset.zero & vf.size);
    } catch (_) {}
  }

  /// The body's picture with its viewfinder shutting over it ([shut] fixed,
  /// or following the camera's shutter).
  Widget _pictureShutting(ui.Image image, AppMode m, {double? shut}) {
    final rect = _dragShut;
    final picture = RawImage(image: image, fit: BoxFit.fill);
    if (rect == null) return picture;
    return Stack(
      fit: StackFit.expand,
      children: [
        picture,
        Positioned.fromRect(
          rect: rect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(m == AppMode.film ? 6 : 3),
            child: shut != null
                ? ViewfinderShut(mode: m, still: _lastFrame[m], progress: shut)
                : ValueListenableBuilder<ui.Image?>(
                    valueListenable: CameraViewport.freeze,
                    builder: (context, still, _) => ViewfinderShut(mode: m, still: still ?? _lastFrame[m]),
                  ),
          ),
        ),
      ],
    );
  }

  void _dropBody() {
    _dragFace?.dispose();
    _dragFace = null;
  }

  /// Last picture of each body, slid in as the other camera while dragging.
  final Map<AppMode, ui.Image> _lastLook = {};

  bool _dragging = false;

  /// A toss is under way (taking the picture, then flying).
  bool _committing = false;

  /// The live UI has switched to the arriving body.
  bool _committed = false;
  double _raw = 0;

  bool get _swapBusy => _committing || _swap.isAnimating;

  /// Film keeps the digital body to its right (film leaves to the left);
  /// digital keeps the film body to its left.
  int _dirFor(AppMode mode) => mode == AppMode.film ? -1 : 1;

  double _travel() => SwapGeometry(
    SwapStage.bodyWidth(
      MediaQuery.sizeOf(context),
      whole: ref.read(wholeBodyProvider(ref.read(appModeProvider))) != null,
    ),
  ).travel;

  @override
  void initState() {
    super.initState();
    ViewfinderShutter.shut = _shutter;
    // A new corkboard gets its sample prints (once, after the launch).
    unawaited(
      LaunchCurtain.gone.then((_) async {
        if (!mounted) return;
        await SamplePrints.seed(
          ref.read(filmRepositoryProvider),
          ref.read(appPathsProvider),
          ref.read(sharedPrefsProvider),
        );
        if (mounted) ref.invalidate(printFramesProvider);
      }),
    );
    // The haptics engine started ahead of the first shutter.
    unawaited(LaunchCurtain.gone.then((_) => Haptics.warm()));
    ViewfinderShutter.noteOff = _noteCamera;
    LensChange.handler = _changeLens;
    CameraFlip.handler = _flipHandler;
    // Launch: shut until the camera is live (see _live).
    _shutter.value = 1;
    _watchLive();
    CameraViewport.freeze.addListener(_syncShutter);
    CameraViewport.liveUnder.addListener(_syncShutter);
    // The launch picture is kept up to date (see _keepPicture).
    _pictureTimer = Timer.periodic(const Duration(seconds: 2), (_) => _keepPicture());
    _stuckTimer = Timer.periodic(const Duration(milliseconds: 500), (_) => _checkStuck());
    // Debug > Speed Tests > Run Speed Tests drives the screen through these.
    SpeedTestRun.tossDirection = () => _dirFor(ref.read(appModeProvider));
    SpeedTestRun.open = (screen) async {
      switch (screen) {
        case 'picker':
          unawaited(_openSelector());
        case 'settings':
          // (errors show in the speed test's results)
          final sheet = _openSettings();
          await Future.any([sheet, Future<void>.delayed(const Duration(milliseconds: 300))]);
        default:
          unawaited(_push(screen == 'win98' ? const ExplorerScreen() : const CorkboardScreen()));
          await Future<void>.delayed(ExplorerScreen.slideDuration);
      }
    };
    SpeedTestRun.fancy = () => ref.read(globalSettingsProvider).controls3d;
    SpeedTestRun.setFancy = (on) => ref.read(globalSettingsProvider.notifier).setControls3d(on);
    GraphicsVeil.cameras++;
    unawaited(Sfx.cameraSwap.preload());
    unawaited(Sfx.zoomMotor.preload());
    VolumeKeys.listen(_volume);
    // (The 3D bodies load behind the launch screen: main.dart.)
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // A shortcut or notification that launched the app before this
      // screen was listening.
      _follow(ref.read(pendingRouteProvider));
      // Paint the corkboard's cork while the launch screen is still up, so
      // neither the camera's first moments nor the board's first slide-in
      // have to.
      Future<void>.delayed(const Duration(milliseconds: 300), () async {
        if (!mounted) return;
        final programs = await ref.read(shaderProgramsProvider.future);
        if (mounted) CorkTiles.warm(programs.cork, MediaQuery.sizeOf(context));
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic>) CameraScreen.pages.subscribe(this, route);
  }

  /// The camera was stopped for a page someone else pushed over it.
  bool _coveredByPage = false;

  /// In [_push] (it stops and starts the camera itself).
  bool _pushing = false;

  @override
  void didPushNext() {
    if (_pushing || _selectorOpen || _coveredByPage) return;
    if (ref.read(captureControllerProvider).isRecording) return;
    _coveredByPage = true;
    _snapMoving();
    ref.read(cameraSessionProvider.notifier).setScreenVisible(false);
    _releaseEdges();
  }

  @override
  void didPopNext() {
    if (!_coveredByPage) return;
    _coveredByPage = false;
    _claimEdges();
    // (once the page has finished going, as after the Corkboard)
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 300), () {
        if (!mounted || _coveredByPage || ModalRoute.of(context)?.isCurrent != true) return;
        _uncoverScreen();
        ref.read(cameraSessionProvider.notifier).setScreenVisible(true);
        _dropWhenLive();
      }),
    );
  }

  @override
  void dispose() {
    CameraScreen.pages.unsubscribe(this);
    _cover?.dispose();
    _earlyCamera?.cancel();
    _stuckTimer?.cancel();
    if (LensChange.handler == _changeLens) LensChange.handler = null;
    // (only if still ours: a camera screen built anew sets its own before
    // this one goes, and clearing it left flips without the shut, 2.2.4)
    if (CameraFlip.handler == _flipHandler) CameraFlip.handler = null;
    CameraViewport.freeze.removeListener(_syncShutter);
    CameraViewport.liveUnder.removeListener(_syncShutter);
    if (ViewfinderShutter.shut == _shutter) {
      ViewfinderShutter.shut = kAlwaysDismissedAnimation;
      ViewfinderShutter.noteOff = null;
      ViewfinderShutter.cameraOff = false;
    }
    _liveWatch?.cancel();
    _shutter.dispose();
    SpeedTestRun.tossDirection = null;
    SpeedTestRun.open = null;
    SpeedTestRun.fancy = null;
    SpeedTestRun.setFancy = null;
    GraphicsVeil.cameras--;
    VolumeKeys.listen(null);
    unawaited(VolumeKeys.capture(false));
    unawaited(GestureExclusion.clear());
    _swap.dispose();
    _pictureTimer?.cancel();
    _pictureGiveUp?.cancel();
    _outgoing?.dispose();
    CameraViewport.freeze.value = null;
    _dragFace?.dispose();
    for (final image in [..._lastLook.values, ..._lastFrame.values]) {
      image.dispose();
    }
    super.dispose();
  }

  /// Strips of both side edges, level with the peeking camera, that Android
  /// keeps its back gesture off so the other camera can be pulled in from
  /// the very edge. Elsewhere the edges stay the phone's.
  List<Rect> _peekBands(Size size) {
    final top = size.height * _ModePeek.topFraction - 20;
    const height = _ModePeek.height + 40;
    return [Rect.fromLTWH(0, top, 48, height), Rect.fromLTWH(size.width - 48, top, 48, height)];
  }

  Size? _excludedFor;

  /// Hands the peek strips to the camera screen (again after any screen on
  /// top of it, which gets the whole edge back).
  void _claimEdges() {
    if (!mounted) return;
    final media = MediaQuery.of(context);
    _excludedFor = media.size;
    unawaited(GestureExclusion.set(_peekBands(media.size), media.devicePixelRatio));
    unawaited(VolumeKeys.capture(true));
  }

  /// Another screen goes on top: the edges and the volume buttons are the
  /// phone's again until it closes.
  void _releaseEdges() {
    _excludedFor = null;
    unawaited(GestureExclusion.clear());
    unawaited(VolumeKeys.capture(false));
  }

  /// Volume buttons: the shutter, or (setting on, digital bodies) the zoom
  /// rocker, held to drive. Only while the camera itself is on screen;
  /// anywhere else they change the volume as usual.
  int _volumeZoomDir = 0;
  void _volume(bool up, bool pressed) {
    if (!pressed) {
      if (_volumeZoomDir != 0) {
        _volumeZoomDir = 0;
        ref.read(zoomProvider.notifier).stop();
      }
      return;
    }
    if (!mounted || _selectorOpen || _swapBusy || ModalRoute.of(context)?.isCurrent != true) return;
    if (_picturePhase) return _noteLoading(ref.read(appModeProvider));
    final digital = ref.read(appModeProvider) == AppMode.digital;
    // (never on an iPhone with the Camera Control: its press arrives as
    // volume-down and must stay the shutter)
    if (digital && ref.read(globalSettingsProvider).volumeZoom && !CameraControl.present) {
      if (ref.read(zoomProvider).canZoom) {
        _volumeZoomDir = up ? 1 : -1;
        ref.read(zoomProvider.notifier).start(_volumeZoomDir);
      }
      return;
    }
    pressShutter(ref);
  }

  /// A body still springing back from a half-hearted swipe can be grabbed
  /// again straight away; only a toss in flight can't.
  bool _canSwap() => !_committing && !_selectorOpen && !ref.read(captureControllerProvider).isRecording;

  /// Fancy graphics: the other camera's 3D model loads after the app opens
  /// (whole_body.dart). Until it's in, the camera stays in your hands and a
  /// note says what's happening.
  bool _otherReady() {
    final mode = ref.read(appModeProvider);
    final art = ref.read(wholeArtProvider).value;
    if (art == null || ref.read(wholeBodyProvider(mode)) == null) return true;
    final other = mode == AppMode.film ? AppMode.digital : AppMode.film;
    if (art.isReady(other)) return true;
    _noteLoading(other);
    return false;
  }

  /// A camera's 3D model is still loading and you tried to use it: a note
  /// over the viewfinder says so (only then: left alone, nothing shows).
  void _noteLoading(AppMode loading) {
    final now = DateTime.now();
    if (now.difference(_notedLoading) > const Duration(milliseconds: 1500)) {
      _notedLoading = now;
      Haptics.cue('camera.loading');
    }
    CameraNote.show(loading == AppMode.digital ? 'Putting in SD card…' : 'Loading film…');
    // (gone the moment that side is in, not left up for its full time)
    _loadedWatch?.cancel();
    _loadedWatch = Timer.periodic(const Duration(milliseconds: 150), (t) {
      final art = ref.read(wholeArtProvider).value;
      if (!mounted || art == null || art.isReady(loading)) {
        t.cancel();
        if (mounted) CameraNote.hide();
      }
    });
  }

  Timer? _loadedWatch;

  DateTime _notedLoading = DateTime(2000);

  /// Waiting for the camera in hand's 3D model (under the launch picture).
  bool _awaitingHand = false;

  /// The launch picture is standing in for the model (touches and the
  /// volume buttons wait). If the model still isn't in after [_giveUpAfter]
  /// (it hung), the picture goes and the camera is usable without it.
  bool _picturePhase = false;
  Timer? _pictureGiveUp;
  static const _giveUpAfter = Duration(seconds: 10);

  Timer? _pictureTimer;
  int _rendersSeen = -1;

  /// Saves a picture of the 3D body in hand for the next launch (launch_picture.dart),
  /// once it has been drawn anew and then stood still for a moment, at rest
  /// with nothing over the camera. At most once per change.
  void _keepPicture() {
    if (!mounted || !LaunchCurtain.isGone || _dragging || _committing || _swap.value != 0) return;
    if (_selectorOpen || ModalRoute.of(context)?.isCurrent != true) return;
    if (SpeedTestRun.running || SpeedTests.tag.isNotEmpty) return;
    final whole = ref.read(wholeBodyProvider(ref.read(appModeProvider)));
    if (whole?.live == null) return;
    final renders = PerfRecorder.scene3d;
    if (renders != _rendersSeen) {
      _rendersSeen = renders; // still being drawn: next time
      return;
    }
    unawaited(LaunchPicture.capture(MediaQuery.devicePixelRatioOf(context), renders, whole!.poses));
  }

  /// The other camera's model, once it's in: rebuild so it wears its skin.
  AppMode? _awaiting;

  void _onDragStart(DragStartDetails d) {
    // Flicking straight back: the body nearly in lands at once and the new
    // swipe carries on from it (once the swipe is a real one, below).
    final grab = _canGrabLanding;
    if (!grab && !_canSwap()) return;
    PerfRecorder.mark('camera swap', hold: const Duration(milliseconds: 1600));
    // Back gesture from the sides, notification shade from the top.
    final media = MediaQuery.of(context);
    final allowed = _peekBands(media.size);
    if (SystemGestureZones.startsInEdge(context, d.globalPosition, allowed: allowed)) return;
    // Nor from the home-gesture strip at the bottom (sliding along it
    // switches apps).
    if (d.globalPosition.dy > media.size.height - SystemGestureZones.bottom(media)) return;
    if (grab) {
      _swap.stop();
      Haptics.cue('swipe.grab');
      _land(_landingFrom!, grabbed: true);
    }
    // Catch it mid-spring: carry on from where it is.
    _swap.stop();
    final at = _swap.value;
    _raw = at >= 0 ? at : 0;
    _dragging = true;
    _tossing = at > 0;
  }

  /// This touch has moved the camera (a swap began), so it can't also open
  /// the corkboard / explorer: dragging the body back and flicking away
  /// isn't a panel swipe. Cleared when the finger lifts.
  bool _tossing = false;

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    final dir = _dirFor(ref.read(appModeProvider));
    final was = _swap.value;
    _raw = (_raw + (d.primaryDelta ?? 0) * dir / _travel()).clamp(-0.6, 1.15);
    // The way with no camera is the corkboard (film) / explorer (digital)
    // swipe: the body doesn't move at all that way, so nothing twitches
    // before the swipe triggers.
    if (_raw > 0 && was == 0 && !_otherReady()) {
      // Not loaded yet: the camera stays put (the other way still opens
      // the corkboard / explorer).
      _raw = 0;
      _tossing = true;
      return;
    }
    if (_raw > 0) _tossing = true;
    if (was == 0 && _raw > 0) {
      _startMoving();
      _snapBody();
      Haptics.cue('swipe.start');
    }
    _swap.value = math.max(0.0, _raw);
  }

  void _onDragEnd(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final dir = _dirFor(ref.read(appModeProvider));
    final v = (d.primaryVelocity ?? 0) * dir / _travel();
    // (a flick toward a camera still loading doesn't toss: the body never
    // moved, the note says why)
    if ((v > 1.1 || (_swap.value > 0.38 && v > -0.6)) && (_swap.value > 0 || _otherReady())) {
      unawaited(_commitSwap(v));
    } else {
      // A clear swipe the way with no camera (right in film, left in
      // digital) brings in the corkboard / the explorer. It doesn't follow
      // the thumb: the swipe triggers it.
      final away = !_tossing && (v < -1.1 || (_raw < -0.25 && v < 0.3));
      if (_swap.value != 0) {
        unawaited(_settleBack(v));
      } else if (_pausedForSwipe || _cameraEarly) {
        // (grabbed on landing but never moved: back to live)
        setState(_dropMoving);
      }
      if (away) {
        unawaited(
          _push(ref.read(appModeProvider) == AppMode.film ? const CorkboardScreen() : const ExplorerScreen()),
        );
      }
    }
  }

  Future<void> _settleBack(double velocity) async {
    await _swap.animateWith(SpringSimulation(_spring, _swap.value, 0, velocity));
    // The spring stops within a hair of 0: land exactly, back at rest.
    if (mounted && !_committing) {
      setState(() {
        _swap.value = 0;
        _dropMoving();
        _dropBody();
      });
    }
  }

  /// Tap on the other camera: toss without a drag.
  void _tossByTap() {
    if (!_canSwap() || !_otherReady()) return;
    PerfRecorder.mark('camera swap', hold: const Duration(milliseconds: 1600));
    _swap.value = 0;
    _startMoving();
    _snapBody();
    setState(() => _dragging = false);
    unawaited(_commitSwap(2.4));
  }

  Future<void> _commitSwap(double velocity) async {
    if (_committing) return;
    _committing = true;
    _swap.stop();
    final from = ref.read(appModeProvider);
    final boundary = _bodyKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    ui.Image? still;
    try {
      // Lower resolution is plenty for something moving this fast.
      still = _dragFace?.clone() ?? await boundary?.toImage(pixelRatio: _stillRatio(context));
    } catch (_) {
      still = null;
    }
    if (!mounted) {
      still?.dispose();
      return;
    }
    Haptics.cue('swipe.commit', sound: Sfx.cameraSwap);
    setState(() {
      _outgoing?.dispose();
      _outgoing = still;
      _committed = true;
      // The arriving body's viewfinder: as it was last time, until it lands
      // (its camera restarts for the new body).
      _stopMirror();
      _dropWaking(); // (the leaving screen's)
      CameraViewport.freeze.value = _lastFrame[from == AppMode.film ? AppMode.digital : AppMode.film];
      // (it came in shut: it stays shut until its camera is live)
      _shutter.value = 1;
      // Flips the mode synchronously (the save happens after), so this
      // frame already builds the new body in the arriving slot.
      unawaited(ref.read(appModeProvider.notifier).toggle());
    });
    _landingFrom = from;
    // The new body's camera starts now, not once it has landed.
    _earlyCamera?.cancel();
    _earlyCamera = Timer(_earlyCameraAfter, () {
      _earlyCamera = null;
      // (Speed Test "camera on landing": not mid-toss; its start-up keeps
      // Android's main thread busy ~0.5-1 s and drops the screen to 60 Hz)
      if (SpeedTests.lateCamera.value) return;
      if (!mounted || !_committing || !_pausedForSwipe) return;
      _pausedForSwipe = false;
      _cameraEarly = true;
      ref.read(cameraSessionProvider.notifier).setScreenVisible(true);
    });
    await _swap.animateWith(SpringSimulation(_spring, _swap.value, 1, velocity));
    // (grabbed again just before it landed: already landed, see _onDragStart)
    if (!mounted || !_committing || _landingFrom != from) return;
    Haptics.cue('swipe.land'); // it lands in your hands
    _land(from);
  }

  /// The mode the body flying in was tossed from (null once it's landed).
  AppMode? _landingFrom;

  // ---- a new lens, a new camera: the viewfinder shuts over the change -----

  int _changeRun = 0;

  /// Whether the viewfinder may shut over a change now: open and live, at
  /// rest, in plain view, not recording.
  bool get _canShutForChange => _live && _canHoldForChange;

  /// The same, whether or not the camera's still live: a new camera's
  /// sensor mode restarts it before this hears of the change (the session
  /// listens first), and the viewfinder is still drawn as it was.
  bool get _canHoldForChange =>
      mounted &&
      CameraViewport.freeze.value == null &&
      !_dragging &&
      !_committing &&
      _swap.value == 0 &&
      !ref.read(captureControllerProvider).isRecording &&
      ModalRoute.of(context)?.isCurrent == true;

  /// Which of [_canShutForChange]'s conditions failed (for the Camera Log).
  String _whyNoShut() => [
    if (!_live) 'not live',
    if (CameraViewport.freeze.value != null) 'still up',
    if (_dragging) 'dragging',
    if (_committing) 'tossing',
    if (_swap.value != 0) 'swap ${_swap.value.toStringAsFixed(2)}',
    if (ref.read(captureControllerProvider).isRecording) 'recording',
    if (ModalRoute.of(context)?.isCurrent != true) 'covered',
  ].join(', ');

  /// Shut (a still of the viewfinder as it is, darkening), then [change].
  Future<bool> _shutThen(int run) async {
    _snapMoving();
    if (CameraViewport.freeze.value == null) return false;
    final until = DateTime.now().add(ViewfinderShutter.close + const Duration(milliseconds: 250));
    while (mounted && run == _changeRun && !_shutter.isCompleted && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    return mounted && run == _changeRun;
  }

  /// A lens from the tray: the viewfinder shuts, the lens goes on (and the
  /// camera switches to its ultra-wide or back), and it opens once the
  /// camera says it's through, so the new lens and the new camera arrive
  /// together.
  Future<void> _changeLens(LensKind lens) async {
    final lenses = ref.read(filmLensProvider.notifier);
    if (!_canShutForChange) return lenses.set(lens);
    final run = ++_changeRun;
    CameraLog.add('lens ${lens.name}');
    if (!await _shutThen(run)) return lenses.set(lens);
    final was = ref.read(filmLensProvider);
    lenses.set(lens);
    // Another of the phone's cameras, opened afresh (iPhone; Android with its
    // lenses pinned): it stops, then comes back; the viewfinder opens on it.
    if (changesCamera(was, lens) && ref.read(cameraSessionProvider.notifier).lensChangeRestarts) {
      for (var i = 0; i < 20 && mounted && ref.read(cameraSessionProvider).isReady; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!mounted || run != _changeRun) return;
      _dropWhenLive();
      return;
    }
    // The zoom it asked for (Android: across to the ultra-wide or back),
    // then a beat for the camera's own switch and the first frames.
    final move = ref.read(zoomProvider.notifier).lensMove;
    if (move != null) {
      await move.timeout(const Duration(milliseconds: 1500), onTimeout: () {});
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (!mounted || run != _changeRun) return;
    _dropWhenLive();
  }

  void _flipHandler() => unawaited(_flipCamera());

  /// Front to back or back: the viewfinder shuts, the camera turns round
  /// (restarting), and it opens on the new side's picture.
  Future<void> _flipCamera() async {
    final lens = ref.read(lensProvider.notifier);
    if (!_canShutForChange) {
      // (2D still held its last picture on a flip, 2.2.3: says why)
      CameraLog.add('flip, not shut: ${_whyNoShut()}');
      return lens.toggle();
    }
    final run = ++_changeRun;
    CameraLog.add('flip');
    if (!await _shutThen(run)) {
      CameraLog.add('flip: no still to shut over');
      return lens.toggle();
    }
    lens.toggle();
    // (the restart: the camera stops, then comes back)
    for (var i = 0; i < 20 && mounted && ref.read(cameraSessionProvider).isReady; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted || run != _changeRun) return;
    _dropWhenLive();
  }

  /// Another camera of the same kind (a stock, film <-> movie, photo <->
  /// video): when its sensor setup differs (mode, gate, orientation), the old one
  /// is held while it shuts, the new one is laid out in the dark, and it
  /// opens on the new camera's picture.
  void _changeCamera(CameraSpec prev, CameraSpec next) {
    if (prev.id == next.id || prev.mode != next.mode || _committing) return;
    final settings = ref.read(cameraSettingsProvider);
    final prevLocal = settings[prev.id] ?? CameraLocalSettings.defaultsFor(prev);
    // Only the frame's shape differs: no restart, the frame glides to it as a ratio change does.
    final lenses = ref.read(filmLensProvider.notifier);
    final differs =
        presetFor(prev) != presetFor(next) ||
        // (a wide or fish-eye lens on one and not the other: the phone
        // changes camera, the ultra-wide to the main one or back)
        changesCamera(lenses.lensFor(prev), lenses.lensFor(next)) ||
        (prev.film?.gate ?? 0) != (next.film?.gate ?? 0) ||
        prev.landscapeOnly != next.landscapeOnly;
    if (!differs || !_canHoldForChange) return;
    final run = ++_changeRun;
    ref.read(heldLayoutProvider.notifier).hold(HeldLayout(prev, prevLocal, CameraViewport.previewAspectNow));
    unawaited(() async {
      final shut = await _shutThen(run);
      if (run != _changeRun) return;
      _endHold();
      if (shut) _dropWhenLive();
    }());
  }

  void _endHold() {
    if (ref.read(heldLayoutProvider) != null) ref.read(heldLayoutProvider.notifier).hold(null);
  }

  /// A safety net: at rest on the camera (nothing moving, nothing over it),
  /// the camera must be asked for and no still held over a ready camera. A
  /// gesture path that left either behind (a still of the other body stuck
  /// over a stopped camera, Pixel 9 Pro, 2.1.5) is put right after 3 s and
  /// logged with the state it was found in.
  Timer? _stuckTimer;
  int _stuckFor = 0, _coverLeft = 0;

  void _checkStuck() {
    if (!mounted) return;
    // The screen's still picture (_coverScreen) up with nothing over the
    // camera for over a second: left behind (the screen grey and dead to
    // touch, the owner's Pixel, 2.5.16). Dropped, and the camera asked for.
    if (_cover != null &&
        !_settingsOpen &&
        !_pushing &&
        !_selectorOpen &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      if (++_coverLeft >= 3) {
        _coverLeft = 0;
        CameraLog.add('unstuck: the screen\'s still picture left up');
        _uncoverScreen();
        ref.read(cameraSessionProvider.notifier).setScreenVisible(true);
        _dropWhenLive();
      }
    } else {
      _coverLeft = 0;
    }
    // A waking still with the viewfinder open and still: nothing should be
    // drawing it, so it's left over (it covered the live picture).
    if (ViewfinderShutter.waking.value != null && _shutter.value == 0 && !_shutter.isAnimating) {
      CameraLog.add('unstuck: a waking still left up');
      _dropWaking();
    }
    final session = ref.read(cameraSessionProvider.notifier);
    final atRest =
        LaunchCurtain.isGone &&
        !_picturePhase &&
        !_dragging &&
        // (a toss whose spring was stopped and never landed counts too)
        (!_committing || !_swap.isAnimating) &&
        (_swap.value == 0 || _committing) &&
        !_selectorOpen &&
        _cover == null &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true;
    final held = CameraViewport.freeze.value != null && !CameraViewport.liveUnder.value;
    final stuck =
        atRest &&
        (_committing || !session.screenVisible || (held && ref.read(cameraSessionProvider).isReady && _live));
    if (!stuck) {
      _stuckFor = 0;
      return;
    }
    if (++_stuckFor < 6) return;
    _stuckFor = 0;
    CameraLog.add(
      'unstuck: camera ${session.screenVisible ? 'on' : 'off'}, still ${held ? 'held' : 'none'}'
      '${_pausedForSwipe ? ', paused for swipe' : ''}${_cameraEarly ? ', early' : ''}',
    );
    if (_committing) {
      CameraLog.add('unstuck: a toss that never landed');
      final from = _landingFrom;
      if (from != null) {
        _land(from);
      } else {
        setState(() {
          _committing = false;
          _committed = false;
          _swap.value = 0;
        });
      }
    }
    _pausedForSwipe = false;
    _cameraEarly = false;
    BodyQuality.moving(false);
    _stopMirror();
    session.setScreenVisible(true);
    if (CameraViewport.freeze.value != null) _dropWhenLive();
  }

  /// The tossed body has landed: the arriving one is the camera in hand.
  /// [grabbed]: caught again by a new swipe just before landing (its
  /// camera stays stopped for that swipe).
  void _land(AppMode from, {bool grabbed = false}) {
    _landingFrom = null;
    setState(() {
      final shot = _outgoing;
      _outgoing = null;
      if (shot != null) {
        _lastLook.remove(from)?.dispose();
        _lastLook[from] = shot;
      }
      _committed = false;
      _committing = false;
      _swap.value = 0;
      if (grabbed) {
        BodyQuality.moving(false);
        _stopMirror();
      } else {
        _dropMoving();
      }
      _dropBody();
    });
  }

  /// A new swipe may catch the body flying in once it's this far in (the
  /// last bit of its spring is skipped; earlier, the swipe waits).
  static const _grabFrom = 0.85;

  bool get _canGrabLanding =>
      _committing &&
      _committed &&
      _landingFrom != null &&
      _swap.value >= _grabFrom &&
      !_selectorOpen &&
      !ref.read(captureControllerProvider).isRecording;

  /// Pushes a full-screen route with the camera released for its duration
  /// (saves battery and lets the gallery's video player own the media
  /// pipeline), then re-acquires on return.
  Future<void> _push(Widget page) async {
    _pushing = true;
    try {
      await _pushPage(page);
    } finally {
      _pushing = false;
    }
  }

  Future<void> _pushPage(Widget page) async {
    final cork = page is CorkboardScreen;
    // The corkboard and the PC monitor both slide in on a whoosh and land
    // with a soft knock.
    // (a widget's print or photo: no slide, so no whoosh or thud)
    final link =
        (page is CorkboardScreen && page.openId != null) || (page is ExplorerScreen && page.openId != null);
    final slides = (cork || page is ExplorerScreen) && !link;
    final name = cork ? 'corkboard' : (page is ExplorerScreen ? 'win98' : 'screen');
    PerfRecorder.mark('$name slide in', hold: const Duration(milliseconds: 1300));
    PerfRecorder.screen = name;
    final session = ref.read(cameraSessionProvider.notifier);
    if (ref.read(captureControllerProvider).isRecording) {
      await ref.read(captureControllerProvider.notifier).stopRecording();
    }
    // The camera is released while the other screen is up: keep its last
    // frame in the viewfinder (seen as the panel slides in and away) until
    // it's live again. Under a sliding panel the whole camera screen is one
    // picture of itself, as under Settings: drawn live, its layers (desk, 3D
    // body, face) cost the Pixel ~5 ms a frame on top of the panel's own,
    // and the slides dropped 11-44% of their frames (2.5.14 Speed Test).
    await _stillsFirst(cover: slides, why: 'slide');
    if (!mounted) return;
    session.setScreenVisible(false);
    if (!mounted) return;
    _releaseEdges();
    if (slides) {
      Haptics.cue('board.slideIn', sound: Sfx.corkSwoosh);
      unawaited(Sfx.corkThud.preload());
    }
    final ModalRoute<void> route = cork
        ? CorkboardScreen.slideIn(openId: page.openId)
        : page is ExplorerScreen
        ? ExplorerScreen.slideIn(openId: page.openId)
        : page is PartyJoinScreen
        ? partyRoute<void>((_) => page)
        : MaterialPageRoute<void>(builder: (_) => page);
    final done = Navigator.of(context).push(route);
    // It lands against the edge with a soft thud (started a beat early: the
    // player takes a moment to start).
    final slide = route.animation;
    if (slides && slide != null) {
      void landed() {
        if (slide.status == AnimationStatus.forward && slide.value >= 0.93) {
          slide.removeListener(landed);
          Haptics.cue('board.arrive', sound: Sfx.corkThud);
        }
      }

      slide.addListener(landed);
    }
    await done;
    PerfRecorder.mark('$name slide out', hold: const Duration(milliseconds: 1100));
    PerfRecorder.screen = 'camera';
    // Taken away under another screen (backToCamera): no slide of its own,
    // so no whoosh; the screen on top goes in about 300 ms.
    final removed = RouteStack.observer.takeQuiet(route);
    if (slides && !removed) Haptics.cue('board.slideOut', sound: Sfx.corkSwoosh);
    _claimEdges();
    // Reopen the camera once the panel has finished sliding away: starting
    // it mid-slide made the animation stutter on slower phones.
    if (removed) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
    } else {
      await _settled(route);
    }
    if (!mounted) return;
    // Another page went on top while this one was going (a notification's
    // Party Info, say, after closing the Corkboard): the camera stays off
    // under it, and comes back when that one goes (didPopNext). Turned back
    // on here, it ran under Party Info and held the phone near 30 fps.
    if (ModalRoute.of(context)?.isCurrent != true) {
      _coveredByPage = true;
      _releaseEdges();
      return;
    }
    await _uncoverSoftly();
    if (!mounted) return;
    PerfRecorder.mark('camera reopen', hold: const Duration(milliseconds: 1500));
    session.setScreenVisible(true);
    _dropWhenLive();
  }

  /// Completes when [route]'s exit animation is over.
  Future<void> _settled(ModalRoute<void> route) {
    final a = route.animation;
    if (a == null || a.isDismissed) return Future.value();
    final done = Completer<void>();
    void check(AnimationStatus s) {
      if (s == AnimationStatus.dismissed && !done.isCompleted) {
        a.removeStatusListener(check);
        done.complete();
      }
    }

    a.addStatusListener(check);
    // Never hold the camera hostage to a stuck animation.
    return done.future.timeout(const Duration(seconds: 2), onTimeout: () => a.removeStatusListener(check));
  }

  /// Lets go of the held frame once the camera is streaming again (a beat
  /// after it reports ready, so the first frames are in), or after 10 s.
  void _dropWhenLive([int tries = 0]) {
    if (!mounted || CameraViewport.freeze.value == null) return;
    if (ref.read(cameraSessionProvider).isReady || tries > 100) {
      if (tries > 100) CameraLog.add('still dropped: the camera never got ready');
      Future<void>.delayed(const Duration(milliseconds: 350), () => _dropWhenIdle());
      return;
    }
    Future<void>.delayed(const Duration(milliseconds: 100), () => _dropWhenLive(tries + 1));
  }

  /// The still goes once nothing's moving: a finger on the screen at that
  /// moment used to leave it up for good (a "frozen" viewfinder). A new
  /// swipe takes it over (and drops it again when it lands).
  void _dropWhenIdle([int tries = 0]) {
    if (!mounted || CameraViewport.freeze.value == null) return;
    if (!_dragging && !_committing && _swap.value == 0) {
      if (tries > 0) CameraLog.add('still dropped after ${tries * 200} ms waiting');
      _dropMoving();
      return;
    }
    if (_pausedForSwipe && _dragging) return; // (this swipe's own still now)
    if (tries < 150) {
      Future<void>.delayed(const Duration(milliseconds: 200), () => _dropWhenIdle(tries + 1));
    }
  }

  /// Settings, with the camera's stream stopped while the sheet covers it
  /// (as the picker does: a live picture under it cost slow phones most of
  /// their frames, 18 fps on a tablet) and a still in its place.
  Future<void> _openSettings() async {
    _releaseEdges();
    final session = ref.read(cameraSessionProvider.notifier);
    final pause = !ref.read(captureControllerProvider).isRecording;
    final run = ++_settingsRun;
    _settingsOpen = true;
    if (pause) {
      await _stillsFirst(cover: true, why: 'settings');
      if (!mounted || run != _settingsRun) return;
      session.setScreenVisible(false);
    }
    try {
      await showSettingsSheet(context);
    } finally {
      // (a sheet that fails to open must not leave the picture up)
      if (run == _settingsRun) _settingsOpen = false;
    }
    _claimEdges();
    if (!pause) return;
    // Let the sheet finish closing before the camera starts up.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    // (reopened meanwhile: that one carries on, cover and all)
    if (!mounted || run != _settingsRun) return;
    await _uncoverSoftly();
    if (!mounted || run != _settingsRun) return;
    session.setScreenVisible(true);
    _dropWhenLive();
  }

  /// Under the Settings sheet the camera screen is one picture of itself
  /// (taken as it opens, pixel for pixel what was there): the screen under a
  /// sheet is otherwise drawn again every frame the sheet moves, all its
  /// layers (desk, 3D body, face, mask), most of a slow tablet's frame.
  /// A setting that changes the camera drops it at once, so the change shows.
  final _screenKey = GlobalKey();

  /// Where the viewfinder is in [_cover]: its shutter is drawn over it.
  Rect? _coverShut;
  int _settingsRun = 0;
  bool _settingsOpen = false;
  ui.Image? _cover;

  void _coverScreen(String why) {
    if (_cover != null) return;
    CameraLog.add('screen still up ($why)');
    try {
      final boundary = _screenKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || !boundary.hasSize) return;
      final image = boundary.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      _coverShut = _shutRect();
      setState(() => _cover = image);
    } catch (_) {}
  }

  /// Where the viewfinder is on the screen's still.
  Rect? _shutRect() {
    final boundary = _screenKey.currentContext?.findRenderObject() as RenderBox?;
    final vf = CameraViewport.shutKey.currentContext?.findRenderObject() as RenderBox?;
    return boundary == null || vf == null || !vf.hasSize
        ? null
        : MatrixUtils.transformRect(vf.getTransformTo(boundary), Offset.zero & vf.size);
  }

  /// Whether the live screen is drawn under the still, a frame before it
  /// goes (_uncoverSoftly).
  bool _liveUnder = false;

  /// Drops the still the gentle way: the live screen is drawn under it
  /// first, while nothing moves (its first frame back, the 3D bodies
  /// encoded afresh, took 13-17 ms of the UI thread and 17-21 ms of the GPU
  /// as the Corkboard's slide out ended: 2.5.20 Speed Test), and the still
  /// goes once that frame is done, which costs next to nothing.
  Future<void> _uncoverSoftly() async {
    if (_cover == null || !mounted) return;
    setState(() => _liveUnder = true);
    await WidgetsBinding.instance.endOfFrame;
    // (one more, so the GPU has drawn it too)
    if (mounted && _cover != null) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    _liveUnder = false;
    _uncoverScreen();
  }

  void _uncoverScreen() {
    final image = _cover;
    if (image == null || !mounted) return;
    CameraLog.add('screen still dropped');
    setState(() {
      _cover = null;
      _liveUnder = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
  }

  bool _selectorOpen = false;
  bool _swipeFromEdge = false;
  double _swipeStartY = 0;

  /// Film stock / camera picker. The camera is released while it is open and
  /// re-opened afterwards (with a new sensor mode if the body needs one).
  Future<void> _openSelector() async {
    if (_selectorOpen || ref.read(captureControllerProvider).isRecording) return;
    _selectorOpen = true;
    PerfRecorder.mark('picker open');
    final session = ref.read(cameraSessionProvider.notifier);
    await _stillsFirst(cover: false, why: 'picker');
    if (!mounted) return;
    session.setScreenVisible(false);
    _releaseEdges();
    await showStockSelector(context, ref.read(appModeProvider));
    _claimEdges();
    // Let the picker finish closing (280 ms) before the camera starts up.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _selectorOpen = false;
    if (!mounted) return;
    session.setScreenVisible(true);
    _dropWhenLive();
  }

  /// A route from a notification tap or an app icon shortcut.
  void _follow(String? route) {
    if (route == null || !mounted) return;
    ref.read(pendingRouteProvider.notifier).consume();
    // A widget's latest print (film: on the Corkboard) or photo (digital: in
    // Darkroom 98), opened on it.
    if (route.startsWith('print:') || route.startsWith('photo:')) {
      final film = route.startsWith('print:');
      final id = route.substring(6);
      Navigator.of(context).popUntil((r) => r.isFirst);
      unawaited(ref.read(appModeProvider.notifier).set(film ? AppMode.film : AppMode.digital));
      unawaited(_push(film ? CorkboardScreen(openId: id) : ExplorerScreen(openId: id)));
      return;
    }
    // A moderator alert's tap: the reports (on a moderator device).
    if (route == 'moderate') {
      if (!ref.read(partyModeratorProvider)) return;
      backToCamera(context);
      unawaited(Navigator.of(context).push(ModeratorScreen.route()));
      return;
    }
    // The Live Update's View photos: that party's board.
    if (route.startsWith('partyphotos:')) {
      final id = route.substring(12);
      final e = ref.read(partyProvider).events.where((x) => x.id == id).firstOrNull;
      if (e == null) return;
      backToCamera(context);
      if (ref.read(partyProvider).activeId != id) ref.read(partyProvider.notifier).select(e);
      unawaited(Navigator.of(context).push(PartyBoardScreen.route()));
      return;
    }
    // A Party Roll reminder: that event's info.
    if (route.startsWith('partyinfo:')) {
      final id = route.substring(10);
      final e = ref.read(partyProvider).events.where((x) => x.id == id).firstOrNull;
      if (e == null) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      if (ref.read(partyProvider).activeId != id) ref.read(partyProvider.notifier).select(e);
      unawaited(Navigator.of(context).push(PartyEventScreen.route()));
      return;
    }
    // A Party Roll invite (a link, a QR): its join screen, or straight back
    // in when this phone already joined it.
    if (route.startsWith('party:')) {
      final code = route.substring(6);
      final party = ref.read(partyProvider);
      final joined = party.events.where((e) => e.code == code).firstOrNull;
      // (turned down already, on the first-run join screen)
      if (joined == null && party.pendingCode != code) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      if (joined != null && joined.canShootAt(DateTime.now())) {
        unawaited(ref.read(partyProvider.notifier).forgetInvite());
        if (party.activeId != joined.id) ref.read(partyProvider.notifier).select(joined);
        unawaited(ref.read(partyProvider.notifier).shootIn());
        return;
      }
      unawaited(_push(PartyJoinScreen(code: code)));
      return;
    }
    // A home screen widget's camera (WidgetBridge): that camera, in its mode
    // (a Pro one only with Pro).
    if (route.startsWith('camera:')) {
      final spec = CameraCatalog.all.where((c) => c.id == route.substring(7)).firstOrNull;
      if (spec == null) return;
      if (!spec.pro || ref.read(proProvider)) {
        unawaited(ref.read(selectedCameraProvider.notifier).select(spec.mode, spec.id));
      }
      _follow(spec.mode == AppMode.film ? AppShortcuts.film : AppShortcuts.digital);
      return;
    }
    final mode = switch (route) {
      AppShortcuts.corkboard || AppShortcuts.film => AppMode.film,
      AppShortcuts.explorer || AppShortcuts.digital => AppMode.digital,
      _ => null,
    };
    if (mode == null) return;
    // Whatever was open closes first.
    Navigator.of(context).popUntil((r) => r.isFirst);
    final art = ref.read(wholeArtProvider).value;
    if (art != null && !art.isReady(mode)) {
      // That camera's 3D model is still loading: switch once it's in.
      unawaited(
        art.ready(mode).timeout(const Duration(seconds: 8), onTimeout: () {}).then((_) {
          if (mounted) _follow(route);
        }),
      );
      return;
    }
    unawaited(ref.read(appModeProvider.notifier).set(mode));
    if (route == AppShortcuts.corkboard) unawaited(_push(const CorkboardScreen()));
    if (route == AppShortcuts.explorer) unawaited(_push(const ExplorerScreen()));
  }

  void _openGallery() {
    final mode = ref.read(appModeProvider);
    unawaited(_push(mode == AppMode.film ? const CorkboardScreen() : const ExplorerScreen()));
  }

  @override
  Widget build(BuildContext context) {
    // Keep the session + darkroom clock alive while the camera screen exists.
    ref.watch(cameraSessionProvider);
    ref.watch(darkroomControllerProvider);
    ref.watch(autoSaveProvider);
    // Keep the zoom motor alive (and resetting with each body) without
    // rebuilding the whole screen on every zoom step.
    // ...and its whir while it runs.
    ref.listen(zoomProvider.select((z) => z.direction), (_, dir) {
      if (dir != 0) {
        Sfx.zoomMotor.play();
      } else {
        Sfx.zoomMotor.stop();
      }
    });

    // Notification taps and the app icon's shortcuts (AppShortcuts).
    ref.listen<String?>(pendingRouteProvider, (_, route) => _follow(route));
    ref.listen<CaptureState>(captureControllerProvider, (prev, next) {
      final msg = next.message;
      if (msg != null && msg != prev?.message) {
        Notes.show(msg);
        ref.read(captureControllerProvider.notifier).clearMessage();
      }
    });

    // Free version out of film / battery: say so (once per press).
    ref.listen<(Blocked, int)?>(limitHitProvider, (_, hit) async {
      if (hit == null || ModalRoute.of(context)?.isCurrent != true) return;
      final spec = ref.read(activeSpecProvider);
      final allowance = ref.read(allowanceProvider.notifier);
      if (hit.$1 == Blocked.carriedOver) {
        // A new day with yesterday's roll still in: keep it or swap.
        final loaded = CameraCatalog.byId(allowance.today.stock!);
        _releaseEdges();
        final choice = await showCarriedRollSheet(context, loaded, allowance.today.left(loaded));
        _claimEdges();
        if (choice == CarryChoice.keep) allowance.keep();
        if (choice != CarryChoice.rewind || !mounted) return;
        allowance.rewind();
        // Straight on to loading the fresh roll.
        ref.read(limitHitProvider.notifier).hit(Blocked.unloaded);
        return;
      }
      if (hit.$1 == Blocked.unloaded) {
        // First film shot of the day: confirm the stock for today's roll.
        _releaseEdges();
        final choice = await showLoadRollSheet(context, spec);
        _claimEdges();
        if (choice == LoadChoice.load) ref.read(allowanceProvider.notifier).load(spec);
        if (choice == LoadChoice.pickOther && mounted) unawaited(_openSelector());
        return;
      }
      _releaseEdges();
      await showLimitSheet(context, hit.$1, spec);
      _claimEdges();
    });

    if (_cover != null) {
      ref.listen(globalSettingsProvider, (_, _) => _uncoverScreen());
      ref.listen(cameraSettingsProvider, (_, _) => _uncoverScreen());
      ref.listen(cameraSkinProvider, (_, _) => _uncoverScreen());
      ref.listen(selectedCameraProvider, (_, _) => _uncoverScreen());
    }
    ref.listen(cameraSessionProvider.select((s) => s.isReady), (_, ready) {
      if (!ready) _cameraStopped();
    });
    // Another camera of the same kind: the viewfinder shuts on the old
    // one's layout and opens on the new one's (see _changeCamera).
    ref.listen<CameraSpec>(activeSpecProvider, (prev, next) {
      if (prev != null) _changeCamera(prev, next);
    });
    final mode = ref.watch(appModeProvider);
    final wholeArt = ref.watch(wholeArtProvider).value;
    final whole = ref.watch(wholeBodyProvider(mode));
    Future<void> settings() => _openSettings();

    // The launch picture (launch_picture.dart): what's on the camera now, to
    // match a saved picture against; while it stands in for the model, the
    // camera waits for the model and rebuilds when it lands.
    final cameraId = ref.watch(selectedCameraProvider)[mode];
    LaunchPicture.want = LaunchPicture.wantOf(
      mode: mode,
      skin: ref.watch(cameraSkinProvider)[mode],
      camera: cameraId,
      video: cameraId != null && CameraCatalog.byId(cameraId).recordsVideo,
    );
    final picturePhase = _picturePhase = whole != null && whole.live == null && LaunchPicture.covers(mode);
    if (picturePhase) {
      _pictureGiveUp ??= Timer(_giveUpAfter, () {
        if (!mounted || !_picturePhase) return;
        LaunchTimer.once('launch picture given up');
        LaunchPicture.off();
        setState(() {});
      });
    }
    if (whole != null && whole.live == null && wholeArt != null && !_awaitingHand) {
      _awaitingHand = true;
      unawaited(
        wholeArt.ready(mode).then((_) {
          _awaitingHand = false;
          if (mounted) setState(() {});
        }),
      );
    }

    if (wholeArt != null && whole != null) {
      final other = mode == AppMode.film ? AppMode.digital : AppMode.film;
      if (!wholeArt.isReady(other) && _awaiting != other) {
        _awaiting = other;
        unawaited(
          wholeArt.ready(other).then((_) {
            if (mounted) setState(() => _awaiting = null);
          }),
        );
      }
    }
    final skinIds = ref.watch(cameraSkinProvider);
    final skins = {for (final m in AppMode.values) m: CameraSkins.byId(m, skinIds[m])};
    // Both 3D bodies wear their skins (the other one shows as it swaps in).
    for (final m in AppMode.values) {
      ref.read(wholeBodyProvider(m))?.live?.setFinish(skins[m]!.id);
    }
    // The drawn body wears its skin; the 3D model wears its own.
    final palette = whole == null
        ? RetroPalette.forMode(mode).skinned(skins[mode]!)
        : RetroPalette.forMode(mode);
    final screenSize = MediaQuery.sizeOf(context);
    if (_excludedFor != screenSize && !_selectorOpen && ModalRoute.of(context)?.isCurrent != false) {
      _excludedFor = screenSize;
      WidgetsBinding.instance.addPostFrameCallback((_) => _claimEdges());
    }

    // Instant theme: the new body slides in already in its own colours.
    return BodySkins(
      skins: whole == null ? skins : const {},
      child: Theme(
        data: palette.toTheme(),
        child: Builder(
          builder: (context) {
            // Swipe up anywhere on the camera body to open the picker, except
            // from the bottom edge: that's the system "go home" gesture, and
            // the picker used to flash open as the app closed.
            // (always a Stack: the camera keeps its place in the tree as the
            // launch picture hands over, so nothing restarts)
            return Stack(
              fit: StackFit.expand,
              children: [
                // (under Settings: the picture of it instead, see _coverScreen)
                TickerMode(
                  enabled: _cover == null,
                  child: Offstage(
                    offstage: _cover != null && !_liveUnder,
                    child: RepaintBoundary(
                      key: _screenKey,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onVerticalDragStart: (d) {
                          final media = MediaQuery.of(context);
                          final y = d.globalPosition.dy;
                          // Home gesture at the bottom, notification shade at the top.
                          _swipeFromEdge =
                              y > media.size.height - SystemGestureZones.bottom(media) ||
                              y < SystemGestureZones.top(media);
                          _swipeStartY = d.globalPosition.dy;
                        },
                        onVerticalDragEnd: (d) {
                          final travelled = _swipeStartY - (d.globalPosition.dy);
                          if (_swipeFromEdge || travelled < 60) return;
                          if ((d.primaryVelocity ?? 0) < -350) unawaited(_openSelector());
                        },
                        // Sideways: toss this camera aside for the other one.
                        onHorizontalDragStart: _onDragStart,
                        onHorizontalDragUpdate: _onDragUpdate,
                        onHorizontalDragEnd: _onDragEnd,
                        onHorizontalDragCancel: () {
                          if (_dragging) _onDragEnd(DragEndDetails(primaryVelocity: 0));
                        },
                        child: Probe(
                          'camera',
                          child: Scaffold(
                            backgroundColor: const Color(0xFF0C0B0A),
                            // Fades out and back in while Fancy graphics switches.
                            body: ValueListenableBuilder<bool>(
                              valueListenable: GraphicsVeil.shown,
                              builder: (context, shown, child) => Stack(
                                fit: StackFit.expand,
                                children: [
                                  AnimatedOpacity(
                                    opacity: shown ? 1 : 0,
                                    duration: GraphicsVeil.fade,
                                    child: child,
                                  ),
                                  // Loading the 3D cameras can take a moment: say so if
                                  // the fade lasts (a quick switch never shows it).
                                  IgnorePointer(
                                    child: AnimatedOpacity(
                                      opacity: shown ? 0 : 1,
                                      duration: shown ? GraphicsVeil.fade : const Duration(milliseconds: 900),
                                      curve: shown ? Curves.linear : const Interval(0.6, 1),
                                      child: const Center(
                                        child: Text(
                                          'Loading cameras…',
                                          style: TextStyle(
                                            color: Color(0x99E8E2D6),
                                            fontSize: 13,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              child: Stack(
                                children: [
                                  // The desk the cameras rest on (seen between them mid-swap).
                                  const Positioned.fill(child: ColoredBox(color: Color(0xFF0C0B0A))),
                                  Probe(
                                    'camera.swap',
                                    child: AnimatedBuilder(
                                      animation: _swap,
                                      builder: (context, child) {
                                        final moving = _committing || _swap.isAnimating || _swap.value != 0;
                                        final other = mode == AppMode.film ? AppMode.digital : AppMode.film;
                                        Widget picture(ui.Image? image, AppMode m) => image == null
                                            // 3D: the model is the body; only its labels are missing.
                                            ? (whole != null ? const SizedBox.shrink() : BodyStandIn(mode: m))
                                            : RawImage(image: image, fit: BoxFit.fill);
                                        // 3D: the bodies are drawn from the whole-body renders as they
                                        // move; each viewfinder a still (live: retaken every frame).
                                        final rendered = wholeArt == null || whole == null
                                            ? null
                                            : RenderedSwap(
                                                art: wholeArt,
                                                shutter: (m) {
                                                  final spec = CameraCatalog.byId(
                                                    ref.read(selectedCameraProvider)[m]!,
                                                  );
                                                  if (!spec.recordsVideo) return 'shutter';
                                                  return m == AppMode.film ? 'run' : 'rec';
                                                },
                                                // (shutting as the camera stops; the
                                                // other camera's shut, unless the live
                                                // swipe switch is on)
                                                viewfinder: (m, live) => live
                                                    ? ValueListenableBuilder<ui.Image?>(
                                                        valueListenable: CameraViewport.freeze,
                                                        builder: (context, still, _) => ViewfinderShut(
                                                          mode: m,
                                                          still: still ?? _lastFrame[m],
                                                        ),
                                                      )
                                                    : ViewfinderShut(
                                                        mode: m,
                                                        still: _lastFrame[m],
                                                        progress: CameraViewport.liveUnder.value ? 0 : 1,
                                                      ),
                                              );

                                        if (!moving) {
                                          return SwapStage(
                                            progress: 0,
                                            dir: _dirFor(mode),
                                            leaving: child!,
                                            leavingMode: mode,
                                            arriving: null,
                                            arrivingMode: other,
                                            liveArriving: false,
                                            rendered: rendered,
                                          );
                                        }
                                        // After the commit, `mode` is already the arriving body.
                                        return _committed
                                            ? SwapStage(
                                                progress: _swap.value,
                                                dir: _dirFor(other),
                                                // (shut by now: it stays so as it goes)
                                                leaving: _outgoing != null && rendered == null
                                                    ? _pictureShutting(_outgoing!, other, shut: 1)
                                                    : picture(_outgoing, other),
                                                leavingMode: other,
                                                arriving: child,
                                                arrivingMode: mode,
                                                liveArriving: true,
                                                rendered: rendered,
                                              )
                                            : SwapStage(
                                                progress: _swap.value,
                                                dir: _dirFor(mode),
                                                leaving: _dragFace == null
                                                    ? child!
                                                    : Stack(
                                                        fit: StackFit.expand,
                                                        children: [
                                                          // Kept alive (camera, state), not drawn.
                                                          Visibility.maintain(visible: false, child: child!),
                                                          _pictureShutting(_dragFace!, mode),
                                                        ],
                                                      ),
                                                leavingMode: mode,
                                                arriving: picture(_lastLook[other], other),
                                                arrivingMode: other,
                                                liveArriving: false,
                                                rendered: rendered,
                                              );
                                      },
                                      child: RepaintBoundary(
                                        // 3D: the snapshots are of the face's widgets only (the
                                        // model is drawn under them, posed).
                                        key: whole != null ? null : _bodyKey,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            if (whole != null)
                                              // The whole-body render with the controls on it.
                                              Positioned.fill(
                                                child: Probe(
                                                  'camera.face',
                                                  child: WholeFace(
                                                    key: ValueKey(mode),
                                                    art: wholeArt!,
                                                    body: whole,
                                                    mode: mode,
                                                    onSettings: settings,
                                                    onOpenSelector: _openSelector,
                                                    onOpenGallery: _openGallery,
                                                    processing: const ProcessingSpinner(),
                                                    overlayKey: _bodyKey,
                                                  ),
                                                ),
                                              )
                                            else ...[
                                              // Leatherette or brushed metal; the texture tile is rendered
                                              // once per body. No cross-fade: the new body slides in whole.
                                              Positioned.fill(
                                                child: switch (ref.watch(photoBodyProvider(mode))) {
                                                  // The rendered surface: chrome plates reach just
                                                  // below the top controls and just under the bottom row.
                                                  final art? => BodyBackdrop(
                                                    key: ValueKey(mode),
                                                    art: art,
                                                    mode: mode,
                                                    top: MediaQuery.paddingOf(context).top + 58,
                                                    bottom: MediaQuery.paddingOf(context).bottom + 12,
                                                  ),
                                                  null => Stack(
                                                    key: ValueKey(mode),
                                                    fit: StackFit.expand,
                                                    children: [
                                                      SurfaceTexture(
                                                        leather: mode == AppMode.film,
                                                        base: mode == AppMode.film
                                                            ? palette.body
                                                            : palette.bodyHighlight,
                                                        light: palette.bodyHighlight,
                                                        dark: palette.bodyShadow,
                                                      ),
                                                      // Studio light: a soft key from the top left,
                                                      // the body falling off toward its bottom edge
                                                      // (gradients: free to draw).
                                                      const DecoratedBox(
                                                        decoration: BoxDecoration(
                                                          gradient: RadialGradient(
                                                            center: Alignment(-0.7, -0.85),
                                                            radius: 1.4,
                                                            colors: [Color(0x1FFFFFFF), Color(0x00FFFFFF)],
                                                          ),
                                                        ),
                                                      ),
                                                      const DecoratedBox(
                                                        decoration: BoxDecoration(
                                                          gradient: LinearGradient(
                                                            begin: Alignment.topCenter,
                                                            end: Alignment.bottomCenter,
                                                            stops: [0, 0.12, 0.8, 1],
                                                            colors: [
                                                              Color(0x14FFFFFF),
                                                              Color(0x00000000),
                                                              Color(0x00000000),
                                                              Color(0x40000000),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                },
                                              ),
                                              SafeArea(
                                                child: Column(
                                                  children: [
                                                    _TopBar(onSettings: settings),
                                                    Expanded(
                                                      child: Padding(
                                                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                                                        child: _ViewportBezel(
                                                          mode: mode,
                                                          child: const Probe(
                                                            'camera.viewfinder',
                                                            child: CameraViewport(),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    Padding(
                                                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                                                      child: Row(
                                                        children: [
                                                          Expanded(child: StockLabel(onOpen: _openSelector)),
                                                          // Every digital body has the same W|T rocker, so
                                                          // nothing pops in or out when switching bodies.
                                                          // Film bodies have no zoom at all.
                                                          if (mode == AppMode.digital) ...[
                                                            const SizedBox(width: 12),
                                                            const ZoomRocker(),
                                                          ],
                                                        ],
                                                      ),
                                                    ),
                                                    Padding(
                                                      padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
                                                      child: Row(
                                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                        children: [
                                                          GalleryButton(onOpen: _openGallery),
                                                          const ShutterButton(),
                                                          StockButton(onOpen: _openSelector),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  // The other camera's tag floats over the desk, not on the
                                  // body: it tucks away as a swap starts and springs back
                                  // out once the new body has settled.
                                  AnimatedBuilder(
                                    animation: _swap,
                                    builder: (context, _) => _ModePeek(
                                      mode: mode,
                                      onSwap: _tossByTap,
                                      hidden: _committing || _swap.isAnimating || _swap.value != 0,
                                    ),
                                  ),
                                  const Probe('camera.banner', child: _DarkroomBannerOverlay()),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_cover case final cover?)
                  Positioned.fill(
                    child: RawImage(image: cover, fit: BoxFit.fill, filterQuality: FilterQuality.none),
                  ),
                if (_cover != null && _coverShut != null)
                  Positioned.fromRect(
                    rect: _coverShut!,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(mode == AppMode.film ? 6 : 3),
                      child: ValueListenableBuilder<ui.Image?>(
                        valueListenable: CameraViewport.freeze,
                        builder: (context, still, _) => still == null
                            // (the marks are in the picture already)
                            ? const SizedBox.shrink()
                            : ViewfinderShut(mode: mode, still: still),
                      ),
                    ),
                  ),
                // The launch picture: the camera in your hands is a picture of
                // itself until its 3D model is in (a second at most). Touches
                // wait; trying anything says what's happening.
                if (picturePhase)
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (_) => _noteLoading(mode),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.onSettings});

  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(cameraSessionProvider);
    final spec = ref.watch(activeSpecProvider);
    final processing = ref.watch(captureProcessorProvider).pending;
    return Padding(
      // (room underneath for the FLIP under the lens dial)
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Row(
        children: [
          const FlashButton(),
          const SizedBox(width: 8),
          AspectButton(
            onCycle: () => unawaited(ref.read(cameraSettingsProvider.notifier).cycleAspect(spec.id)),
          ),
          const Spacer(),
          ValueListenableBuilder<int>(
            valueListenable: processing,
            // Only build the spinner while something is processing: an
            // invisible-but-mounted progress indicator keeps ticking and
            // forces a full-screen redraw on every vsync.
            builder: (context, n, _) => n == 0
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: RetroPalette.of(context).accent,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text('$n', style: TextStyle(color: RetroPalette.of(context).textMuted, fontSize: 11)),
                      ],
                    ),
                  ),
          ),
          if (session.hasFrontCamera) ...[
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                LensFlipButton(enabled: !ref.watch(captureControllerProvider).isRecording),
                const Positioned(bottom: -13, left: -10, right: -10, child: LensFlipCaption()),
              ],
            ),
            const SizedBox(width: 8),
          ],
          switch (ref.watch(photoBodyProvider(spec.mode))) {
            final art? => SizedBox(
              width: 44,
              height: 36,
              child: spec.mode == AppMode.film
                  ? PhotoKey(part: art.part(AppMode.film, 'menu')!, onTap: onSettings)
                  : PhotoKey(
                      part: art.part(AppMode.digital, 'pillsmall')!,
                      onTap: onSettings,
                      child: const Upright(child: Icon(Icons.tune, size: 17, color: Color(0xFFE4E6E9))),
                    ),
            ),
            null => BodyButton(
              tooltip: 'Settings',
              onTap: onSettings,
              child: const Upright(child: Icon(Icons.tune)),
            ),
          },
        ],
      ),
    );
  }
}

/// Physical surround of the viewfinder: brass-edged eyepiece for film, LCD
/// bezel for digital.
class _ViewportBezel extends ConsumerWidget {
  const _ViewportBezel({required this.mode, required this.child});

  final AppMode mode;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = RetroPalette.of(context);
    final film = mode == AppMode.film;
    final frame = ref.watch(photoBodyProvider(mode))?.part(mode, 'frame');
    if (frame != null) {
      // The rendered frame round the screen (9-slice), over its edge.
      return Stack(
        children: [
          Padding(
            padding: EdgeInsets.all(film ? 9 : 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(film ? 7 : 4),
              child: ColoredBox(color: p.screen, child: child),
            ),
          ),
          Positioned.fill(child: BodySlice(frame)),
        ],
      );
    }
    return Container(
      padding: EdgeInsets.all(film ? 8 : 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(film ? 14 : 8),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: film
              ? [p.metal, p.metalDark, p.metal.withValues(alpha: 0.8)]
              : [const Color(0xFF3A3F46), const Color(0xFF1A1D21)],
        ),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4))],
      ),
      child: Container(
        decoration: BoxDecoration(color: p.screen, borderRadius: BorderRadius.circular(film ? 8 : 4)),
        child: child,
      ),
    );
  }
}

/// "Prints ready" banner. Hidden, it used to sit only just above the safe
/// area with no text, so an empty red box peeked out by the camera cutout.
/// It now parks well off-screen and keeps its last text while sliding away.
class _DarkroomBannerOverlay extends ConsumerStatefulWidget {
  const _DarkroomBannerOverlay();

  @override
  ConsumerState<_DarkroomBannerOverlay> createState() => _DarkroomBannerOverlayState();
}

class _DarkroomBannerOverlayState extends ConsumerState<_DarkroomBannerOverlay> {
  String _text = '';
  String? _note;

  @override
  Widget build(BuildContext context) {
    final banner = ref.watch(darkroomControllerProvider);
    final visible = banner != null;
    if (visible) {
      _text = banner.text;
      _note = banner.labNote;
    }
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, -3),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          child: IgnorePointer(
            ignoring: !visible,
            child: GestureDetector(
              onTap: () {
                ref.read(darkroomControllerProvider.notifier).dismissBanner();
                ref.read(pendingRouteProvider.notifier).request('corkboard');
              },
              child: Container(
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF3A0B0B),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFB71C1C)),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.light, color: Color(0xFFFF5252), size: 18),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _text,
                            style: const TextStyle(color: Color(0xFFFFCDD2), fontWeight: FontWeight.w600),
                          ),
                          if (_note != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              _note!,
                              style: const TextStyle(color: Color(0xFFFFE0B2), fontSize: 12.5, height: 1.3),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The other camera, peeking in from the edge of the screen: a slice of its
/// body (leatherette or brushed metal) with its name. Tap it, or pull it in,
/// to swap cameras. Film keeps the digital one to its right; digital keeps
/// the film one to its left (the way the bodies slide).
class _ModePeek extends StatefulWidget {
  const _ModePeek({required this.mode, required this.onSwap, required this.hidden});

  static const topFraction = 0.36;
  static const height = 150.0;

  final AppMode mode;
  final VoidCallback onSwap;

  /// Tucked away off the edge (a swap is under way).
  final bool hidden;

  @override
  State<_ModePeek> createState() => _ModePeekState();
}

class _ModePeekState extends State<_ModePeek> with SingleTickerProviderStateMixin {
  /// 0 = out, 1 = tucked away past the screen edge.
  late final AnimationController _tuck = AnimationController(
    vsync: this,
    value: widget.hidden ? 1 : 0,
    duration: const Duration(milliseconds: 260),
  );

  // Shown for a tag that has tucked away, until it springs out again (the
  // mode flips while it's hidden).
  late AppMode _shownMode = widget.mode;

  @override
  void didUpdateWidget(_ModePeek old) {
    super.didUpdateWidget(old);
    if (widget.hidden && !old.hidden) {
      // A quick tuck, with a little wind-up.
      unawaited(_tuck.animateTo(1, duration: const Duration(milliseconds: 220), curve: Curves.easeInBack));
    } else if (!widget.hidden && old.hidden) {
      setState(() => _shownMode = widget.mode);
      // Out again on a spring: overshoots and settles.
      unawaited(_tuck.animateTo(0, duration: const Duration(milliseconds: 700), curve: Curves.elasticOut));
    } else if (!widget.hidden && widget.mode != _shownMode) {
      _shownMode = widget.mode;
    }
  }

  @override
  void dispose() {
    _tuck.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _tuck,
      builder: (context, _) {
        final onRight = _shownMode == AppMode.film;
        // Slides out past its own edge (plus the touch padding).
        // (The spring's overshoot pushes it a little further in.)
        final shift = _tuck.value * 50;
        return Positioned(
          right: onRight ? -shift : null,
          left: onRight ? null : -shift,
          top: MediaQuery.sizeOf(context).height * _ModePeek.topFraction,
          // (the probe inside: a Positioned must sit right in the Stack)
          child: Probe(
            'camera.peek',
            child: IgnorePointer(ignoring: _tuck.value > 0.05, child: _tab(context, onRight)),
          ),
        );
      },
    );
  }

  Widget _tab(BuildContext context, bool onRight) {
    final mode = _shownMode;
    final onSwap = widget.onSwap;
    final other = mode == AppMode.film ? AppMode.digital : AppMode.film;
    final p = RetroPalette.ofBody(context, other);
    const w = 30.0, h = _ModePeek.height;
    final radius = onRight
        ? const BorderRadius.horizontal(left: Radius.circular(12))
        : const BorderRadius.horizontal(right: Radius.circular(12));
    return Semantics(
      button: true,
      label: other == AppMode.film ? 'Switch to the film camera' : 'Switch to the digital camera',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Pulling it in is the body's own sideways drag (CameraScreen).
        onTap: onSwap,
        child: Padding(
          // Generous, invisible touch area around the slim tab.
          padding: EdgeInsets.only(left: onRight ? 14 : 0, right: onRight ? 0 : 14),
          child: Container(
            width: w,
            height: h,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2))],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                SurfaceTexture(
                  leather: other == AppMode.film,
                  base: other == AppMode.film ? p.body : p.bodyHighlight,
                  light: p.bodyHighlight,
                  dark: p.bodyShadow,
                ),
                // Edge of the body catching the light.
                Align(
                  alignment: onRight ? Alignment.centerLeft : Alignment.centerRight,
                  child: Container(width: 2, color: p.bodyHighlight.withValues(alpha: 0.7)),
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(onRight ? Icons.chevron_left : Icons.chevron_right, size: 16, color: p.accent),
                    const SizedBox(height: 4),
                    RotatedBox(
                      quarterTurns: onRight ? 3 : 1,
                      child: Text(
                        other == AppMode.film ? 'FILM' : 'DIGITAL',
                        style: TextStyle(
                          color: p.text,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
