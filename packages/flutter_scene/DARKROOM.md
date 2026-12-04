# Darkroom's copy of flutter_scene 0.24.3

A copy of [flutter_scene](https://pub.dev/packages/flutter_scene) 0.24.3
(MIT, see LICENSE), used by the app through a path dependency in the root
`pubspec.yaml`. Its tests, build cache, screenshots, skills and example are
left out; `resolution: workspace` and `screenshots:` are removed from its
pubspec. The root `analysis_options.yaml` excludes `packages/**`.

## The changes

`lib/src/texture/compressed_texture.dart`, `_prepare`: on the uncompressed
(rgba8) fallback, a texture 1024 px or wider loads from its half-size mip
(a quarter of the memory). Marked `DARKROOM PATCH`. Only phones whose GPU
driver reports no compressed formats take that path (a Pixel 9 Pro: 192 MB
a 3D camera, ~48 after); iPhones and the tablet use ASTC and are untouched.

`lib/src/fscene/realize/resource_realizer.dart`, `preload`: builds the
document's geometry up front in ~6 ms slices, yielding to the event loop in
between (marked `DARKROOM PATCH`). Upstream realizes every mesh at once,
synchronously, after preload: loading the second 3D camera after launch
froze the app ~450 ms (2.3.19 Performance Report). Same result, spread out.

`lib/src/texture/compressed_texture.dart`, `gpuTextureFromKtx2Async`: the
texture's bytes go to the worker as a `TransferableTypedData` (marked
`DARKROOM PATCH`). They were a view into the whole scene file, which Dart
copies whole into each worker: nine copies of ~50 MB on the UI thread, a
~500 ms freeze loading a 3D camera (found with the trace below, 2.3.21).
The workers also run at most three at a time (`_workers`): they share the app's
heap, and nine at once made garbage collections that held the UI thread
~280 ms (2.3.23 report); one at a time added 1.4 s to launch (2.3.24).

`lib/src/surface.dart`: `Surface.swapchainDepth`, how many output
textures each view rotates through (upstream: always 2; marked
`DARKROOM PATCH`). The app sets 4 so it can draw each render's texture
straight into its frame with Flutter's raster thread a few frames behind,
instead of copying every render into textures of its own (2.5.19: the copy
cost 0.3-1 ms of the UI thread a frame in a camera swipe).

`lib/src/darkroom_trace.dart` (exported): `darkroomTrace`, called by the
loader at its steps (document read, textures in, each texture upload of 5 ms+,
materials in, meshes built, realized). Diagnostics only; the app sends them to
its Performance Report. Calls marked `darkroomTrace?.call`.

## Updating / undoing

- Undo: in the root `pubspec.yaml` set `flutter_scene: ^0.24.3` (or newer)
  instead of the path, and delete `packages/flutter_scene`.
- New version: check https://pub.dev/packages/flutter_scene/changelog. If
  it sizes uncompressed textures itself (or exposes a setting), drop the copy.
  Otherwise copy the new version here the same way and reapply the patch.

## Texture cache

`gpuTextureFromKtx2Async` names each texture by a hash of its bytes plus the
target format, and asks `darkroomCacheRead` (exported from
`darkroom_trace.dart`) for that texture as it was transcoded before. Found:
uploaded straight away, no worker. Not found: transcoded as usual, then
handed to `darkroomCacheWrite`. The app keeps them in files
(`lib/features/camera/presentation/texture_cache.dart`). Only the first
launch after install, or after a model or skin changes, transcodes; every
launch after that has no workers, so no 1.5 s of transcoding and no
garbage-collection pauses from them.
