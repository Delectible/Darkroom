# Darkroom's copy of camera_avfoundation

A copy of [camera_avfoundation](https://pub.dev/packages/camera_avfoundation)
0.11.1 (BSD, see LICENSE): `lib`, `darwin` (its tests and example left out),
used through `dependency_overrides` in the root `pubspec.yaml`. Its dev
dependencies are dropped from its pubspec.

## The change: the iPhone's Camera Control (iPhone 16 and later, iOS 18+)

- `DarkroomControls.swift` (new): channel `darkroom/camera_control`. The app
  (`lib/core/device/camera_control.dart`, `CameraControlBridge`) sends
  `configure` with the camera in hand's zoom range, exposure range and
  lenses; they become the button's light-press overlay on the plugin's video
  session (`AVCaptureSlider` Zoom and Exposure, `AVCaptureIndexPicker` Lens),
  with a controls delegate. Turning one sends `changed {control, value}`
  back; the app applies it through its own controllers. `value` moves a
  slider when the app changed it itself. Overlay events are sent as `event`
  for Debug > Camera Log.
- `CameraPlugin.swift` (`register`) and `DefaultCamera.swift` (`start`),
  marked `DARKROOM PATCH`: register the channel; attach the controls each
  time the session starts running.

Also (2.6.5): `whiteBalance` on the same channel returns the running
camera's white balance gains as a colour temperature and tint
(`temperatureAndTintValues(for:)`), the light for Film Engine 2
(`lib/core/device/white_balance.dart`).

The shutter press itself is AppDelegate's `AVCaptureEventInteraction`
(`captureButtons`), not this plugin; it logs every button event to the same
channel.

## Updating / undoing

- Undo: delete the `camera_avfoundation` override in the root `pubspec.yaml`
  and this folder (the overlay goes; the press and volume buttons stay).
- New version: copy `lib`, `darwin`, `LICENSE`, `pubspec.yaml` here, drop the
  dev dependencies, re-add `DarkroomControls.swift` and the two
  `DARKROOM PATCH` lines (`test/camera_control_patch_test.dart` checks).

Also (2.5.3): `stop()` (and so `close()`) first calls `DarkroomControls.shared.detach(session)` (waits for a rebuild under way, then lets go), and `rebuild()` only touches a running session. A second, short-lived session (the welcome tour's permission check) crashed the app when it closed mid-rebuild.

The crash it fixes (TestFlight report, 2.4.17): `-[AVCaptureSession stopRunning]` threw on the capture queue because the controls' `rebuild()` had the session between `beginConfiguration` and `commitConfiguration` on its own queue.
Also (2.5.3): `show()` sets a slider's value on the main queue (its action queue): AVCaptureSlider.setValue asserts it, and setting it on the controls' queue crashed (TestFlight, 2.4.17).
Also (2.5.4): `attach()` runs before `startRunning` (synchronously on the controls' queue), as Apple's AVCam sample sets the controls delegate and controls before the session starts: attached after, the light press showed no overlay.
Also (2.6.14): in `DefaultCamera.swift`, a take stopped before any frame was written fails with `emptyRecording` (the writer reported an empty file as completed), and one started while the sound's session isn't running starts it again, or records without sound (`recordingWithoutSound`): no frame at all was written before.
