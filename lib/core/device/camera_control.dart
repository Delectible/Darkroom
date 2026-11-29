import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/camera/application/camera_log.dart';
import '../../features/camera/application/camera_ui_state.dart' show activeSpecProvider;
import '../../features/camera/application/exposure_controller.dart';
import '../../features/camera/application/lens_controller.dart';
import '../../features/camera/application/zoom_controller.dart';
import '../../features/cameras/domain/camera_spec.dart' show LensKind;

/// Whether this iPhone has the Camera Control button (iOS 18's capture
/// session supports on-device controls only there; AppDelegate). Read once
/// at launch. With it, the volume buttons are only ever the shutter, as the
/// Camera Control is: iOS reports its press as volume-down, so volume zoom
/// would have swallowed it (the setting is hidden).
class CameraControl {
  CameraControl._();

  static const _channel = MethodChannel('darkroom/device');

  static bool present = false;

  static Future<void> read() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      present = await _channel.invokeMethod<bool>('cameraControl') ?? false;
    } catch (_) {
      present = false;
    }
  }
}

/// The Camera Control's light-press overlay (iPhone 16 and later): a Zoom
/// slider, an Exposure slider and a Lens picker for the camera in hand,
/// each only where that camera has it (film bodies don't zoom, one-lens
/// bodies have no picker). Our copy of the iPhone camera plugin puts them
/// on its session (packages/camera_avfoundation, DarkroomControls.swift);
/// what's turned there comes back here and goes through the app's own
/// controllers (their limits, steps and lenses), as a touch would. The
/// button's events go to Debug > Camera Log.
abstract final class CameraControlBridge {
  static const _channel = MethodChannel('darkroom/camera_control');

  static String? _shape;
  static Timer? _settle;

  static void start(ProviderContainer container) {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'changed':
          final a = call.arguments as Map;
          _changed(container, a['control'] as String?, (a['value'] as num?)?.toDouble());
        case 'event':
          CameraLog.add('Camera Control: ${call.arguments}');
        case 'frames':
          final a = call.arguments as Map;
          CameraFrames.portrait.value = a['portrait'] == true;
      }
    });
    void update() => _send(container);
    container.listen(activeSpecProvider, (_, _) => update());
    container.listen(zoomProvider, (_, _) => update());
    container.listen(exposureCompProvider, (_, _) => update());
    container.listen(filmLensProvider, (_, _) => update());
    container.listen(ultraWideProvider, (_, _) => update());
    container.listen(teleProvider, (_, _) => update());
    update();
  }

  static List<LensKind> _lenses(ProviderContainer c) => lensesFor(
    c.read(activeSpecProvider),
    c.read(ultraWideProvider),
    tele: c.read(teleProvider)?.has == true,
  );

  /// What the camera in hand offers, for the overlay.
  @visibleForTesting
  static Map<String, Object?> configOf(ProviderContainer c) {
    final spec = c.read(activeSpecProvider);
    final zoom = c.read(zoomProvider);
    final ev = spec.exposure;
    final lenses = _lenses(c);
    final lens = c.read(filmLensProvider);
    return {
      if (zoom.canZoom) 'zoom': {'min': zoom.min, 'max': zoom.max, 'value': zoom.level},
      if (ev != null)
        'exposure': {'min': ev.min, 'max': ev.max, 'step': ev.step, 'value': c.read(exposureCompProvider)},
      if (lenses.length > 1)
        'lens': {
          'names': [for (final l in lenses) l.label],
          'index': lenses.indexOf(lens),
        },
    };
  }

  static void _send(ProviderContainer c) {
    final cfg = configOf(c);
    // The overlay is rebuilt only when what it offers changes (another
    // camera, another range); a value alone just moves its slider.
    final shape = [
      for (final MapEntry(:key, :value) in cfg.entries)
        '$key:${(value as Map).entries.where((e) => e.key != 'value' && e.key != 'index').map((e) => '${e.value}').join(',')}',
    ].join(';');
    if (shape != _shape) {
      _shape = shape;
      unawaited(_invoke('configure', cfg));
      return;
    }
    for (final MapEntry(:key, :value) in cfg.entries) {
      final v = (value as Map)['value'] ?? value['index'];
      unawaited(_invoke('value', {'control': key, 'value': v}));
    }
  }

  static void _changed(ProviderContainer c, String? control, double? value) {
    if (value == null) return;
    switch (control) {
      case 'zoom':
        final z = c.read(zoomProvider.notifier)..setLevel(value);
        // (the camera lands exactly where the slider stops)
        _settle?.cancel();
        _settle = Timer(const Duration(milliseconds: 150), z.settle);
      case 'exposure':
        c.read(exposureCompProvider.notifier).set(value);
      case 'lens':
        final lenses = _lenses(c);
        final i = value.round();
        if (i >= 0 && i < lenses.length) c.read(filmLensProvider.notifier).set(lenses[i]);
    }
  }

  static Future<void> _invoke(String method, Object? args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (_) {
      // (Android, or the plugin without the patch)
    }
  }
}

/// The iPhone viewfinder frames' real shape, as our copy of the camera
/// plugin sees them arrive (DarkroomControls.swift). The capture orientation
/// is locked to portrait, so they should be portrait; one iPhone delivered
/// them landscape (a sideways, squashed viewfinder), and the viewfinder then
/// turns them upright itself (viewport.dart). Null until the first frame.
abstract final class CameraFrames {
  static final portrait = ValueNotifier<bool?>(null);
}
