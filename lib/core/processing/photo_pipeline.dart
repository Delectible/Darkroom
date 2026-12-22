import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../features/cameras/domain/camera_catalog.dart';
import '../../features/cameras/domain/camera_spec.dart';
import '../utils/pixel_font.dart';
import 'capture_decoded.dart';
import 'crop_math.dart';
import 'film/film_profile.dart';
import 'film/film_process.dart';
import 'film/film_renderer.dart';
import 'filter_glass.dart';
import 'lens_renderer.dart';
import 'multi_exposure.dart';
import 'specials.dart';
import 'look_renderer.dart';
import 'look_spec.dart';
import 'taken_date.dart';

enum FlashSetting { auto, on, off }

/// Everything needed to turn one raw capture into a finished file.
///
/// Plain data + JSON so it can (a) cross an isolate boundary and (b) be
/// persisted next to the queue row, letting a cold start or the WorkManager
/// worker finish a job that was interrupted by the app being killed.
class PhotoJob {
  const PhotoJob({
    required this.id,
    required this.cameraId,
    required this.rawPath,
    required this.outputPath,
    required this.thumbPath,
    required this.aspect,
    required this.previewAspect,
    required this.flash,
    required this.timestamp,
    required this.capturedAtMs,
    this.rotationTurns = 0,
    this.originalCopyPath,
    this.grain = GrainStrength.normal,
    this.exposureComp = 0,
    this.lens = LensKind.standard,
    this.leak = false,
    this.colorFx = ColorFx.none,
    this.firstPath,
    this.firstLens = LensKind.standard,
    this.glass,
    this.fe2 = false,
    this.light,
  });

  /// Developed by Film Engine 2 (Debug switch for now; Fe2Engine), with the
  /// The light the phone measured (Fe2Light.measured: kelvin and tint), if
  /// it said (or a named light, Fe2Pack.lights, from before 2.6.8).
  final bool fe2;
  final String? light;

  /// A multiple exposure's first exposure (a capture in the cache), added
  /// onto this one before the film; taken through [firstLens].
  final String? firstPath;
  final LensKind firstLens;

  /// The quick, small picture of a queued shot (lens and both exposures
  /// in, no film yet) that the darkroom shows while it develops.
  static String previewPathOf(String rawPath) => '$rawPath.preview.jpg';

  /// The lens on the camera: drawn in before the film's look.
  final LensKind lens;

  /// A light leak across the frame (the single-use's special), before the film.
  final bool leak;

  /// The digital cameras' colour mode, after their look.
  final ColorFx colorFx;

  /// The Colour filter lens's glass (only with that lens): in front of the
  /// film, like the lens (FilterGlass.apply).
  final FilterGlass? glass;

  /// Exposure compensation at the shutter (stops): the phone exposed the
  /// shot this much brighter, so the scene was this much darker than the
  /// capture's own exposure says.
  final double exposureComp;

  final String id;
  final String cameraId;
  final String rawPath;
  final String outputPath;
  final String thumbPath;
  final AspectRatioOption aspect;

  /// Preview stream long/short ratio at capture time (CameraValue.aspectRatio).
  final double previewAspect;
  final FlashSetting flash;
  final bool timestamp;
  final int capturedAtMs;

  /// Clockwise quarter turns to apply to a portrait capture so that a photo
  /// taken with the phone held sideways comes out landscape. Capture
  /// orientation is locked to portrait (it keeps the preview stable in our
  /// portrait-only UI); this re-applies the physical orientation.
  final int rotationTurns;

  /// Where to write an un-graded (but cropped) copy, if the user enabled
  /// "Save original unfiltered copy".
  final String? originalCopyPath;

  /// Film stocks: grain strength chosen in settings.
  final GrainStrength grain;

  int get seed => id.hashCode & 0x7fffffff;

  Map<String, Object?> toJson() => {
    'id': id,
    'cameraId': cameraId,
    'rawPath': rawPath,
    'outputPath': outputPath,
    'thumbPath': thumbPath,
    'aspect': aspect.name,
    'previewAspect': previewAspect,
    'flash': flash.name,
    'timestamp': timestamp,
    'capturedAtMs': capturedAtMs,
    'rotationTurns': rotationTurns,
    'originalCopyPath': originalCopyPath,
    'grain': grain.name,
    'exposureComp': exposureComp,
    'lens': lens.name,
    'leak': leak,
    'colorFx': colorFx.name,
    'firstPath': firstPath,
    'firstLens': firstLens.name,
    'glass': glass?.name,
    'fe2': fe2,
    'light': light,
  };

