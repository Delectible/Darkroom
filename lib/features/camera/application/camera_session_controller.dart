import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_scene/scene.dart' as fs show releaseTransientRenderTargets;

import '../../../core/processing/photo_pipeline.dart';
import '../../../core/device/device_memory.dart';
import '../../../core/device/permissions.dart';
import '../../../core/providers.dart';
import '../../../core/diagnostics/speed_tests.dart';
import 'camera_log.dart';
import 'camera_ui_state.dart';
import 'lens_controller.dart';
import 'preview_probe.dart';
import '../../cameras/domain/camera_spec.dart';

enum SessionStatus { idle, initializing, ready, permissionDenied, noCamera, error }

@immutable
class CameraSessionState {
  const CameraSessionState({
    this.status = SessionStatus.idle,
    this.controller,
    this.message,
    this.hasFrontCamera = false,
    this.audioEnabled = true,
  });

  final SessionStatus status;

  /// Non-null only while [status] is ready. Widgets must never cache it.
  final CameraController? controller;
  final String? message;
  final bool hasFrontCamera;
  final bool audioEnabled;

  bool get isReady => status == SessionStatus.ready && controller != null;

  CameraSessionState copyWith({
    SessionStatus? status,
    CameraController? controller,
    bool clearController = false,
    String? message,
    bool? hasFrontCamera,
    bool? audioEnabled,
  }) => CameraSessionState(
    status: status ?? this.status,
    controller: clearController ? null : (controller ?? this.controller),
    message: message,
    hasFrontCamera: hasFrontCamera ?? this.hasFrontCamera,
    audioEnabled: audioEnabled ?? this.audioEnabled,
  );
}

@immutable
class _Config {
  const _Config(this.lens, this.preset, {this.ultraWide = false, this.tele = false, this.physical, this.fps});

  final CameraLensDirection lens;
  final ResolutionPreset preset;

  /// iPhone: the ultra-wide camera (the film camera's wide or fish-eye lens:
  /// Android reaches it by zooming below 1x, iOS's plugin offers it apart).
  final bool ultraWide;

  /// iPhone: the telephoto camera (the tele converter; Android reaches it by
  /// zooming to its ratio, see ZoomController).
  final bool tele;

  /// Android: the physical lens the back camera is pinned to (main,
  /// ultra-wide or telephoto, by the film lens), or null (as the phone likes).
  final String? physical;

  /// Speed Test: the camera's frame rate asked for (null: the plugin's
  /// default, 15-30 on the Pixel, where Android then caps the app at 60 Hz).
  final int? fps;

  @override
  bool operator ==(Object other) =>
      other is _Config &&
      other.lens == lens &&
      other.preset == preset &&
      other.ultraWide == ultraWide &&
      other.tele == tele &&
      other.physical == physical &&
      other.fps == fps;

  @override
  int get hashCode => Object.hash(lens, preset, ultraWide, tele, physical, fps);
}

/// Owns the one-and-only [CameraController].
///
/// "Camera is already in use" on Android happens when a second controller
/// opens the device before the first has fully released it — typically a
/// resume racing a pending dispose, a lens/preset switch during init, or an
/// init that completes after the app already went to the background.
///
/// This controller makes that impossible by construction:
///  * Callers never touch the CameraController lifecycle. They only change
///    the *desired* state (visible? which lens? which preset?).
///  * A single-flight reconcile loop drives the *actual* state towards the
///    desired one, one awaited step at a time. Bursts of lifecycle events
///    collapse into one final pass ([_dirty]).
///  * Release always (1) unmounts the preview, (2) finalises any recording,
///    (3) awaits dispose — before anything new is opened.
///  * An init that finishes after the target changed is disposed immediately.
///  * Transient failures (device still held by the previous session or
///    another app) are retried with exponential back-off; permission errors
///    are not retried until the user returns from Settings or taps retry.
class CameraSessionController extends Notifier<CameraSessionState> {
  CameraController? _controller;
  _Config? _controllerConfig;
  List<CameraDescription>? _cameras;

  /// The phone's camera list, asked for at launch (main.dart) alongside the
  /// rest of the start-up: on Android the first ask also starts CameraX,
  /// which takes a while on slower phones.
  static Future<List<CameraDescription>>? _early;
  static void prefetch() => _early ??= availableCameras();

