import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show RootIsolateToken;

import 'capture_decode.dart';
import 'fe2/fe2_photo.dart';
import 'film/film_lut.dart';
import 'film/film_profile.dart';
import 'film/grain_field.dart';
import 'photo_pipeline.dart';
import 'video_plan.dart';

// Isolate entry points.
//
// These MUST stay top-level functions whose only captured variables are their
// parameters. Dart sends a closure to the new isolate together with its whole
// *context* — every variable captured by any closure in the enclosing scope.
// Calling `Isolate.run(() => PhotoPipeline.run(job))` from inside an instance
// method that also has a closure capturing `this` drags the processor, its
// repositories and (through Riverpod) the entire app state into the message,
// which fails with "Illegal argument in isolate message" (dart:ui objects are
// not sendable). That was the cause of shots being marked ruined.

/// Renders one still in a fresh isolate.
Future<PhotoResult> renderPhotoInIsolate(PhotoJob job, {DecodeAsk? decode}) => Isolate.run(() async {
  await CaptureDecode.warm(job, decode);
  return PhotoPipeline.run(job);
}, debugName: 'photo-${job.id}');

/// The darkroom's picture of a shot still developing.
Future<void> previewInIsolate(PhotoJob job, {DecodeAsk? decode}) => Isolate.run(() async {
  await CaptureDecode.warm(job, decode, preview: true);
  PhotoPipeline.preview(job);
}, debugName: 'preview-${job.id}');

/// Film Engine 2's front at capture, with the darkroom's picture (false:
/// not a Film Engine 2 shot).
Future<bool> fe2AheadInIsolate(PhotoJob job, String packJson, {DecodeAsk? decode}) => Isolate.run(() async {
  await Fe2Photo.warm(job, packJson, decode);
  return Fe2Ahead.prepare(job, packJson);
}, debugName: 'fe2-ahead-${job.id}');

/// Debug: each way of decoding a capture, timed and compared.
Future<String> decodeTestInIsolate(RootIsolateToken? token) =>
    Isolate.run(() => CaptureDecode.selfTest(token), debugName: 'decode-test');

/// Plans one video (crop, filtergraph, OSD frames) in a fresh isolate.
Future<VideoPlan> planVideoInIsolate(VideoJob job, int probeWidth, int probeHeight) => Isolate.run(
  () => VideoPlanner.prepare(job, probeWidth: probeWidth, probeHeight: probeHeight),
  debugName: 'video-plan-${job.id}',
);

/// RGBA strip of a stock's 3D LUT for the live shader.
Future<Uint8List> filmLutPixelsInIsolate(String stockId) =>
    Isolate.run(() => FilmLut.build(FilmProfile.forStock(stockId)!).toRgbaStrip(), debugName: 'lut-$stockId');

/// RGBA8 grain tile for the live shader.
Future<Uint8List> grainPixelsInIsolate() =>
    Isolate.run(() => GrainField.generate().toRgba8(), debugName: 'grain');

/// Film Engine 2, before the GPU (null: the camera has no stock for it).
Future<Fe2Prepared?> fe2FrontInIsolate(PhotoJob job, String packJson, {DecodeAsk? decode}) =>
    Isolate.run(() async {
      await Fe2Photo.warm(job, packJson, decode);
      return Fe2Photo.front(job, packJson);
    }, debugName: 'fe2-front-${job.id}');

/// Film Engine 2, after the GPU ([gpu] its RGBA picture, or null).
Future<PhotoResult> fe2BackInIsolate(
  PhotoJob job,
  Fe2Prepared p,
  String packJson,
  Uint8List? gpu,
  String note, {
  int bands = 1,
  bool plain = false,
}) => Isolate.run(
  () => Fe2Photo.back(job, p, packJson, gpu, note, bands: bands, plain: plain),
  debugName: 'fe2-back-${job.id}',
);

/// Film Engine 2 all on the CPU (the background worker).
Future<PhotoResult> fe2RunInIsolate(PhotoJob job, String packJson) =>
    Isolate.run(() => Fe2Photo.run(job, packJson), debugName: 'fe2-${job.id}');