  factory PhotoJob.fromJson(Map<String, Object?> j) => PhotoJob(
    id: j['id']! as String,
    cameraId: j['cameraId']! as String,
    rawPath: j['rawPath']! as String,
    outputPath: j['outputPath']! as String,
    thumbPath: j['thumbPath']! as String,
    aspect: AspectRatioOption.fromName(j['aspect'] as String?, AspectRatioOption.r4x3),
    previewAspect: (j['previewAspect']! as num).toDouble(),
    flash: FlashSetting.values.byName(j['flash']! as String),
    timestamp: j['timestamp']! as bool,
    capturedAtMs: j['capturedAtMs']! as int,
    rotationTurns: j['rotationTurns'] as int? ?? 0,
    originalCopyPath: j['originalCopyPath'] as String?,
    grain: GrainStrength.fromName(j['grain'] as String?),
    exposureComp: (j['exposureComp'] as num?)?.toDouble() ?? 0,
    lens: LensKind.values.asNameMap()[j['lens']] ?? LensKind.standard,
    leak: j['leak'] as bool? ?? false,
    colorFx: ColorFx.values.asNameMap()[j['colorFx']] ?? ColorFx.none,
    firstPath: j['firstPath'] as String?,
    firstLens: LensKind.values.asNameMap()[j['firstLens']] ?? LensKind.standard,
    glass: FilterGlass.values.asNameMap()[j['glass']],
    fe2: j['fe2'] as bool? ?? false,
    light: j['light'] as String?,
  );
}

class PhotoResult {
  const PhotoResult({
    required this.width,
    required this.height,
    required this.bytes,
    required this.flashFired,
    this.originalCopyPath,
    this.engine,
  });

  final int width;
  final int height;
  final int bytes;
  final bool flashFired;
  final String? originalCopyPath;

  /// Film Engine 2: which way it went (GPU, CPU and why, or the old engine
  /// and why), for Debug > Film Engine 2.
  final String? engine;

  PhotoResult withEngine(String engine) => PhotoResult(
    width: width,
    height: height,
    bytes: bytes,
    flashFired: flashFired,
    originalCopyPath: originalCopyPath,
    engine: engine,
  );
}

/// A shot ready for the film: loaded, cropped, upright, the lens and any
/// leak drawn in, the flash decided (PhotoPipeline.front).
class PhotoStage {
  PhotoStage(this.data, this.width, this.height, this.sceneEv, this.flashFired, this.originalPath);

  /// How the capture was decoded, when not by Dart (CaptureDecode's note).
  String? decode;

  /// RGB bytes.
  Uint8List data;
  final int width, height;
  final double? sceneEv;
  final bool flashFired;
  final String? originalPath;
}

/// Full-resolution still renderer. Must be called off the UI isolate
/// (use `renderPhotoInIsolate(job)` from isolate_jobs.dart).
///
/// Memory strategy for 12MP+ captures:
///  * decode once, then *crop before anything else* so the working image is
///    only the exported area;
///  * downscale to the camera's output cap before grading;
///  * bake EXIF rotation on the already-small image (bakeOrientation on the
///    full frame would allocate a second full-size copy);
///  * grade in place on the RGB byte buffer (see LookRenderer).
/// Peak usage is ~2x the decoded frame for a moment (decode + crop), then
/// drops to the output size.
class PhotoPipeline {
  const PhotoPipeline._();

  static PhotoResult run(PhotoJob job) {
    final spec = CameraCatalog.byId(job.cameraId);
    final st = front(job);
    final film = spec.film;
    if (film != null) {
      oldFilm(job, st);
    } else {
      final look = spec.look!;
      final data = st.data, w = st.width, h = st.height;
      final flash = st.flashFired ? 1.0 : 0.0;
      final renderer = LookRenderer(look, seed: job.seed);
      switch (look.kind) {
        case ShaderKind.ccd:
          renderer.sharpen(data, w, h, radius: math.max(1, (w / LookSpec.referenceWidth).round()));
          renderer.grade(data, w, h, flash: flash);
        case ShaderKind.vhs:
          renderer.vhsSignal(data, w, h);
          renderer.grade(data, w, h, flash: flash);
        case ShaderKind.jpegPixel:
          // Negative sharpen = the soft plastic lens.
          renderer.sharpen(data, w, h);
          renderer.grade(data, w, h, flash: flash);
        case ShaderKind.film:
          renderer.grade(data, w, h, flash: flash);
      }
    }
    return back(job, st);
  }