  bool _screenVisible = true;
  bool _appVisible = true;
  bool _permissionBlocked = false;
  bool _wasBackgrounded = false;
  bool _audioDenied = false;

  bool _looping = false;
  bool _dirty = false;
  bool _errorPending = false;

  /// Called with the outgoing controller right before it is disposed, so an
  /// in-progress recording can be stopped and kept (see CaptureController).
  Future<void> Function(CameraController controller)? beforeRelease;

  @override
  CameraSessionState build() {
    ref.listen<AppLifecycleState>(appLifecycleProvider, (_, next) => _onLifecycle(next));
    // Re-open with a different sensor mode / lens when the selection changes.
    ref.listen(activeSpecProvider, (_, _) => _kick());
    ref.listen(lensProvider, (_, _) => _kick());
    // (iPhone: the wide lenses open its ultra-wide camera)
    ref.listen(filmLensProvider, (_, _) => _kick());
    ref.listen(activeFlashProvider, (_, next) => _applyFlash(_controller, next));
    // The microphone allowed again (the viewfinder's note, or Settings):
    // reopen with sound, so videos aren't silent until the next launch.
    ref.listen<Set<Perm>>(missingPermissionsProvider, (prev, next) {
      if (_audioDenied && !next.contains(Perm.microphone) && (prev ?? const {}).contains(Perm.microphone)) {
        _audioDenied = false;
        if (_controller?.value.isRecordingVideo ?? false) return;
        _controllerConfig = null;
        _kick();
      }
    });
    void unheld() => _kick();
    held.addListener(unheld);
    ref.onDispose(() => held.removeListener(unheld));
    // (Speed Test: the camera reopened at another frame rate)
    final rate = Listenable.merge([SpeedTests.cam60, SpeedTests.cam30]);
    rate.addListener(unheld);
    ref.onDispose(() => rate.removeListener(unheld));
    ref.onDispose(() {
      _screenVisible = false;
      final c = _controller;
      _controller = null;
      if (c != null) unawaited(_safeDispose(c));
    });
    _appVisible =
        (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed;
    Future.microtask(_kick);
    return const CameraSessionState();
  }

  // ---- desired-state inputs --------------------------------------------------

  /// The camera screen is (not) the top-most route.
  void setScreenVisible(bool visible) {
    if (visible != _screenVisible) CameraLog.add(visible ? 'screen shown' : 'screen covered');
    _screenVisible = visible;
    if (!visible) _releaseLater();
    _kick();
  }

  /// The 3D cameras' drawing buffers (about 80 MB each on a Pixel 9 Pro):
  /// let go once the camera screen has been covered a moment (after the
  /// cover's slide, so they aren't made again mid-slide) or the app has left.
  /// The next frame of a 3D camera makes them again.
  void _releaseLater() {
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (_screenVisible && _appVisible) return;
      final bytes = fs.releaseTransientRenderTargets();
      if (bytes > 0) CameraLog.add('3D buffers let go (${bytes >> 20} MB)');
    });
  }

  /// Whether the camera screen has asked for the camera (see [setScreenVisible]).
  bool get screenVisible => _screenVisible;

  /// "Grant access" button.
  void retry() {
    _permissionBlocked = false;
    _kick();
  }

  void _onLifecycle(AppLifecycleState s) {
    CameraLog.add('app ${s.name}');
    switch (s) {
      case AppLifecycleState.resumed:
        _appVisible = true;
        // iPhone: a system prompt over a running camera (a permission ask)
        // can leave its picture frozen with no error, and the frame check
        // can't always tell. Covered for a second or more: open it afresh.
        final covered = _inactiveAt == null ? Duration.zero : DateTime.now().difference(_inactiveAt!);
        _inactiveAt = null;
        if (defaultTargetPlatform == TargetPlatform.iOS &&
            !_wasBackgrounded &&
            covered >= const Duration(seconds: 1) &&
            _controller != null &&
            !(_controller!.value.isRecordingVideo)) {
          CameraLog.add('reopening after a ${covered.inMilliseconds} ms interruption');
          _controllerConfig = null;
        }
        // Coming back from the background (e.g. from the Settings app) is
        // the moment to try again after a permission denial. A mere
        // inactive->resumed blip (the permission dialog itself) is not.
        if (_wasBackgrounded) _permissionBlocked = false;
        _wasBackgrounded = false;
      case AppLifecycleState.inactive:
        _inactiveAt ??= DateTime.now();
        // Not a reason to close the camera: Android reports "inactive" for
        // any focus blip (notification shade, system dialogs, the camera
        // privacy chip...), and closing/reopening on each one made the
        // viewfinder drop out over and over on a Pixel 9 Pro. Only a real
        // background (hidden / paused) releases it.
        break;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _appVisible = false;
        _wasBackgrounded = true;
        _releaseLater();
    }
    _kick();
  }

  /// When the app last went inactive (a system prompt, Control Center).
  DateTime? _inactiveAt;

  bool _askedTele = false;

  /// Lens pinning given up on (the phone refused it): the lenses known, but
  /// not pinnable.
  void _unpin() {
    final t = ref.read(teleProvider);
    if (t == null) return;
    ref.read(teleProvider.notifier).set(Tele(t.ratio != null, t.ratio));
  }

  /// Android: whether the back camera has a telephoto, and its zoom (asked of
  /// the phone once; logged with the lenses it found).
  Future<void> _readTele() async {
    try {
      final m = await const MethodChannel('darkroom/display').invokeMapMethod<String, Object?>('tele');
      final ratio = (m?['ratio'] as num?)?.toDouble();
      final mainId = m?['mainId'] as String?,
          wideId = m?['wideId'] as String?,
          teleId = m?['teleId'] as String?;
      CameraLog.add(
        'back lenses: ${m?['lenses'] ?? '?'}; tele ${ratio == null ? 'none' : 'at ${ratio.toStringAsFixed(1)}x'}'
        '; ${mainId == null ? 'not pinnable (zoom limits)' : 'pinned: main $mainId, wide ${wideId ?? '-'}, tele ${teleId ?? '-'}'}'
        '${m?['error'] == null ? '' : ' (${m!['error']})'}',
      );
      if (!ref.mounted) return;
      final has = mainId != null ? teleId != null : ratio != null;
      ref.read(teleProvider.notifier).set(Tele(has, ratio, mainId, wideId, teleId));
      // (pinned, the main lens zooms from 1x: the ultra-wide is known from here)
      if (mainId != null) ref.read(ultraWideProvider.notifier).set(wideId != null);
    } catch (e) {
      CameraLog.add('back lenses unreadable: $e');
      if (ref.mounted) ref.read(teleProvider.notifier).set(const Tele(false));
    }
  }

  /// Whether a lens that changes the phone's camera restarts it (iPhone, and
  /// Android pinned): the lens change waits for the restart, not a zoom.
  bool get lensChangeRestarts =>
      defaultTargetPlatform == TargetPlatform.iOS || (ref.read(teleProvider)?.pinnable ?? false);

  bool get _wantActive => _screenVisible && _appVisible && !_permissionBlocked && !held.value;

  /// The first-run welcome tour (or an invite's join screen) is up: the
  /// camera stays shut, whoever reads it (the Camera Control bridge starts
  /// at launch), so iOS asks for it on the tour's permission page, not
  /// before the first screen, and the tour's own check is the only camera.
  static final held = ValueNotifier<bool>(false);

  _Config get _wantConfig {
    final spec = ref.read(activeSpecProvider);
    final direction = ref.read(lensProvider);
    final lens = ref.read(filmLensProvider);
    final ultraWide =
        defaultTargetPlatform == TargetPlatform.iOS &&
        direction == CameraLensDirection.back &&
        (lens == LensKind.wide || lens == LensKind.fisheye) &&
        (_cameras?.any((c) => c.lensType == CameraLensType.ultraWide) ?? true);
    final tele =
        defaultTargetPlatform == TargetPlatform.iOS &&
        direction == CameraLensDirection.back &&
        lens == LensKind.tele &&
        (_cameras?.any((c) => c.lensType == CameraLensType.telephoto) ?? false);
    final lenses = ref.read(teleProvider);
    final physical =
        defaultTargetPlatform == TargetPlatform.android &&
            direction == CameraLensDirection.back &&
            lenses != null &&
            lenses.pinnable
        ? lenses.idFor(lens)
        : null;
    final fps = SpeedTests.cam60.value ? 60 : (SpeedTests.cam30.value ? 30 : null);
    return _Config(direction, presetFor(spec), ultraWide: ultraWide, tele: tele, physical: physical, fps: fps);
  }

  // ---- reconcile loop --------------------------------------------------------

  void _kick() {
    if (_looping) {
      _dirty = true;
      return;
    }
    _looping = true;
    unawaited(_loop());
  }

  Future<void> _loop() async {
    try {
      do {
        _dirty = false;
        await _reconcile();
      } while (_dirty && ref.mounted);
    } catch (e, st) {
      debugPrint('Camera reconcile failed: $e\n$st');
    } finally {
      _looping = false;
    }
  }

  Future<void> _reconcile() async {
    if (!ref.mounted) return;
    if (!_wantActive) {
      await _release();
      return;
    }
    // Android: the back camera's lenses, known before it first opens (so it
    // opens pinned to the right one, not opened twice).
    if (defaultTargetPlatform == TargetPlatform.android && !_askedTele) {
      _askedTele = true;
      await _readTele();
      if (!ref.mounted) return;
    }
    final want = _wantConfig;
    final c = _controller;
    if (c != null && _controllerConfig == want && c.value.isInitialized && !c.value.hasError) {
      return;
    }
    await _release();
    if (_dirty) return; // target moved while releasing; loop again
    if (_restNext) {
      _restNext = false;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (_dirty || !ref.mounted) return;
    }
    await _acquire(want);
  }

  Future<void> _acquire(_Config cfg) async {
    state = state.copyWith(status: SessionStatus.initializing, clearController: true);
    try {
      final early = _early;
      _early = null;
      _cameras ??= await (early ?? availableCameras());
    } on CameraException catch (e) {
      state = state.copyWith(status: SessionStatus.error, message: e.description);
      return;
    }
    final cams = _cameras!;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      ref.read(ultraWideProvider.notifier).set(cams.any((c) => c.lensType == CameraLensType.ultraWide));
      ref
          .read(teleProvider.notifier)
          .set(
            Tele(
              cams.any(
                (c) => c.lensDirection == CameraLensDirection.back && c.lensType == CameraLensType.telephoto,
              ),
            ),
          );
    }
    if (cams.isEmpty) {
      state = state.copyWith(status: SessionStatus.noCamera, message: 'No camera found');
      return;
    }
    // The main camera that way (iOS lists its ultra-wide and tele apart:
    // never one of those by accident), or the ultra-wide when asked.
    final facing = cams.where((c) => c.lensDirection == cfg.lens).toList();
    final desc = cfg.tele && facing.any((c) => c.lensType == CameraLensType.telephoto)
        ? facing.firstWhere((c) => c.lensType == CameraLensType.telephoto)
        : cfg.ultraWide && facing.any((c) => c.lensType == CameraLensType.ultraWide)
        ? facing.firstWhere((c) => c.lensType == CameraLensType.ultraWide)
        : facing.firstWhere(
            (c) => c.lensType == CameraLensType.wide,
            orElse: () => facing.firstWhere(
              (c) => c.lensType == CameraLensType.unknown,
              orElse: () => facing.isNotEmpty ? facing.first : cams.first,
            ),
          );
    final film = ref.read(filmLensProvider);
    CameraLog.add(
      'open ${cfg.lens.name} ${cfg.preset.name}'
      '${cfg.ultraWide ? ' ultra-wide' : ''}${film == LensKind.standard ? '' : ' (${film.name} lens)'}',
    );
    final hasFront = cams.any((c) => c.lensDirection == CameraLensDirection.front);

    // Android: pin the back camera to the lens it wants (our camera plugin's
    // patch reads it as the camera opens); null lets the phone choose.
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await const MethodChannel('darkroom/display').invokeMethod<void>('pinLens', cfg.physical);
        if (cfg.physical != null) CameraLog.add('lens pinned: ${cfg.physical}');
      } catch (_) {}
    }
    const maxAttempts = 4;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (!ref.mounted || _dirty || !_wantActive) return;
      final c = CameraController(desc, cfg.preset, enableAudio: !_audioDenied, fps: cfg.fps);
      if (cfg.fps != null) CameraLog.add('camera asked for ${cfg.fps} fps');
      try {
        await c.initialize();
      } on CameraException catch (e) {
        CameraLog.add('open failed: ${e.code} ${e.description ?? ''}');
        await _safeDispose(c);
        if (isCameraPermissionError(e.code)) {
          _permissionBlocked = true;
          state = state.copyWith(
            status: SessionStatus.permissionDenied,
            message: 'Camera access is off. Allow it in Settings to start shooting.',
          );
          return;
        }
        if (isAudioPermissionError(e.code) && !_audioDenied) {
          // Keep shooting: videos will simply be silent.
          _audioDenied = true;
          continue;
        }
        // A phone that won't stream from one lens alone: unpinned from here
        // on (zoom limits keep it off the other lenses, as before pinning).
        if (cfg.physical != null && attempt == 1) {
          CameraLog.add('pinned lens refused: zoom limits instead');
          _unpin();
          _dirty = true;
          return;
        }
        if (attempt < maxAttempts - 1) {
          // Most likely the HAL hasn't released the previous session yet.
          await Future<void>.delayed(Duration(milliseconds: 250 * (1 << attempt)));
          continue;
        }
        state = state.copyWith(status: SessionStatus.error, message: e.description ?? e.code);
        return;
      }

      // The world may have changed while we were awaiting initialize().
      if (!ref.mounted || !_wantActive || _wantConfig != cfg) {
        CameraLog.add('opened, but no longer wanted');
        await _safeDispose(c);
        _dirty = true;
        return;
      }
      // Keep the sensor output portrait no matter how the phone is held: our
      // UI never rotates, and an unlocked iOS session would rotate the
      // preview buffer itself. Landscape shots are re-oriented in processing
      // from CameraValue.deviceOrientation (see CaptureController).
      try {
        await c.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } on CameraException catch (e) {
        // Not fatal: the processing pipeline also handles landscape buffers.
        CameraLog.add('portrait lock failed: ${e.code} ${e.description ?? ''}');
      }
      // Zero shutter lag (camera 0.12.2: Android, iOS 17+): the photo is a
      // frame the camera already holds from the moment you press, not a
      // fresh capture after it (the phone turns it off itself for a flash).
      // It keeps a few full frames in memory: not on phones low on RAM.
      if (!DeviceMemory.low) {
        try {
          if (await c.isZeroShutterLagSupported()) {
            await c.setZeroShutterLagEnabled(true);
            CameraLog.add('zero shutter lag');
          }
        } on CameraException {
          // (not on this camera)
        }
      }
      _controller = c;
      _controllerConfig = cfg;
      CameraLog.add('ready');
      c.addListener(_onControllerValue);
      unawaited(_watchFrames(c));
      await _applyFlash(c, ref.read(activeFlashProvider));
      state = CameraSessionState(
        status: SessionStatus.ready,
        controller: c,
        hasFrontCamera: hasFront,
        audioEnabled: !_audioDenied,
      );
      return;
    }
  }

  Future<void> _release() async {
    final c = _controller;
    if (c == null) {
      if (state.status == SessionStatus.ready || state.status == SessionStatus.initializing) {
        state = state.copyWith(status: SessionStatus.idle, clearController: true);
      }
      return;
    }
    _controller = null;
    _controllerConfig = null;
    c.removeListener(_onControllerValue);
    CameraLog.add('close');

    // 1. Unmount the preview so nothing builds a disposed controller. When
    //    the app is backgrounded no frame may come, so don't wait forever.
    state = state.copyWith(status: SessionStatus.idle, clearController: true);
    await WidgetsBinding.instance.endOfFrame.timeout(const Duration(milliseconds: 120), onTimeout: () {});

    // 2. Keep an in-progress recording instead of losing it.
    if (c.value.isRecordingVideo) {
      try {
        await beforeRelease?.call(c);
      } catch (e) {
        debugPrint('Finalising recording failed: $e');
      }
    }

    // 3. Fully release the hardware before anyone may open it again.
    await _safeDispose(c);
  }

  void _onControllerValue() {
    final c = _controller;
    if (c == null) return;
    // Device evicted us (another app grabbed the camera, HAL error...).
    if (c.value.hasError && !c.value.isRecordingVideo && !_errorPending) {
      debugPrint('Camera error: ${c.value.errorDescription}');
      CameraLog.add('camera error: ${c.value.errorDescription}');
      // Give the device a moment before reopening, so an error storm can't
      // turn into an open/close loop.
      _errorPending = true;
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        _errorPending = false;
        if (ref.mounted) _kick();
      });
    }
  }

  /// Reopens for a frozen picture since frames last came (not forever).
  int _frozenReopens = 0;

  /// The next open waits a moment first, with the camera list read afresh
  /// (the last try for a picture that stayed frozen through two reopens:
  /// after a trip to the background the Pixel's camera can need a rest).
  bool _restNext = false;

  /// "Ready" only means the camera opened: check that the viewfinder is
  /// really getting frames, now and every few seconds while it's open (see
  /// [PreviewProbe]), log what it finds, and reopen a frozen camera.
  Future<void> _watchFrames(CameraController c) async {
    bool still() => _controller == c && ref.mounted;
    final ready = DateTime.now();
    int ms() => DateTime.now().difference(ready).inMilliseconds;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    // The still over the viewfinder goes once the camera's live.
    var waited = 0;
    while (!PreviewProbe.mounted) {
      if (!still()) return;
      if (++waited == 40) CameraLog.add('still over the viewfinder ${ms()} ms after ready');
      if (waited > 480) return;
      await Future<void>.delayed(const Duration(milliseconds: 125));
    }
    if (waited >= 40) CameraLog.add('live picture shown ${ms()} ms after ready');
    var first = true;
    var frozen = false;
    while (still()) {
      var moving = await PreviewProbe.moving();
      // (a perfectly still scene: look once more, for longer)
      if (moving == false && still()) {
        moving = await PreviewProbe.moving(gap: const Duration(milliseconds: 900));
      }
      if (!still()) return;
      if (moving == null) {
        if (first) CameraLog.add("frames: can't tell");
      } else if (moving) {
        if (first || frozen) CameraLog.add('frames ok${first ? '' : ' again'} (${ms()} ms after ready)');
        _frozenReopens = 0;
        frozen = false;
      } else if (!frozen) {
        frozen = true;
        CameraLog.add('no frames: picture frozen ${ms()} ms after ready');
        // (pinned to one lens and frozen twice running: perhaps the phone
        // won't stream from that lens alone; unpinned from here on)
        if (_controllerConfig?.physical != null && _frozenReopens == 1 && !c.value.isRecordingVideo) {
          CameraLog.add('pinned lens gave no frames: zoom limits instead');
          _unpin();
        }
        if (_frozenReopens < 3 && !c.value.isRecordingVideo) {
          _frozenReopens++;
          if (_frozenReopens == 3) {
            _restNext = true;
            _cameras = null;
          }
          CameraLog.add('reopening for the frozen picture${_restNext ? ' (after a rest)' : ''}');
          _controllerConfig = null;
          _kick();
          return;
        }
      }
      first = false;
      await Future<void>.delayed(const Duration(seconds: 6));
    }
  }

  Future<void> _applyFlash(CameraController? c, FlashSetting flash) async {
    if (c == null || !c.value.isInitialized || c.value.isRecordingVideo) return;
    try {
      await c.setFlashMode(switch (flash) {
        FlashSetting.auto => FlashMode.auto,
        FlashSetting.on => FlashMode.always,
        FlashSetting.off => FlashMode.off,
      });
    } on CameraException {
      // Front cameras usually have no flash unit; the simulated flash grade
      // still applies in processing.
    }
  }

  static Future<void> _safeDispose(CameraController c) async {
    try {
      await c.dispose();
    } catch (e) {
      debugPrint('Camera dispose: $e');
    }
  }

  static bool isCameraPermissionError(String code) => const {
    'CameraAccessDenied',
    'CameraAccessDeniedWithoutPrompt',
    'CameraAccessRestricted',
    'cameraPermission',
  }.contains(code);

  static bool isAudioPermissionError(String code) =>
      const {'AudioAccessDenied', 'AudioAccessDeniedWithoutPrompt', 'AudioAccessRestricted'}.contains(code);
}

final cameraSessionProvider = NotifierProvider<CameraSessionController, CameraSessionState>(
  CameraSessionController.new,
);
