import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device/physical_orientation.dart';
import '../../../core/monetization/allowance.dart';
import '../../party/application/party_state.dart';
import '../../../core/processing/capture_processor.dart';
import '../../../core/processing/photo_pipeline.dart';
import '../../../core/providers.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../settings/application/settings_controllers.dart';
import 'camera_session_controller.dart';
import 'exposure_controller.dart';
import 'lens_controller.dart';
import 'multi_exposure_controller.dart';
import 'special_controller.dart';
import 'camera_ui_state.dart';
import 'lab_note.dart';
import 'zoom_controller.dart';
import '../../../core/device/battery.dart';
import '../../../core/device/haptics.dart';
import '../../../core/device/screen_flash.dart';
import 'camera_log.dart';
import 'preview_probe.dart';

@immutable
class CaptureState {
  const CaptureState({
    this.busy = false,
    this.recordingSince,
    this.shutterCount = 0,
    this.flashFired = false,
    this.message,
    this.countdown,
  });

  /// The self-timer's seconds to go (null: not running).
  final int? countdown;

  /// A still is between shutter press and the file being handed off.
  final bool busy;
  final DateTime? recordingSince;

  /// Increments on every shutter press (drives the blink animation
  /// immediately, before the capture even returns => zero perceived lag).
  final int shutterCount;
  final bool flashFired;
  final String? message;

  bool get isRecording => recordingSince != null;

  CaptureState copyWith({
    bool? busy,
    DateTime? recordingSince,
    bool clearRecording = false,
    int? shutterCount,
    bool? flashFired,
    String? message,
    int? countdown,
    bool clearCountdown = false,
  }) => CaptureState(
    busy: busy ?? this.busy,
    recordingSince: clearRecording ? null : (recordingSince ?? this.recordingSince),
    shutterCount: shutterCount ?? this.shutterCount,
    flashFired: flashFired ?? this.flashFired,
    message: message,
    countdown: clearCountdown ? null : (countdown ?? this.countdown),
  );
}

class CaptureController extends Notifier<CaptureState> {
  Timer? _maxLengthTimer;
  CaptureContext? _recordingContext;

  /// Zoom motor positions during the current take (see VideoJob.zoomTrack).
  List<double>? _zoomTrack;

  void _recordZoom(ZoomState z) {
    final track = _zoomTrack;
    final since = state.recordingSince;
    if (track == null || since == null) return;
    final ms = DateTime.now().difference(since).inMilliseconds.toDouble();
    // ~20 samples a second is plenty: the motor moves linearly between them
    // (and where it came to rest is always kept).
    final lastMs = track.length >= 2 ? track[track.length - 2] : -1e9;
    if (z.moving && ms - lastMs < 50) return;
    track
      ..add(ms)
      ..add(double.parse(z.fraction.toStringAsFixed(4)));
  }

  @override
  CaptureState build() {
    final session = ref.read(cameraSessionProvider.notifier);
    session.beforeRelease = _finaliseRecordingOn;
    ref.listen<ZoomState>(zoomProvider, (_, z) => _recordZoom(z));
    // (another camera: its timer stops)
    ref.listen(activeSpecProvider, (_, _) => _cancelTimer());
    ref.onDispose(() {
      _maxLengthTimer?.cancel();
      _selfTimer?.cancel();
      session.beforeRelease = null;
    });
    return const CaptureState();
  }

