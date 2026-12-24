import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Our copy of the iPhone camera plugin carries the Camera Control patch
/// (packages/camera_avfoundation/DARKROOM.md): a plugin update that loses it
/// would quietly take the button's sliders away.
void main() {
  const src = 'packages/camera_avfoundation/darwin/camera_avfoundation/Sources/camera_avfoundation';

  test('the Camera Control patch is in our plugin copy, and used', () {
    expect(File('$src/DarkroomControls.swift').existsSync(), isTrue);
    expect(File('$src/CameraPlugin.swift').readAsStringSync(), contains('DarkroomControls.register('));
    expect(File('$src/DefaultCamera.swift').readAsStringSync(), contains('DarkroomControls.shared.attach('));
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('path: packages/camera_avfoundation'));
    // a take with no frame fails, and a missing microphone doesn't empty one
    final camera = File('$src/DefaultCamera.swift').readAsStringSync();
    expect(camera, contains('let empty = isFirstVideoSample'));
    expect(camera, contains('code: "emptyRecording"'));
    expect(camera, contains('(audioCaptureSession.isRunning || recordingWithoutSound)'));
    expect(
      File('lib/features/camera/application/capture_controller.dart').readAsStringSync(),
      contains("'emptyRecording'"),
    );
    // the channel's two ends agree
    expect(File('$src/DarkroomControls.swift').readAsStringSync(), contains('"darkroom/camera_control"'));
    expect(
      File('lib/core/device/camera_control.dart').readAsStringSync(),
      contains("'darkroom/camera_control'"),
    );
  });
}