  /// Load, crop, the lens and leak, the flash: everything before the film.
  /// [short] caps the short side (Film Engine 2's scan size); [glass] false
  /// leaves the Colour filter glass out (Film Engine 2 puts it in itself).
  static PhotoStage front(PhotoJob job, {int? short, bool glass = true}) {
    final spec = CameraCatalog.byId(job.cameraId);
    final profile = spec.output;

    final (image, sceneEv) = _load(
      job,
      job.rawPath,
      profile.lowResLongEdge ?? profile.maxLongEdge,
      short: short,
    );

    String? originalPath;
    if (job.originalCopyPath != null) {
      _writeAtomic(job.originalCopyPath!, img.encodeJpg(image, quality: 92));
      originalPath = job.originalCopyPath;
    }

    final w = image.width, h = image.height;
    final data = image.toUint8List();
    // the lens first: it's in front of the film (and a first exposure
    // through its own lens, added on)
    _exposures(job, data, w, h, glass: glass);
    // light getting in at the back, onto the film
    if (job.leak) Specials.lightLeak(data, w, h, seed: job.seed);
    final flashFired = switch (job.flash) {
      FlashSetting.on => true,
      FlashSetting.off => false,
      // Auto: a dark-looking frame, or (film) a scene too dim for the
      // stock, whatever the phone made of it.
      FlashSetting.auto =>
        LookRenderer.meanLuma(data, w, h) < 0.22 ||
            (spec.film != null && sceneEv != null && spec.film!.process.underFor(sceneEv) >= 1),
    };
    final decode = CapturePre.lastNote;
    CapturePre.lastNote = null;
    return PhotoStage(data, w, h, sceneEv, flashFired, originalPath)..decode = decode;
  }

  static const previewLong = 900;

  /// The part of a capture ([width] x [height] as stored) the job keeps
  /// (in stored pixels), and the size it is shrunk to (stored way round).
  static (({int x, int y, int width, int height}), int, int) frame(
    PhotoJob job,
    int width,
    int height,
    int orientation,
    int targetLong,
    int? short,
  ) {
    final swap = orientation >= 5 && orientation <= 8;
    final crop = CropMath.stillCrop(
      width: swap ? height : width,
      height: swap ? width : height,
      previewAspect: job.previewAspect,
      ratio: job.aspect,
    );
    final rawCrop = CropMath.toRawSpace(
      oriented: crop,
      rawWidth: width,
      rawHeight: height,
      exifOrientation: orientation,
    );
    // Target size: low-res pipelines render small then upscale at the end.
    var long = targetLong;
    if (short != null) {
      final s = math.min(rawCrop.width, rawCrop.height), l = math.max(rawCrop.width, rawCrop.height);
      long = math.min(long, (short * l / s).round());
    }
    final (tw, th) = CropMath.fitLongEdge(rawCrop.width, rawCrop.height, long);
    return ((x: rawCrop.x, y: rawCrop.y, width: rawCrop.width, height: rawCrop.height), tw, th);
  }

  /// The film stock by today's engine (FilmRenderer), the Colour filter
  /// glass first if [glass] (it's in front of the film).
  static void oldFilm(PhotoJob job, PhotoStage st, {bool glass = false}) {
    final data = st.data, w = st.width, h = st.height;
    if (glass) job.glass?.apply(data, w, h);
    FilmRenderer(
      CameraCatalog.byId(job.cameraId).film!,
      seed: job.seed,
      rollSeed: Development.rollSeedFor(job.cameraId, job.capturedAtMs),
      grain: job.grain,
      sceneEv: st.sceneEv,
      throttle: 0.25,
    ).render(data, w, h, flash: st.flashFired ? 1.0 : 0.0);
  }

