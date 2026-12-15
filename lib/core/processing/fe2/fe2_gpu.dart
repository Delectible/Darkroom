import 'dart:typed_data';
import 'dart:ui' as ui;

import 'fe2_device.dart';
import 'fe2_noise.dart';

class Fe2GpuImage implements Fe2Image {
  Fe2GpuImage(this.image);

  final ui.Image image;

  @override
  int get width => image.width;
  @override
  int get height => image.height;
}

/// Film Engine 2 on the GPU: each pass a fragment shader drawn into a float
/// render target (dart:ui, Impeller). Main isolate only. Images are queued
/// as the passes are recorded; the GPU runs them in order and the only wait
/// is reading the final picture back.
class Fe2GpuDevice implements Fe2Device {
  Fe2GpuDevice._(this._programs, this._tile);

  /// Loads the shaders and uploads the noise tile.
  static Future<Fe2GpuDevice> create() async {
    final programs = <Fe2Kernel, ui.FragmentProgram>{
      for (final k in Fe2Kernel.values) k: await ui.FragmentProgram.fromAsset(k.asset),
    };
    final tile = await uploadFloat(_tileLayout(Fe2Noise.tileData()), Fe2Noise.tile, Fe2Noise.tile * 2);
    return Fe2GpuDevice._(programs, Fe2GpuImage(tile));
  }

  final Map<Fe2Kernel, ui.FragmentProgram> _programs;
  final Fe2GpuImage _tile;
  final _shaders = <ui.FragmentShader>[];
  final _live = <Fe2GpuImage>{};
  int _bytes = 0;

  /// Peak bytes of float images alive at once.
  int peakBytes = 0;

  /// Passes drawn since the last [reset].
  int passes = 0;

  /// The noise tile for the GPU: uploads multiply colour by alpha, so alpha
  /// stays 1 and the fourth normal of each pixel goes in the bottom half.
  static Float32List _tileLayout(Float32List t) {
    const n = Fe2Noise.tile * Fe2Noise.tile;
    final out = Float32List(n * 8);
    for (var i = 0; i < n; i++) {
      out[i * 4] = t[i * 4];
      out[i * 4 + 1] = t[i * 4 + 1];
      out[i * 4 + 2] = t[i * 4 + 2];
      out[i * 4 + 3] = 1;
      out[(n + i) * 4] = t[i * 4 + 3];
      out[(n + i) * 4 + 3] = 1;
    }
    return out;
  }

  /// A float RGBA image from floats (multiplied by alpha on the way in).
  static Future<ui.Image> uploadFloat(Float32List rgba, int width, int height) async {
    final buf = await ui.ImmutableBuffer.fromUint8List(
      rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes),
    );
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgbaFloat32,
    );
    final codec = await desc.instantiateCodec(targetFormat: ui.TargetPixelFormat.rgbaFloat32);
    final frame = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buf.dispose();
    return frame.image;
  }

  /// The 8-bit source picture (RGB bytes).
  Future<Fe2Image> source(Uint8List rgb, int width, int height) async {
    final n = width * height;
    final rgba = Uint8List(n * 4);
    for (var i = 0; i < n; i++) {
      rgba[i * 4] = rgb[i * 3];
      rgba[i * 4 + 1] = rgb[i * 3 + 1];
      rgba[i * 4 + 2] = rgb[i * 3 + 2];
      rgba[i * 4 + 3] = 255;
    }
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buf.dispose();
    final img = Fe2GpuImage(frame.image);
    _live.add(img);
    return img;
  }

  /// A float image from floats (tests and the device probe).
  Future<Fe2Image> floats(Float32List rgba, int width, int height) async {
    final img = Fe2GpuImage(await uploadFloat(rgba, width, height));
    _live.add(img);
    return img;
  }

  @override
  Fe2Image get tile => _tile;

  @override
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    final sh = _programs[kernel]!.fragmentShader();
    _shaders.add(sh);
    sh.setFloat(0, width.toDouble());
    sh.setFloat(1, height.toDouble());
    for (var i = 0; i < uniforms.length; i++) {
      sh.setFloat(2 + i, uniforms[i]);
    }
    for (var i = 0; i < inputs.length; i++) {
      sh.setImageSampler(i, (inputs[i] as Fe2GpuImage).image);
    }
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()
        ..shader = sh
        ..blendMode = ui.BlendMode.src,
    );
    final pic = rec.endRecording();
    // The final picture is 8-bit (the scan pass writes whole levels).
    final eight = kernel == Fe2Kernel.scan;
    final img = pic.toImageSync(
      width,
      height,
      targetFormat: eight ? ui.TargetPixelFormat.dontCare : ui.TargetPixelFormat.rgbaFloat32,
    );
    pic.dispose();
    passes++;
    final out = Fe2GpuImage(img);
    _live.add(out);
    if (!eight) {
      _bytes += width * height * 16;
      if (_bytes > peakBytes) peakBytes = _bytes;
    }
    return out;
  }

  @override
  void free(Fe2Image image) {
    final i = image as Fe2GpuImage;
    if (identical(i, _tile) || !_live.remove(i)) return;
    _bytes -= i.width * i.height * 16;
    i.image.dispose();
  }

  /// RGBA bytes of the 8-bit final picture.
  static Future<Uint8List> rgba(Fe2Image image) async {
    final i = (image as Fe2GpuImage).image;
    final bd = await i.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) throw StateError('FE2: the picture could not be read back');
    return bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
  }

  /// RGB bytes of the 8-bit final picture.
  static Future<Uint8List> bytes(Fe2Image image) async {
    final i = (image as Fe2GpuImage).image;
    final rgba = await Fe2GpuDevice.rgba(image);
    final n = i.width * i.height;
    final out = Uint8List(n * 3);
    for (var p = 0; p < n; p++) {
      out[p * 3] = rgba[p * 4];
      out[p * 3 + 1] = rgba[p * 4 + 1];
      out[p * 3 + 2] = rgba[p * 4 + 2];
    }
    return out;
  }

  /// RGBA floats of a float image (tests and the device probe).
  static Future<Float32List> readFloats(Fe2Image image) async {
    final i = (image as Fe2GpuImage).image;
    final bd = await i.toByteData(format: ui.ImageByteFormat.rawExtendedRgba128);
    if (bd == null) throw StateError('FE2: the image could not be read back');
    return bd.buffer.asFloat32List(bd.offsetInBytes, bd.lengthInBytes ~/ 4);
  }

  /// Frees every image and shader of the last frame (the tile stays).
  void reset() {
    for (final i in _live) {
      i.image.dispose();
    }
    _live.clear();
    for (final s in _shaders) {
      s.dispose();
    }
    _shaders.clear();
    _bytes = 0;
    passes = 0;
  }

  void dispose() {
    reset();
    _tile.image.dispose();
  }
}