  CaptureContext _context(CameraController c) {
    final spec = ref.read(activeSpecProvider);
    final local = ref.read(activeCameraSettingsProvider);
    final special = ref.read(activeSpecialModeProvider);
    return CaptureContext(
      spec: spec,
      aspect: spec.aspectLocked ? spec.defaultAspect : local.aspect,
      previewAspect: c.value.previewSize == null ? 4 / 3 : c.value.aspectRatio,
      flash: ref.read(activeFlashProvider),
      timestamp: spec.supportsTimestamp && local.timestamp,
      global: ref.read(globalSettingsProvider),
      grain: local.grain,
      exposureComp: spec.exposure == null ? 0 : ref.read(exposureCompProvider),
      lens: ref.read(filmLensProvider),
      glass: ref.read(filmLensProvider) == LensKind.colorFilter ? ref.read(filterGlassProvider) : null,
      leak: spec.special == CameraSpecial.lightLeak && special > 0,
      colorFx: ref.read(activeColorFxProvider),
      slow: spec.special == CameraSpecial.slow && special > 0,
      // (only on one of the event's cameras: never a stray shot into it)
      partyId: ref.read(partyShootingProvider)?.knownRolls.contains(spec.id) == true
          ? ref.read(partyShootingProvider)!.id
          : null,
      // Gravity, not c.value.deviceOrientation: with the activity locked to
      // portrait the plugin keeps reporting portraitUp.
      rotationTurns: rotationTurnsFor(
        ref.read(physicalOrientationProvider),
        front: c.description.lensDirection == CameraLensDirection.front,
      ),
    );
  }

