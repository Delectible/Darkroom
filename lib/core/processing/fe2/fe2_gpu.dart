import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'fe2_device.dart';
import 'fe2_jank.dart';
import 'fe2_noise.dart';

class Fe2GpuImage implements Fe2Image {
  Fe2GpuImage(ui.Image image) : width = image.width, height = image.height, _image = image, _owner = null;
  Fe2GpuImage._pending(this.width, this.height, this._owner);

  ui.Image? _image;
  final Fe2GpuDevice? _owner;

  /// The drawn image (after [Fe2GpuDevice.flush]).
  ui.Image get image => _image ?? (throw StateError('FE2: image read before its pass was drawn'));

  @override
  final int width;
  @override
  final int height;
}

/// The app left the front while the GPU was busy: reading back from the GPU
/// in the background crashes some drivers (CHANGELOG 162), so the work
/// stops; not the GPU's fault.
class Fe2Away implements Exception {
  const Fe2Away();
  @override
  String toString() => 'the app went to the background';
}

/// Film Engine 2 on the GPU: each pass a fragment shader drawn into a float
/// render target (dart:ui, Impeller). Main isolate only. [run] only records
/// a pass; the passes are drawn when a result is read back ([flush]).
/// [careful] (the app always): each pass finished before the next and
/// every upload read back before use. Without it some phones' GPUs (Pixel 9
/// Pro, 2.6.5) sample uploads and passes before they are written: garbage
/// or black, at random. With [pace] set, [pace] is awaited between passes
/// (the app waits for a screen frame, so the screen keeps drawing).
class Fe2GpuDevice implements Fe2Device {
  Fe2GpuDevice._(this._programs, this._tile);

  /// Loads the shaders and uploads the noise tile (checked: it is read back
  /// until it has arrived).
  static Future<Fe2GpuDevice> create() async {
    final programs = <Fe2Kernel, ui.FragmentProgram>{
      for (final k in Fe2Kernel.values) k: await ui.FragmentProgram.fromAsset(k.asset),
    };
    final data = _tileLayout(Fe2Noise.tileData());
    final tile = await uploadFloat(data, Fe2Noise.tile, Fe2Noise.tile * 2);
    final waits = await _arrivedFloat(tile, data);
    return Fe2GpuDevice._(programs, Fe2GpuImage(tile))..tileWaits = waits;
  }

  final Map<Fe2Kernel, ui.FragmentProgram> _programs;
  final Fe2GpuImage _tile;
  final _shaders = <ui.FragmentShader>[];
  final _live = <Fe2GpuImage>{};
  int _bytes = 0;
  final _todo = <(String, FutureOr<ui.Image?> Function())>[];
  final _made = <Fe2GpuImage>[];
  Future<void>? _flushing;

  /// Awaited between passes; null draws them all at once.
  Future<void> Function()? pace;

  /// Each pass finished before the next, and uploads checked (see above).
  bool careful = false;

  /// Stricter still (with [careful]): each pass read back in full before
  /// the next. Slower; for phones where careful isn't enough.
  bool thorough = false;

  /// Times an upload was read back before it had arrived (careful only;
  /// since the last [reset]), and the noise tile's.
  int uploadWaits = 0, tileWaits = 0;

  /// Debug: called with each pass as soon as it is finished (careful only).
  Future<void> Function(int index, ui.Image image)? onDrawn;
  int _drawn = 0;

  /// True while the app is in the background: no pass is drawn or read
  /// then ([Fe2Away]).
  bool Function()? away;

  void _check() {
    if (away?.call() ?? false) throw const Fe2Away();
  }

  /// Peak bytes of float images alive at once.
  int peakBytes = 0;

  /// Passes drawn since the last [reset].
  int passes = 0;

  /// Uploads checked and the picture read back in strips, a screen frame
  /// between them (one whole read of a 6 MP picture held the screen for
  /// 384 ms on the Pixel, 2.6.6, but that was four prints at once); the
  /// Pixel's upload check never matched this way (build 311). Off; Debug.
  static bool strips = false;

  /// Big passes (careful only) drawn in bands of about a megapixel, each
  /// finished and a screen frame between them, then put together: one
  /// 6 MP pass is a single job the screen's own frames wait behind (a
  /// full-size blur is the slowest). Off: on the Pixel the pictures came
  /// out 16-37 levels wrong (build 311), though exact here. Debug only.
  static bool bands = false;

  /// How long each step took since the last [reset] (ms): uploads, checks,
  /// each pass (drawn and finished), the read back.
  final steps = <(String, int)>[];

  /// The slowest [n] steps, for the shot's note.
  String slowest([int n = 4]) {
    final s = [...steps]..sort((a, b) => b.$2.compareTo(a.$2));
    return s.take(n).map((e) => '${e.$1} ${e.$2}').join(', ');
  }