  /// After the film: the fish-eye's rim, colour mode, date, the low-res
  /// cameras' JPEG, tags, then the file and its thumbnail.
  static PhotoResult back(PhotoJob job, PhotoStage st) {
    final spec = CameraCatalog.byId(job.cameraId);
    final profile = spec.output;
    final w = st.width, h = st.height;
    // (an image over its own buffer: the steps below draw into data and
    // encode image)
    var image = img.Image(width: w, height: h);
    var data = image.toUint8List()..setAll(0, st.data);

    // (the fish-eye's black stays unexposed: no grain on it)
    _finish(job, data, w, h);
    Specials.colorFx(data, job.colorFx);

    if (job.timestamp && spec.timestampStyle != TimestampStyle.none) {
      _drawTimestamp(data, w, h, spec.timestampStyle, DateTime.fromMillisecondsSinceEpoch(job.capturedAtMs));
    }

    // Real JPEG at a terrible quality => genuine 8x8 block artefacts.
    if (profile.lowResJpegQuality != null) {
      final lowJpeg = img.encodeJpg(
        image,
        quality: profile.lowResJpegQuality!,
        chroma: img.JpegChroma.yuv420,
      );
      image = _ensureRgb8(img.decodeJpg(lowJpeg)!);
      data = image.toUint8List();
    }

    if (profile.upscale > 1) {
      image = img.copyResize(
        image,
        width: image.width * profile.upscale,
        height: image.height * profile.upscale,
        interpolation: img.Interpolation.nearest,
      );
    }

    // Camera tags, like a real body writes them (the Win98 viewer reads the
    // model back for its status bar).
    image.exif = img.ExifData();
    image.exif.imageIfd
      ..make = 'Darkroom'
      ..model = spec.name
      ..software = 'Darkroom';
    TakenDate.stamp(image.exif, DateTime.fromMillisecondsSinceEpoch(job.capturedAtMs));
    if (spec.supportsTimestamp) TakenDate.markStamped(image.exif, job.timestamp);
    final out = img.encodeJpg(image, quality: profile.jpegQuality);
    _writeAtomic(job.outputPath, out);

    final (thw, thh) = CropMath.fitLongEdge(image.width, image.height, 480);
    final thumb = img.copyResize(
      image,
      width: thw,
      height: thh,
      interpolation: profile.upscale > 1 ? img.Interpolation.nearest : img.Interpolation.average,
    );
    _writeAtomic(job.thumbPath, img.encodeJpg(thumb, quality: 80));

    return PhotoResult(
      width: image.width,
      height: image.height,
      bytes: out.length,
      flashFired: st.flashFired,
      originalCopyPath: st.originalPath,
    );
  }