  /// Device orientation -> clockwise quarter turns that make the (portrait
  /// locked) capture upright. Front lenses rotate the other way, like the
  /// platforms' own JPEG-orientation formula (sensor -/+ device rotation).
  static int rotationTurnsFor(DeviceOrientation o, {required bool front}) {
    final back = switch (o) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 3, // phone turned CCW => rotate CCW
      DeviceOrientation.portraitDown => 2,
      DeviceOrientation.landscapeRight => 1,
    };
    return front ? (4 - back) % 4 : back;
  }

  CameraController? get _ready {
    final s = ref.read(cameraSessionProvider);
    final c = s.controller;
    if (!s.isReady || c == null || !c.value.isInitialized) return null;
    return c;
  }

  /// Still capture. UI feedback happens synchronously; the slow parts
  /// (sensor readout, file move, processing) are awaited off the gesture.
  /// The one shutter action: the camera style decides the medium.
  Future<void> shutter() => ref.read(activeSpecProvider).recordsVideo ? toggleRecording() : takePhoto();

  /// The self-timer (instant's special): the press starts 10 s, ticking
  /// each second; pressed again, it stops.
  Timer? _selfTimer;
  static const selfTimerSeconds = 10;

  bool _startTimer() {
    final spec = ref.read(activeSpecProvider);
    if (spec.special != CameraSpecial.selfTimer || ref.read(activeSpecialModeProvider) == 0) return false;
    if (state.countdown != null) {
      _cancelTimer();
      Haptics.cue('timer.cancel');
      return true;
    }
    if (_ready == null || state.busy) return true;
    Haptics.cue('timer.start');
    state = state.copyWith(countdown: selfTimerSeconds);
    _selfTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final left = (state.countdown ?? 1) - 1;
      if (left <= 0) {
        _cancelTimer();
        unawaited(takePhoto(fromTimer: true));
        return;
      }
      // (the last three quicker, like the lamp's blink)
      Haptics.cue(left <= 3 ? 'timer.tick.last' : 'timer.tick');
      state = state.copyWith(countdown: left);
    });
    return true;
  }

  void cancelTimer() => _cancelTimer();

  void _cancelTimer() {
    _selfTimer?.cancel();
    _selfTimer = null;
    if (state.countdown != null) state = state.copyWith(clearCountdown: true);
  }

  /// The live picture darker than this (0..1): auto flash fires on the
  /// front camera.
  static const _darkPreview = 0.22;

  Future<void> takePhoto({bool fromTimer = false}) async {
    if (!fromTimer && _startTimer()) return;
    final c = _ready;
    if (c == null || state.busy || c.value.isTakingPicture) return;
    if (ref.read(activeSpecProvider).recordsVideo) return;
    if (ref.read(allowanceProvider.notifier).check(ref.read(activeSpecProvider)) != null) return;
    final ctx = _context(c);
    final pressed = Stopwatch()..start();
    // (a press of the button cues the shutter with its sound, ShutterButton)
    if (fromTimer) Haptics.cue('timer.fire', variant: ref.read(activeSpecProvider).id);
    // The screen's shutter blink at the moment of the photo: at once without
    // flash; with it (or the screen flash) the phone first meters with a
    // pre-flash, up to a second or so, so the blink waits for the capture
    // (a blink at the press read as "done" while it wasn't).
    final later = ctx.flash != FlashSetting.off;
    state = state.copyWith(
      busy: true,
      shutterCount: later ? state.shutterCount : state.shutterCount + 1,
      flashFired: ctx.flash == FlashSetting.on,
    );
    try {
      // The front camera has no flash unit: the screen lights the face
      // (always when on; on auto, in the dark).
      final front = c.description.lensDirection == CameraLensDirection.front;
      final screenFlash =
          front &&
          (ctx.flash == FlashSetting.on ||
              ctx.flash == FlashSetting.auto && ((await PreviewProbe.brightness()) ?? 1) < _darkPreview);
      final how = screenFlash
          ? 'screen flash'
          : (ctx.flash == FlashSetting.off ? 'no flash' : 'flash ${ctx.flash.name}');
      final file = screenFlash ? await ScreenFlash.during(c.takePicture) : await c.takePicture();
      CameraLog.add('photo: ${pressed.elapsedMilliseconds} ms press to capture ($how)');
      if (later) {
        // (the blink at the capture, after the pre-flash)
        state = state.copyWith(shutterCount: state.shutterCount + 1);
        Haptics.cue('shutter.flash', variant: ctx.spec.id);
      }
      // Multiple exposure: the first is held (no frame used), the second
      // lands on it and the two go on as one capture.
      final path = file.path;
      final me = ref.read(multiExposureProvider);
      (String, LensKind)? firstExposure;
      if (me.armed && ctx.spec.special == CameraSpecial.multipleExposure) {
        final first = me.first;
        if (first == null) {
          await ref.read(multiExposureProvider.notifier).hold(path, ctx.lens);
          state = state.copyWith(busy: false);
          return;
        }
        // The second exposure goes to the darkroom at once, like any shot,
        // with the first (each through its own lens) to be added on there.
        firstExposure = (first, me.firstLens);
        ref.read(multiExposureProvider.notifier).done();
      }
      // Read before the hand-off moves the file.
      final note = await LabNote.forFile(
        ctx.spec,
        path,
        flash: ctx.flash != FlashSetting.off,
        exposureComp: ctx.exposureComp,
        glass: ctx.glass?.name,
      );
      // Hand-off: moves the file into our cache + writes the queue row.
      // Processing then continues in the background isolate.
      final id = await ref
          .read(captureProcessorProvider)
          .enqueuePhoto(path, ctx, firstExposure: firstExposure);
      // The lab says so once the print is developed (DarkroomController).
      if (note != null) await LabNote.keep(ref.read(sharedPrefsProvider), id, note);
      ref.read(allowanceProvider.notifier).usePhoto(ctx.spec);
      state = state.copyWith(busy: false);
      unawaited(_maybeAskNotificationPermission(ctx));
    } on CameraException catch (e) {
      state = state.copyWith(busy: false, message: 'Capture failed: ${e.description ?? e.code}');
    } catch (e) {
      state = state.copyWith(busy: false, message: 'Capture failed: $e');
    }
  }

  Future<void> startRecording() async {
    final c = _ready;
    if (c == null || state.isRecording || c.value.isRecordingVideo) return;
    final spec = ref.read(activeSpecProvider);
    if (!spec.recordsVideo) return;
    final allowance = ref.read(allowanceProvider.notifier);
    if (allowance.check(spec) != null) return;
    // The free version's film / battery left caps the take.
    final maxSeconds = math.max(
      1,
      math.min(spec.videoMaxSeconds, allowance.videoSecondsLeft(spec) ?? spec.videoMaxSeconds),
    );
    final ctx = _context(c);
    // (the press cued record.start with its sound, ShutterButton)
    try {
      await c.prepareForVideoRecording();
      if (ctx.flash == FlashSetting.on) {
        try {
          await c.setFlashMode(FlashMode.torch);
        } on CameraException {
          // no torch on this lens
        }
      }
      await c.startVideoRecording();
      Haptics.cue('record.started', variant: spec.id);
      _recordingContext = ctx;
      state = state.copyWith(recordingSince: DateTime.now());
      _zoomTrack = spec.zoom == null ? null : [0, ref.read(zoomProvider).fraction];
      _maxLengthTimer?.cancel();
      _maxLengthTimer = Timer(Duration(seconds: maxSeconds), stopRecording);
    } on CameraException catch (e) {
      state = state.copyWith(message: 'Could not start recording: ${e.description ?? e.code}');
    }
  }

  Future<void> stopRecording() async {
    final c = _ready;
    if (c == null || !c.value.isRecordingVideo) {
      state = state.copyWith(clearRecording: true);
      return;
    }
    await _finaliseRecordingOn(c);
  }

  Future<void> toggleRecording() => state.isRecording ? stopRecording() : startRecording();

  /// A clip smaller than this holds no picture (the owner's iPhone, 24
  /// December: an empty file was queued, and showed as a corrupt one).
  static const emptyClip = 1024;

  @visibleForTesting
  static String recordingFailed(CameraException e) => e.code == 'emptyRecording'
      ? 'Nothing was recorded. Please try again.'
      : 'Recording failed: ${e.description ?? e.code}';

  /// Stops the recording on [c] and queues the clip. Also used by the session
  /// controller when the app is backgrounded mid-recording.
  Future<void> _finaliseRecordingOn(CameraController c) async {
    _maxLengthTimer?.cancel();
    final since = state.recordingSince ?? DateTime.now();
    final ctx = _recordingContext ?? _context(c);
    _recordingContext = null;
    final zoomTrack = _zoomTrack ?? const <double>[];
    _zoomTrack = null;
    state = state.copyWith(clearRecording: true);
    try {
      final file = await c.stopVideoRecording();
      final bytes = await File(file.path).length();
      CameraLog.add('recorded ${DateTime.now().difference(since).inMilliseconds} ms, $bytes bytes');
      if (bytes < emptyClip) {
        unawaited(File(file.path).delete().then((_) {}, onError: (_) {}));
        throw CameraException('emptyRecording', null);
      }
      ref.read(allowanceProvider.notifier).useVideo(ctx.spec, DateTime.now().difference(since));
      Haptics.cue('record.saved');
      try {
        await c.setFlashMode(FlashMode.off);
        await c.setFlashMode(switch (ctx.flash) {
          FlashSetting.auto => FlashMode.auto,
          FlashSetting.on => FlashMode.always,
          FlashSetting.off => FlashMode.off,
        });
      } on CameraException {
        // ignore
      }
      await ref
          .read(captureProcessorProvider)
          .enqueueVideo(
            file.path,
            ctx,
            startedAt: since,
            duration: DateTime.now().difference(since),
            // Only worth burning in if the zoom actually moved.
            zoomTrack: zoomTrack.length > 2 ? zoomTrack : const [],
            batteryBars: Battery.bars(await Battery.level()),
          );
      unawaited(_maybeAskNotificationPermission(ctx));
    } on CameraException catch (e) {
      CameraLog.add('recording failed after ${DateTime.now().difference(since).inMilliseconds} ms: $e');
      state = state.copyWith(message: recordingFailed(e));
    }
  }

  /// Asks for notification permission in context — the first time a shot
  /// actually goes into the darkroom — rather than on a cold first launch.
  Future<void> _maybeAskNotificationPermission(CaptureContext ctx) async {
    if (ctx.spec.mode != AppMode.film || !ctx.global.darkroomEnabled) return;
    if (!ctx.global.notificationsEnabled) return;
    final db = ref.read(appDatabaseProvider);
    if (await db.getValue('notifications.asked') != null) return;
    await db.setValue('notifications.asked', '1');
    await ref.read(notificationServiceProvider).requestPermission();
  }

  void clearMessage() {
    if (state.message != null) state = state.copyWith();
  }
}

final captureControllerProvider = NotifierProvider<CaptureController, CaptureState>(CaptureController.new);