  Future<T> _timed<T>(String label, Future<T> Function() f) async {
    final t = Stopwatch()..start();
    try {
      return await Fe2Jank.step(label, f);
    } finally {
      steps.add((label, t.elapsedMilliseconds));
    }
  }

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
    // (in an isolate: a full frame is too long a loop for the screen's thread)
    final rgba = width * height > 1 << 16 ? await _rgbaApart(rgb) : _rgba(rgb);
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final t = Stopwatch()..start();
    final frame = await Fe2Jank.step('upload', () async {
      final codec = await desc.instantiateCodec();
      try {
        return await codec.getNextFrame();
      } finally {
        codec.dispose();
      }
    });
    steps.add(('upload', t.elapsedMilliseconds));
    desc.dispose();
    buf.dispose();
    final img = Fe2GpuImage(frame.image);
    _live.add(img);
    if (careful) {
      uploadWaits += await _timed(
        'upload check',
        () => strips ? _arrivedRows(frame.image, rgba) : _arrived8(frame.image, rgba),
      );
    }
    return img;
  }

  // (static: a closure in [source] would carry the device, which can't be
  // sent to an isolate)
  static Future<Uint8List> _rgbaApart(Uint8List rgb) => Isolate.run(() => _rgba(rgb));

  static Uint8List _rgba(Uint8List rgb) {
    final n = rgb.length ~/ 3;
    final rgba = Uint8List(n * 4);
    for (var i = 0; i < n; i++) {
      rgba[i * 4] = rgb[i * 3];
      rgba[i * 4 + 1] = rgb[i * 3 + 1];
      rgba[i * 4 + 2] = rgb[i * 3 + 2];
      rgba[i * 4 + 3] = 255;
    }
    return rgba;
  }

  /// A float image from floats (tests and the device probe).
  Future<Fe2Image> floats(Float32List rgba, int width, int height) async {
    final img = Fe2GpuImage(await uploadFloat(rgba, width, height));
    _live.add(img);
    if (careful) uploadWaits += await _arrivedFloat(img.image, rgba);
    return img;
  }

  @override
  Fe2Image get tile => _tile;

  @override
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    // The final picture is 8-bit (the scan pass writes whole levels).
    final eight = kernel == Fe2Kernel.scan;
    final out = Fe2GpuImage._pending(width, height, this);
    final ins = [for (final i in inputs) i as Fe2GpuImage];
    final u = List<double>.of(uniforms);
    _made.add(out);
    _todo.add((
      '${kernel.name} ${width}x$height',
      () => careful && bands && width * height >= 2 << 20
          ? _drawBanded(kernel, ins, u, width, height, eight).then((img) => out._image = img)
          : out._image = _draw(kernel, ins, u, width, height, eight),
    ));
    passes++;
    _live.add(out);
    if (!eight) {
      _bytes += width * height * 16;
      if (_bytes > peakBytes) peakBytes = _bytes;
    }
    return out;
  }

  ui.Image _draw(
    Fe2Kernel kernel,
    List<Fe2GpuImage> inputs,
    List<double> uniforms,
    int width,
    int height,
    bool eight, {
    int y0 = 0,
    int? rows,
  }) {
    final sh = _programs[kernel]!.fragmentShader();
    _shaders.add(sh);
    sh.setFloat(0, width.toDouble());
    sh.setFloat(1, height.toDouble());
    for (var i = 0; i < uniforms.length; i++) {
      sh.setFloat(2 + i, uniforms[i]);
    }
    for (var i = 0; i < inputs.length; i++) {
      sh.setImageSampler(i, inputs[i].image);
    }
    final rec = ui.PictureRecorder();
    // (a band: the same pass moved up, the target only [rows] tall; the
    // shaders' coordinates are the pass's own, so nothing else changes)
    final c = ui.Canvas(rec);
    if (y0 != 0) c.translate(0, -y0.toDouble());
    c.drawRect(
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()
        ..shader = sh
        ..blendMode = ui.BlendMode.src,
    );
    final pic = rec.endRecording();
    final img = pic.toImageSync(
      width,
      rows ?? height,
      targetFormat: eight ? ui.TargetPixelFormat.dontCare : ui.TargetPixelFormat.rgbaFloat32,
    );
    pic.dispose();
    return img;
  }

  /// [_draw] in bands of about a megapixel (see [bands]), then copied 1:1
  /// into one picture.
  Future<ui.Image> _drawBanded(
    Fe2Kernel kernel,
    List<Fe2GpuImage> inputs,
    List<double> uniforms,
    int width,
    int height,
    bool eight,
  ) async {
    final rows = math.max(1, (1 << 20) ~/ width);
    final parts = <(int, ui.Image)>[];
    try {
      for (var y = 0; y < height; y += rows) {
        _check();
        final h = math.min(rows, height - y);
        final b = _draw(kernel, inputs, uniforms, width, height, eight, y0: y, rows: h);
        parts.add((y, b));
        await _finish(b);
        if (y + h < height) await pace?.call();
      }
      _check();
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      final paint = ui.Paint()
        ..filterQuality = ui.FilterQuality.none
        ..blendMode = ui.BlendMode.src;
      for (final (y, b) in parts) {
        c.drawImage(b, ui.Offset(0, y.toDouble()), paint);
      }
      final pic = rec.endRecording();
      final img = pic.toImageSync(
        width,
        height,
        targetFormat: eight ? ui.TargetPixelFormat.dontCare : ui.TargetPixelFormat.rgbaFloat32,
      );
      pic.dispose();
      // (the bands are freed only once the copy is done)
      await _finish(img);
      return img;
    } finally {
      for (final (_, b) in parts) {
        b.dispose();
      }
    }
  }

  @override
  void free(Fe2Image image) {
    final i = image as Fe2GpuImage;
    if (identical(i, _tile) || !_live.remove(i)) return;
    _bytes -= i.width * i.height * 16;
    _todo.add((
      'free',
      () {
        i._image?.dispose();
        i._image = null;
        return null;
      },
    ));
  }

  /// Draws every recorded pass (reads call this themselves).
  Future<void> flush() {
    final f = _flushing;
    if (f != null) return f.then((_) => flush());
    if (_todo.isEmpty) return Future.value();
    return _flushing = _drain().whenComplete(() => _flushing = null);
  }

  Future<void> _drain() async {
    while (_todo.isNotEmpty) {
      _check();
      final (label, step) = _todo.removeAt(0);
      final t = Stopwatch()..start();
      final drawn = await Fe2Jank.step(label, step);
      if (drawn == null) {
        if (label == 'free') Fe2Jank.after('free', const Duration(milliseconds: 30));
        continue;
      }
      final i = _drawn++;
      final p = pace;
      if (!careful && p == null) continue;
      // Wait for the pass itself (a one-pixel read), then for the screen.
      _check();
      await Fe2Jank.step('$label (on the GPU)', () => _finish(drawn));
      if (careful && thorough) await drawn.toByteData();
      steps.add((label, t.elapsedMilliseconds));
      final seen = onDrawn;
      if (careful && seen != null) await seen(i, drawn);
      // (small passes are quick: no need to give the screen a frame after
      // each of them)
      if (p != null && drawn.width * drawn.height >= 1 << 20) await p();
    }
  }

  /// Debug: [image]'s colour ([alpha] 0) or alpha (1) as floats, drawn and
  /// read at once (outside the recorded passes).
  Future<Float32List> readNow(ui.Image image, double alpha) async {
    final out = _draw(Fe2Kernel.peek, [Fe2GpuImage(image)], [alpha], image.width, image.height, false);
    try {
      final bd = await out.toByteData(format: ui.ImageByteFormat.rawExtendedRgba128);
      if (bd == null) throw StateError('FE2: the image could not be read back');
      return bd.buffer.asFloat32List(bd.offsetInBytes, bd.lengthInBytes ~/ 4);
    } finally {
      out.dispose();
    }
  }

  /// Reads [img] back until it holds what was uploaded (sampled every few
  /// thousand values); returns how many reads came back short.
  static Future<int> _arrived(ui.Image img, ui.ImageByteFormat format, bool Function(ByteData) same) async {
    for (var i = 0; i < 40; i++) {
      final bd = await img.toByteData(format: format);
      if (bd != null && same(bd)) return i;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    throw StateError('FE2: an upload never arrived on the GPU');
  }

  /// [_arrived8] on eight strips of 8 rows spread down the picture, read
  /// together (a whole read held the screen).
  static Future<int> _arrivedRows(ui.Image img, Uint8List want) async {
    final h = math.min(8, img.height);
    final ys = {for (var k = 0; k < 8; k++) ((img.height - h) * k / 7).round()}.toList();
    final row = img.width * 4;
    for (var i = 0; i < 40; i++) {
      final got = await _rowsOf(img, ys, h);
      var same = true;
      for (var k = 0; k < ys.length && same; k++) {
        final a = ys[k] * row, b = k * h * row;
        for (var j = 0; j < h * row; j++) {
          if (got[b + j] != want[a + j]) {
            same = false;
            break;
          }
        }
      }
      if (same) return i;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    throw StateError('FE2: an upload never arrived on the GPU');
  }

  static Future<int> _arrived8(ui.Image img, Uint8List want) =>
      _arrived(img, ui.ImageByteFormat.rawRgba, (bd) {
        if (bd.lengthInBytes != want.length) return false;
        final got = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
        for (var i = 0; i < want.length; i += 4093) {
          if (got[i] != want[i]) return false;
        }
        return got[want.length - 2] == want[want.length - 2];
      });

  static Future<int> _arrivedFloat(ui.Image img, Float32List want) =>
      _arrived(img, ui.ImageByteFormat.rawExtendedRgba128, (bd) {
        if (bd.lengthInBytes != want.lengthInBytes) return false;
        final got = bd.buffer.asFloat32List(bd.offsetInBytes, bd.lengthInBytes ~/ 4);
        bool near(int i) => (got[i] - want[i]).abs() <= 1e-6 * math.max(1.0, want[i].abs());
        for (var i = 0; i < want.length; i += 4093) {
          if (!near(i)) return false;
        }
        return near(want.length - 2);
      });

  static Future<void> _finish(ui.Image img) async {
    final rec = ui.PictureRecorder();
    ui.Canvas(
      rec,
    ).drawImageRect(img, const ui.Rect.fromLTWH(0, 0, 1, 1), const ui.Rect.fromLTWH(0, 0, 1, 1), ui.Paint());
    final pic = rec.endRecording();
    final one = pic.toImageSync(1, 1);
    pic.dispose();
    try {
      await one.toByteData();
    } finally {
      one.dispose();
    }
  }

  static Future<void> _ready(Fe2Image image) async {
    final o = (image as Fe2GpuImage)._owner;
    await o?.flush();
    o?._check();
  }

  /// RGBA bytes of the 8-bit final picture.
  static Future<Uint8List> rgba(Fe2Image image) async {
    await _ready(image);
    final g = image as Fe2GpuImage;
    final i = g.image;
    final o = g._owner;
    Future<Uint8List> read() async {
      if (!strips) {
        final bd = await i.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bd == null) throw StateError('FE2: the picture could not be read back');
        return bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      }
      final out = Uint8List(i.width * i.height * 4);
      final rows = math.max(1, (1 << 20) ~/ i.width);
      for (var y = 0; y < i.height; y += rows) {
        o?._check();
        final h = math.min(rows, i.height - y);
        out.setAll(y * i.width * 4, await _rowsOf(i, [y], h));
        // (the screen gets a frame between strips)
        if (y + h < i.height) await o?.pace?.call();
      }
      return out;
    }

    return o == null ? read() : o._timed('read back', read);
  }

  /// Rows [y0] (each) to + [h] of the 8-bit [img], stacked, as RGBA bytes:
  /// copied 1:1 into a small picture and read (a whole read holds the
  /// screen).
  static Future<Uint8List> _rowsOf(ui.Image img, List<int> y0, int h) async {
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    final w = img.width.toDouble();
    final paint = ui.Paint()
      ..filterQuality = ui.FilterQuality.none
      ..blendMode = ui.BlendMode.src;
    for (var k = 0; k < y0.length; k++) {
      c.drawImageRect(
        img,
        ui.Rect.fromLTWH(0, y0[k].toDouble(), w, h.toDouble()),
        ui.Rect.fromLTWH(0, (k * h).toDouble(), w, h.toDouble()),
        paint,
      );
    }
    final pic = rec.endRecording();
    final part = pic.toImageSync(img.width, h * y0.length);
    pic.dispose();
    try {
      final bd = await part.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) throw StateError('FE2: the picture could not be read back');
      return bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
    } finally {
      part.dispose();
    }
  }

  /// RGB bytes of the 8-bit final picture.
  static Future<Uint8List> bytes(Fe2Image image) async {
    final rgba = await Fe2GpuDevice.rgba(image);
    final n = image.width * image.height;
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
    await _ready(image);
    final i = (image as Fe2GpuImage).image;
    final bd = await i.toByteData(format: ui.ImageByteFormat.rawExtendedRgba128);
    if (bd == null) throw StateError('FE2: the image could not be read back');
    return bd.buffer.asFloat32List(bd.offsetInBytes, bd.lengthInBytes ~/ 4);
  }

  /// Frees every image and shader of the last frame (the tile stays).
  void reset() {
    if (_live.isNotEmpty || _made.isNotEmpty) {
      Fe2Jank.after('freeing the shot', const Duration(milliseconds: 150));
    }
    steps.clear();
    _todo.clear();
    for (final i in [..._live, ..._made]) {
      i._image?.dispose();
      i._image = null;
    }
    _made.clear();
    _live.clear();
    for (final s in _shaders) {
      s.dispose();
    }
    _shaders.clear();
    _bytes = 0;
    passes = 0;
    _drawn = 0;
    uploadWaits = 0;
  }

  void dispose() {
    reset();
    _tile.image.dispose();
  }
}