  /// Decodes the capture at [path], crops it to the job's frame, shrinks it
  /// to [targetLong] and turns it upright: the RGB picture to develop, and
  /// the scene's brightness from its EXIF.
  static (img.Image, double?) _load(PhotoJob job, String path, int targetLong, {int? short}) {
    img.Image? decoded;
    final img.ExifData exif;
    // the capture's own size (decoded ahead, the picture may be a half or
    // less of it)
    final int fullW, fullH;
    var orientation = 1;
    final pre = CapturePre.take(path);
    if (pre != null) {
      exif = pre.exif;
      orientation = exif.imageIfd.orientation ?? 1;
      fullW = pre.fullWidth;
      fullH = pre.fullHeight;
      decoded = img.Image.fromBytes(
        width: pre.width,
        height: pre.height,
        bytes: pre.rgba.buffer,
        bytesOffset: pre.rgba.offsetInBytes,
        numChannels: 4,
      );
      CapturePre.lastNote = pre.note;
    } else {
      final raw = File(path).readAsBytesSync();
      decoded = img.decodeJpg(raw) ?? img.decodeImage(raw);
      if (decoded == null) {
        throw const FormatException('Capture could not be decoded');
      }
      exif = decoded.exif;
      orientation = exif.imageIfd.orientation ?? 1;
      fullW = decoded.width;
      fullH = decoded.height;
    }
    // the size to shrink to: from the capture's own size
    final (fullCrop, tw, th) = frame(job, fullW, fullH, orientation, targetLong, short);
    if (pre != null) {
      // decoded ahead for a smaller size than this one needs: Dart's, whole
      final k = fullW / decoded.width;
      if (fullCrop.width / k < tw - 1 || fullCrop.height / k < th - 1) {
        CapturePre.lastNote = '${pre.note}, too small here: Dart';
        return _load(job, path, targetLong, short: short);
      }
    }
    // (the scene's own brightness: the phone's exposure, less the
    // compensation it was told to add)
    final sceneEv = switch (sceneEvOf(exif)) {
      final ev? => ev + job.exposureComp,
      null => null,
    };
    final swap = orientation >= 5 && orientation <= 8;
    final ow = swap ? decoded.height : decoded.width;
    final oh = swap ? decoded.width : decoded.height;

    // (the same part of the picture, whatever fraction of it was decoded)
    final kx = fullW / decoded.width, ky = fullH / decoded.height;
    final cx = (fullCrop.x / kx).round().clamp(0, decoded.width - 1);
    final cy = (fullCrop.y / ky).round().clamp(0, decoded.height - 1);
    final rawCrop = (
      x: cx,
      y: cy,
      width: (fullCrop.width / kx).round().clamp(1, decoded.width - cx),
      height: (fullCrop.height / ky).round().clamp(1, decoded.height - cy),
    );
    var image = img.copyCrop(
      decoded,
      x: rawCrop.x,
      y: rawCrop.y,
      width: rawCrop.width,
      height: rawCrop.height,
    );
    decoded = null; // let the full frame be collected before we allocate more

    if (tw != image.width || th != image.height) {
      image = img.copyResize(image, width: tw, height: th, interpolation: img.Interpolation.average);
    }
    image = _bakeOrientation(image, orientation);
    // Only re-orient if the platform honoured the portrait lock (a landscape
    // buffer means it already applied the device orientation itself).
    if (job.rotationTurns % 4 != 0 && oh > ow) {
      image = img.copyRotate(image, angle: (job.rotationTurns % 4) * 90);
    }
    image = _ensureRgb8(image);
    image.exif = img.ExifData();

    return (image, sceneEv);
  }

  /// The lens, and a multiple exposure's first frame through its own lens
  /// added on: what reaches the film.
  static void _exposures(PhotoJob job, Uint8List data, int w, int h, {bool glass = true}) {
    LensRenderer(job.lens).render(data, w, h);
    if (glass) job.glass?.apply(data, w, h);
    final fp = job.firstPath;
    if (fp == null || !File(fp).existsSync()) return;
    var (first, _) = _load(job, fp, math.max(w, h));
    if (first.width != w || first.height != h) {
      first = _ensureRgb8(
        img.copyResize(first, width: w, height: h, interpolation: img.Interpolation.average),
      );
    }
    final fd = first.toUint8List();
    LensRenderer(job.firstLens).render(fd, w, h);
    MultiExposure.blendBytes(data, fd);
  }

  /// The fish-eye's unexposed black and rim: only where no exposure lit it
  /// (a second frame through another lens covers it).
  static void _finish(PhotoJob job, Uint8List data, int w, int h) {
    if (job.firstPath == null || job.firstLens == job.lens) LensRenderer(job.lens).finish(data, w, h);
  }

  /// The darkroom's picture of a shot still developing: small, the lens
  /// (and its colour filter) and both exposures in, no film. Written to [PhotoJob.previewPathOf].
  /// [preview] from Film Engine 2's prepared picture (the same decode):
  /// shrunk, its glass, the lens's rim.
  static void previewFrom(PhotoJob job, PhotoStage st) {
    var image = img.Image.fromBytes(
      width: st.width,
      height: st.height,
      bytes: st.data.buffer,
      numChannels: 3,
    );
    final k = 900 / math.max(st.width, st.height);
    if (k < 1) {
      image = _ensureRgb8(
        img.copyResize(
          image,
          width: (st.width * k).round(),
          height: (st.height * k).round(),
          interpolation: img.Interpolation.average,
        ),
      );
    } else {
      image = image.clone();
    }
    final w = image.width, h = image.height;
    final data = image.toUint8List();
    job.glass?.apply(data, w, h);
    _finish(job, data, w, h);
    final out = img.Image.fromBytes(width: w, height: h, bytes: data.buffer, numChannels: 3);
    _writeAtomic(PhotoJob.previewPathOf(job.rawPath), img.encodeJpg(out, quality: 85));
  }

  static void preview(PhotoJob job) {
    final (image, _) = _load(job, job.rawPath, previewLong);
    final w = image.width, h = image.height;
    final data = image.toUint8List();
    _exposures(job, data, w, h);
    _finish(job, data, w, h);
    final out = img.Image.fromBytes(width: w, height: h, bytes: data.buffer, numChannels: 3);
    _writeAtomic(PhotoJob.previewPathOf(job.rawPath), img.encodeJpg(out, quality: 85));
  }

  static img.Image _ensureRgb8(img.Image i) {
    if (i.numChannels == 3 && i.format == img.Format.uint8 && !i.hasPalette) return i;
    return i.convert(format: img.Format.uint8, numChannels: 3);
  }

  /// Same transforms as image's bakeOrientation, without the defensive
  /// full-size copy (we already own [i]).
  static img.Image _bakeOrientation(img.Image i, int orientation) {
    switch (orientation) {
      case 2:
        return img.flipHorizontal(i);
      case 3:
        return img.flip(i, direction: img.FlipDirection.both);
      case 4:
        return img.flipHorizontal(img.copyRotate(i, angle: 180));
      case 5:
        return img.flipHorizontal(img.copyRotate(i, angle: 90));
      case 6:
        return img.copyRotate(i, angle: 90);
      case 7:
        return img.flipHorizontal(img.copyRotate(i, angle: -90));
      case 8:
        return img.copyRotate(i, angle: -90);
      default:
        return i;
    }
  }

  static void _drawTimestamp(Uint8List data, int w, int h, TimestampStyle style, DateTime t) {
    final short = math.min(w, h);
    switch (style) {
      case TimestampStyle.ledDate:
        final text = TimestampFormat.ledDate(t);
        final dot = math.max(1, (short / 170).round());
        final tw = PixelFont.measureDots(text) * dot;
        PixelFont.drawToBuffer(
          data,
          width: w,
          height: h,
          channels: 3,
          text: text,
          left: w - tw - (w * 0.05).round(),
          top: h - PixelFont.glyphHeight * dot - (h * 0.05).round(),
          dot: dot,
          rgb: const [255, 156, 48],
          glow: const [255, 80, 0],
        );
      case TimestampStyle.phone:
        final text = TimestampFormat.phone(t);
        final dot = math.max(1, (short / 220).round());
        final tw = PixelFont.measureDots(text) * dot;
        PixelFont.drawToBuffer(
          data,
          width: w,
          height: h,
          channels: 3,
          text: text,
          left: w - tw - 3 * dot,
          top: h - PixelFont.glyphHeight * dot - 3 * dot,
          dot: dot,
          rgb: const [255, 255, 255],
          shadow: const [20, 20, 20],
        );
      case TimestampStyle.camcorderOsd:
        final lines = TimestampFormat.camcorder(t);
        final dot = math.max(1, (short / 150).round());
        final lineH = (PixelFont.glyphHeight + 3) * dot;
        for (var k = 0; k < lines.length; k++) {
          final tw = PixelFont.measureDots(lines[k]) * dot;
          PixelFont.drawToBuffer(
            data,
            width: w,
            height: h,
            channels: 3,
            text: lines[k],
            left: w - tw - (w * 0.06).round(),
            top: h - (lines.length - k) * lineH - (h * 0.06).round(),
            dot: dot,
            rgb: const [240, 240, 240],
            shadow: const [10, 10, 10],
          );
        }
      case TimestampStyle.none:
        break;
    }
  }

  static void _writeAtomic(String path, List<int> bytes) {
    final tmp = File('$path.part');
    tmp.parent.createSync(recursive: true);
    tmp.writeAsBytesSync(bytes, flush: true);
    tmp.renameSync(path);
  }
}

/// The scene's brightness (EV at ISO 100) from the phone's own exposure:
/// shutter time, aperture and ISO in the capture's EXIF. Null if missing.
double? sceneEvOf(img.ExifData exif) {
  final ifd = exif.exifIfd;
  final t = ifd[0x829A]?.toDouble(); // ExposureTime (s)
  final n = ifd[0x829D]?.toDouble() ?? 1.8; // FNumber (phones: ~f/1.8)
  final iso = ifd[0x8827]?.toInt().toDouble(); // ISOSpeedRatings (a short)
  if (t == null || iso == null || t <= 0 || iso <= 0 || n <= 0) return null;
  return math.log(n * n / t) / math.ln2 - math.log(iso / 100) / math.ln2;
}
