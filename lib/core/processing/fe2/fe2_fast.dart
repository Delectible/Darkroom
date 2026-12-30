import 'dart:io' show sleep;
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'fe2_cpu.dart';
import 'fe2_device.dart';
import 'fe2_noise.dart';
import 'fe2_program.dart';

/// One step of the chain as [Fe2Fast] recorded it.
class _N implements Fe2Image {
  _N(this.kind, this.ins, this.u, this.width, this.height);

  final _K kind;
  final List<_N> ins;
  final Float64List u;
  @override
  final int width;
  @override
  final int height;

  /// The steps that read this one.
  final users = <_N>[];

  /// The whole image, if this step is kept whole (see [Fe2Fast]).
  Float32x4List? fullX;
  Float32List? full;
  bool whole = false, done = false;

  /// The first row [full] holds (a strip's copy holds only its own rows).
  int first = 0;

  /// Else its last [keep] rows.
  Float32x4List? ringX;
  Float32List? ring;
  Int32List? tags;
  int reach = 0, keep = 1;

  /// Rows worked out (bench: more than the height means rows made twice).
  int made = 0;

  // per-kind extras
  Uint8List? bytes; // the 8-bit source
  Float32List? table; // look-up tables
  Float64List? glass; // light: the glass's ways through
  Float32x4List? taps; // a blur's weights
  int radius = 0;
  Int32List? offs;
  final scratch = <Float32x4List?>[null, null, null, null];
  final scratchF = <Float32List?>[null, null, null, null];
}

enum _K {
  source,
  tile,
  grain,
  prep,
  down,
  blurH,
  blurV,
  undo,
  light,
  glow,
  soft,
  lens,
  lens2,
  spill,
  halation,
  sharp,
  expose,
  noise,
  develop,
  view,
  scan,
}

/// Film Engine 2 on the CPU, fast (2.6.9). The same chain and numbers as
/// [Fe2CpuDevice] (Fe2Program runs on this device too, but its passes are
/// only written down), then worked out a row at a time from the last pass
/// back:
///
///  * a pass that only looks at its own pixel, or a few rows around it
///    (the full-size blurs), keeps just those rows, so the back half of
///    the chain (sharpness to the scanner) never holds a whole image;
///  * the passes a shrunk copy or the lens's remap reads are kept whole,
///    written over their own input where they can be (about two float
///    images at the most, where the plain device held six);
///  * the tone curves (develop, the print, the scanner and its sRGB) are
///    tables read with a straight line between entries, and the blurs and
///    mixes work on four floats at once.
///
/// Not bit-identical to the plain device (float32 sums, the tables): a
/// print is within a level of it almost everywhere (test/fe2_fast_test).
/// The plain device stays the reference: the meter copy, the GPU's check
/// and the lab's parity tests use it.
class Fe2Fast implements Fe2Device, Fe2CpuWays, Fe2Measure {
  Fe2Fast(this.w, this.h, {this.rest = 0, this.metering = false, this.coarse = true});

  /// The metering copy: every pass is kept whole (it is small), so the
  /// whole-frame numbers can be read off as the chain is written down.
  final bool metering;

  @override
  final bool coarse;

  /// The frame's size.
  final int w, h;

  /// Rests this fraction of the time worked (see Fe2CpuDevice.rest).
  final double rest;

  /// Peak bytes of whole images alive at once.
  int peakBytes = 0;
  int _bytes = 0;

  final _nodes = <_N>[];
  final _ref = Fe2CpuDevice();
  late final _N _tile = _N(_K.tile, const [], Float64List(0), Fe2Noise.tile, Fe2Noise.tile)
    ..full = Fe2Noise.tileData();

  _N _add(_N n) {
    n.whole = metering;
    for (final i in n.ins) {
      i.users.add(n);
    }
    _nodes.add(n);
    return n;
  }

  // ---------------------------------------------------------------- recording

  /// The frame's 8-bit sRGB source (RGB bytes).
  Fe2Image source(Uint8List rgb) => _add(_N(_K.source, const [], Float64List(0), w, h)..bytes = rgb);

  /// A linear-light source (the metering copy; RGBA floats).
  Fe2Image linear(Float32List rgba) => _add(
    _N(_K.source, const [], Float64List(0), w, h)
      ..full = rgba
      ..fullX = rgba.buffer.asFloat32x4List(),
  );

  // The whole-frame numbers (the metering copy): the plain device's own
  // sums, on this device's passes.
  Fe2CpuImage _image(Fe2Image i) {
    final n = i as _N;
    _ensure(n);
    return Fe2CpuImage(n.width, n.height, n.full!);
  }

  @override
  double median(Fe2Image low, int f, int width, int height) => _ref.median(_image(low), f, width, height);

  @override
  List<double> mean(Fe2Image img, Fe2Image? glowLow, int f, double glow) =>
      _ref.mean(_image(img), glowLow == null ? null : _image(glowLow), f, glow);

  @override
  double white(Fe2Image v1, Fe2Image v2, double sharpen, List<double> lb) =>
      _ref.white(_image(v1), _image(v2), sharpen, lb);

  @override
  Fe2Image get tile => _tile;

  @override
  void free(Fe2Image image) {}

  @override
  Fe2Image grainField(int ox, int oy, double rho, bool mono, double size, int width, int height) => _add(
    _N(
      _K.grain,
      const [],
      Float64List.fromList([ox.toDouble(), oy.toDouble(), rho, mono ? 1 : 0]),
      width,
      height,
    )..table = _blurredTile(size),
  );

  @override
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    final ins = [for (final i in inputs) i as _N];
    final u = Float64List.fromList(uniforms);
    if (kernel == Fe2Kernel.blur) {
      final r = u[78].toInt();
      final taps = Float32List((r + 1) * 4).buffer.asFloat32x4List();
      for (var i = 0; i <= r; i++) {
        taps[i] = Float32x4(u[2 + i * 4], u[3 + i * 4], u[4 + i * 4], u[5 + i * 4]);
      }
      return _add(
        _N(u[0] > 0.5 ? _K.blurH : _K.blurV, ins, u, width, height)
          ..taps = taps
          ..radius = r,
      );
    }
    final kind = switch (kernel) {
      Fe2Kernel.prep => _K.prep,
      Fe2Kernel.down => _K.down,
      Fe2Kernel.undo => _K.undo,
      Fe2Kernel.light => _K.light,
      Fe2Kernel.glow => _K.glow,
      Fe2Kernel.soft => _K.soft,
      Fe2Kernel.lens => _K.lens,
      Fe2Kernel.lens2 => _K.lens2,
      Fe2Kernel.spill => _K.spill,
      Fe2Kernel.halation => _K.halation,
      Fe2Kernel.sharp => _K.sharp,
      Fe2Kernel.expose => _K.expose,
      Fe2Kernel.noise => _K.noise,
      Fe2Kernel.develop => _K.develop,
      Fe2Kernel.view => _K.view,
      Fe2Kernel.scan => _K.scan,
      Fe2Kernel.blur || Fe2Kernel.peek => throw UnsupportedError('fast: ${kernel.name}'),
    };
    return _add(_N(kind, ins, u, width, height));
  }

  // ------------------------------------------------------------------ running

  bool _low(_N n) => n.width != w || n.height != h;

  /// The picture (RGB bytes) of [out], the chain's last pass (the scanner).
  Uint8List bytes(Fe2Image out) {
    final last = _start(out);
    final res = Uint8List(w * h * 3);
    _rows(last, 0, h, res);
    return res;
  }

  /// [bytes] with the back of the chain (everything after the last whole
  /// pass: the sharpness, the film and the scanner, some two thirds of the
  /// work) split into [bands] strips, each in an isolate of its own (the
  /// first here). A strip's isolate gets a copy of what it reads: its rows
  /// of the whole passes, the shrunk images, the noise.
  Future<Uint8List> bytesBanded(Fe2Image out, int bands) async {
    final n = math.max(1, math.min(bands, h ~/ 64));
    _banded = n > 1 && !metering;
    final last = _start(out);
    final res = Uint8List(w * h * 3);
    if (!_banded) {
      _rows(last, 0, h, res);
      return res;
    }
    // the front: whatever the first row needs whole (then drop its rows)
    _scan(last, 0, Uint8List(w * 3), 0);
    for (final node in _nodes) {
      node
        ..ring = null
        ..ringX = null
        ..tags = null;
      if (node.bytes != null && node.users.every((c) => c.done)) node.bytes = null;
    }
    final whole = [
      for (final node in _nodes)
        if (node.full != null && node.whole) node,
    ];
    final all = [for (final node in whole) node.full!];
    final others = <Future<Uint8List>>[];
    final starts = [for (var b = 0; b <= n; b++) h * b ~/ n];
    try {
      for (var b = 1; b < n; b++) {
        final y0 = starts[b], y1 = starts[b + 1];
        final from = math.max(0, y0 - _margin), to = math.min(h, y1 + _margin);
        for (var i = 0; i < whole.length; i++) {
          whole[i]
            ..full = all[i].sublist(from * w * 4, to * w * 4)
            ..fullX = null
            ..first = from;
        }
        // (the isolate's copy is taken here, with this strip's rows)
        others.add(Isolate.run(() => _band(last, y0, y1)));
      }
    } finally {
      for (var i = 0; i < whole.length; i++) {
        whole[i]
          ..full = all[i]
          ..fullX = all[i].buffer.asFloat32x4List()
          ..first = 0;
      }
    }
    _rows(last, 0, starts[1], res);
    for (var b = 1; b < n; b++) {
      res.setAll(starts[b] * w * 3, await others[b - 1]);
    }
    return res;
  }

  Uint8List _band(_N last, int y0, int y1) {
    for (final node in _nodes) {
      final f = node.full;
      if (f != null && node.fullX == null) node.fullX = f.buffer.asFloat32x4List();
    }
    final res = Uint8List(w * (y1 - y0) * 3);
    _rows(last, y0, y1, res);
    return res;
  }

  _N _start(Fe2Image out) {
    final last = out as _N;
    if (last.kind != _K.scan) throw UnsupportedError('fast: the chain must end in the scanner');
    if (!metering) _plan(last);
    return last;
  }

  void _rows(_N last, int y0, int y1, Uint8List res) {
    final t = Stopwatch()..start();
    var slept = 0;
    for (var y = y0; y < y1; y++) {
      _child = 0;
      final t0 = _clock.elapsedMicroseconds;
      _scan(last, y, res, (y - y0) * w * 3);
      profile?['scan'] = (profile!['scan'] ?? 0) + _clock.elapsedMicroseconds - t0 - _child;
      if (rest > 0 && (y & 31) == 31) {
        final due = (t.elapsedMicroseconds * rest / (1 + rest)).round() - slept;
        if (due > 2000) {
          sleep(Duration(microseconds: due));
          slept += due;
        }
      }
    }
  }

  /// In strips: the lens's remap (it reads rows far from its own) is kept
  /// whole, so every strip reads only the rows near its own.
  bool _banded = false;

  /// The most rows above or below its own a strip reads of a whole pass.
  int _margin = 0;

  /// Which passes are kept whole, and how many rows the others keep.
  void _plan(_N last) {
    for (final n in _nodes) {
      if (_low(n)) continue;
      // a shrunk copy or the lens's remap reads all of its input
      n.whole =
          (_banded && n.kind == _K.lens) ||
          n.users.any((c) => _low(c) || (c.kind == _K.lens && identical(c.ins[0], n)));
    }
    for (final n in _nodes.reversed) {
      if (_low(n) || n.whole) continue;
      var reach = 0;
      for (final c in n.users) {
        final r = (c.whole ? 0 : c.reach) + (c.kind == _K.blurV ? c.radius : 0);
        if (r > reach) reach = r;
      }
      n.reach = reach;
      n.keep = 2 * reach + 2;
      if (reach + n.radius + 1 > _margin) _margin = reach + n.radius + 1;
    }
  }

  // (Every Float32List here is a plain list and every Float32x4List a view
  // of one: the compiled loops then know which they have. Mixed, they ran
  // a third slower.)
  Float32List _alloc(int width, int height) {
    _bytes += width * height * 16;
    peakBytes = math.max(peakBytes, _bytes);
    return Float32List(width * height * 4);
  }

  void _release(_N n) {
    n.done = true;
    if (metering) return;
    for (final i in n.ins) {
      if (i.kind == _K.tile || i.fullX == null) continue;
      if (i.users.every((c) => c.done)) {
        _bytes -= i.width * i.height * 16;
        i
          ..fullX = null
          ..full = null;
      }
    }
  }

  /// Makes sure a whole or shrunk pass is worked out.
  void _ensure(_N n) {
    if (n.full != null || n.kind == _K.tile) return;
    if (_low(n)) {
      _eager(n);
    } else if (n.whole) {
      _whole(n);
    }
  }

  /// A shrunk pass, all at once.
  void _eager(_N n) {
    for (final i in n.ins) {
      _ensure(i);
    }
    final a = n.ins.isEmpty ? null : n.ins[0];
    final t0 = _clock.elapsedMicroseconds;
    switch (n.kind) {
      case _K.down:
        final o = (n.full = _alloc(n.width, n.height)).buffer.asFloat32x4List();
        _down(a!.fullX!, a.width, a.height, o, n.width, n.height, n.u[0].toInt());
      case _K.blurH:
        final o = (n.full = _alloc(n.width, n.height)).buffer.asFloat32x4List();
        final s = a!.fullX!;
        for (var y = 0; y < n.height; y++) {
          _blurH(
            s,
            y * n.width,
            o,
            y * n.width,
            n.width,
            n.taps!,
            n.radius,
            n.offs ??= Int32List(2 * n.radius + 1),
          );
        }
      case _K.blurV:
        final o = (n.full = _alloc(n.width, n.height)).buffer.asFloat32x4List();
        final s = a!.fullX!;
        final r = n.radius, offs = Int32List(2 * r + 1);
        for (var y = 0; y < n.height; y++) {
          for (var i = 0; i <= r; i++) {
            offs[2 * i] = (y + i > n.height - 1 ? n.height - 1 : y + i) * n.width;
            if (i > 0) offs[2 * i - 1] = (y - i < 0 ? 0 : y - i) * n.width;
          }
          _blurV(s, offs, o, y * n.width, n.width, n.taps!, r);
        }
      default:
        // (the mottle's noise): the plain device's pass
        final k = Fe2Kernel.values.byName(n.kind.name);
        final out = _ref.run(
          k,
          [for (final i in n.ins) i.kind == _K.tile ? _ref.tile : Fe2CpuImage(i.width, i.height, i.full!)],
          n.u,
          n.width,
          n.height,
        ) as Fe2CpuImage;
        _bytes += n.width * n.height * 16;
        peakBytes = math.max(peakBytes, _bytes);
        n.full = out.data;
    }
    n.fullX = n.full!.buffer.asFloat32x4List();
    final prof = profile;
    if (prof != null) {
      final k = '${n.kind.name} (low)', all = _clock.elapsedMicroseconds - t0;
      prof[k] = (prof[k] ?? 0) + all;
      _child += all;
    }
    _release(n);
  }

  static const _over = {_K.undo, _K.light, _K.glow, _K.soft, _K.lens2, _K.halation};

  /// A full-size pass kept whole: over its own input where nothing else
  /// still reads that.
  void _whole(_N n) {
    for (final i in n.ins) {
      _ensure(i);
    }
    final a = n.ins.isEmpty ? null : n.ins[0];
    final over =
        !metering &&
        a != null &&
        _over.contains(n.kind) &&
        a.fullX != null &&
        a.users.every((c) => identical(c, n) || c.done);
    final o = over ? a.full! : _alloc(w, h);
    final ox = o.buffer.asFloat32x4List();
    for (var y = 0; y < h; y++) {
      _compute(n, y, o, ox, y * w * 4);
    }
    if (over) {
      a
        ..fullX = null
        ..full = null;
    }
    n
      ..fullX = ox
      ..full = o;
    _release(n);
  }

  // The row [_row] last fetched: its buffer (two views) and where it starts
  // (in floats).
  late Float32List _b;
  late Float32x4List _bx;
  int _o = 0;

  void _row(_N n, int y) {
    var f = n.full;
    if (f == null && (n.whole || _low(n))) {
      _ensure(n);
      f = n.full;
    }
    if (f != null) {
      _b = f;
      _bx = n.fullX!;
      _o = (y - n.first) * n.width * 4;
      return;
    }
    var ring = n.ring;
    if (ring == null) {
      ring = n.ring = Float32List(n.keep * w * 4);
      n.ringX = ring.buffer.asFloat32x4List();
      n.tags = Int32List(n.keep)..fillRange(0, n.keep, -1);
    }
    final s = y % n.keep, at = s * w * 4;
    final tags = n.tags!;
    if (tags[s] != y) {
      tags[s] = -1;
      _compute(n, y, ring, n.ringX!, at);
      tags[s] = y;
    }
    _b = ring;
    _bx = n.ringX!;
    _o = at;
  }

  /// Row [y] of input [slot] of [n], which may be a shrunk image (factor
  /// u[at]): then read back at full size (Fe2CpuDevice's _up, one row).
  void _in(_N n, int slot, int at, int y) {
    final src = n.ins[slot];
    if (!_low(src)) {
      _row(src, y);
      return;
    }
    _ensure(src);
    final f = n.u[at].toInt();
    final ax = _axis(w, f, src.width), ay = _axis(h, f, src.height);
    final outF = n.scratchF[slot] ??= Float32List(w * 4);
    final out = n.scratch[slot] ??= outF.buffer.asFloat32x4List();
    final tmp = _tmp ??= Float32List(w * 4).buffer.asFloat32x4List();
    final s = src.fullX!;
    _upRows(s, ay.i0[y] * src.width, ay.i1[y] * src.width, tmp, src.width, Float32x4.splat(ay.f[y]));
    _upCols(tmp, ax.i0, ax.i1, ax.fx, out, w);
    _bx = out;
    _b = outF;
    _o = 0;
  }

  @pragma('vm:never-inline')
  static void _upRows(Float32x4List s, int ra, int rb, Float32x4List tmp, int lw, Float32x4 wy) {
    for (var x = 0; x < lw; x++) {
      final p = s[ra + x];
      tmp[x] = p + (s[rb + x] - p) * wy;
    }
  }

  @pragma('vm:never-inline')
  static void _upCols(
    Float32x4List tmp,
    Int32List i0,
    Int32List i1,
    Float32x4List fx,
    Float32x4List out,
    int w,
  ) {
    for (var x = 0; x < w; x++) {
      final p = tmp[i0[x]];
      out[x] = p + (tmp[i1[x]] - p) * fx[x];
    }
  }

  Float32x4List? _tmp;
  final _axes = <int, _Axis>{};

  _Axis _axis(int n, int f, int ln) => _axes[(n * 32 + f) * 8192 + ln] ??= _Axis(n, f, ln);

  /// Bench: microseconds per kind of pass (its own, not its inputs').
  Map<String, int>? profile;
  final _clock = Stopwatch()..start();
  int _child = 0;

  void _compute(_N n, int y, Float32List o, Float32x4List ox, int oo) {
    n.made++;
    final prof = profile;
    if (prof == null) return _compute2(n, y, o, ox, oo);
    final t0 = _clock.elapsedMicroseconds, c0 = _child;
    _child = 0;
    _compute2(n, y, o, ox, oo);
    final all = _clock.elapsedMicroseconds - t0;
    prof[n.kind.name] = (prof[n.kind.name] ?? 0) + all - _child;
    _child = c0 + all;
  }

  void _compute2(_N n, int y, Float32List o, Float32x4List ox, int oo) {
    switch (n.kind) {
      case _K.prep:
        _prep(n, y, o, oo);
      case _K.undo:
        _undo(n, y, o, oo);
      case _K.light:
        _light(n, y, o, oo);
      case _K.glow:
        _glow(n, y, o, oo);
      case _K.soft:
        _soft(n, y, o, oo);
      case _K.lens:
        _lens(n, y, o, oo);
      case _K.lens2:
        _lens2(n, y, ox, oo >> 2);
      case _K.spill:
        _row(n.ins[0], y);
        _spill(_bx, _o >> 2, ox, oo >> 2, w, n.u[0], n.u[1], n.u[2]);
      case _K.halation:
        _halation(n, y, ox, oo >> 2);
      case _K.blurH:
        _row(n.ins[0], y);
        _blurH(_bx, _o >> 2, ox, oo >> 2, w, n.taps!, n.radius, n.offs ??= Int32List(2 * n.radius + 1));
      case _K.blurV:
        final src = n.ins[0];
        final r = n.radius;
        final offs = n.offs ??= Int32List(2 * r + 1);
        _row(src, y);
        offs[0] = _o >> 2;
        for (var i = 1; i <= r; i++) {
          _row(src, y - i < 0 ? 0 : y - i);
          offs[2 * i - 1] = _o >> 2;
          _row(src, y + i > h - 1 ? h - 1 : y + i);
          offs[2 * i] = _o >> 2;
        }
        _blurV(_bx, offs, ox, oo >> 2, w, n.taps!, r);
      case _K.sharp:
        _sharp(n, y, ox, oo >> 2);
      case _K.expose:
        _expose(n, y, o, oo);
      case _K.grain:
        _grain(n, y, o, oo);
      case _K.noise:
        _noise(n, y, o, oo);
      case _K.develop:
        _develop(n, y, o, oo);
      case _K.view:
        _view(n, y, o, oo);
      case _K.source || _K.tile || _K.down || _K.scan:
        throw StateError('fast: ${n.kind.name} has no rows');
    }
  }

  // ------------------------------------------------------------------ helpers
  //
  // Every hot loop below is a small function of its own with few arguments
  // (never inlined): compiled inside a bigger function its values no longer
  // fit the processor's registers and the same loop ran three times slower.

  static const _r0 = 0.2126, _r1 = 0.7152, _r2 = 0.0722;

  static double _sig(double u) => 1 / (1 + math.exp(-u));

  static double _softplus(double u) => u > 0 ? u + math.log(1 + math.exp(-u)) : math.log(1 + math.exp(u));

  static final _f1 = Float32List(1);

  /// sRGB byte -> linear, as the plain device has it (the byte as a float32).
  static final Float64List _srgb = () {
    final t = Float64List(256);
    for (var i = 0; i < 256; i++) {
      _f1[0] = i / 255;
      final v = _f1[0];
      t[i] = v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }
    return t;
  }();

  /// Linear 0..1 -> sRGB x 255, [_encN] steps.
  static const _encN = 8192;
  static final Float32List _enc = () {
    final t = Float32List(_encN + 2);
    for (var i = 0; i < t.length; i++) {
      final v = math.min(i / _encN, 1.0);
      t[i] = 255 * (v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1 / 2.4) - 0.055);
    }
    return t;
  }();

  static double _encode(double lin) {
    final v = lin < 0 ? 0.0 : (lin > 1 ? 1.0 : lin);
    final pos = v * _encN;
    final k = pos.toInt();
    final e0 = _enc[k];
    return e0 + (_enc[k + 1] - e0) * (pos - k);
  }

  // A table over the bits of a float: per power of two from 2^-20 to 2^8,
  // 256 steps (a straight line between them: the steps are even within a
  // power of two).
  static const _lgLo = -20, _lgHi = 8, _lgBase = (127 + _lgLo) << 8, _lgN = (_lgHi - _lgLo) << 8;

  static Float32List _bitsTable(double Function(double) f) {
    final t = Float32List(_lgN + 2);
    for (var j = 0; j < t.length; j++) {
      t[j] = f((1 + (j & 255) / 256) * math.pow(2.0, _lgLo + (j >> 8)));
    }
    return t;
  }

  /// expose's log10 exposure (over 18% grey) of a layer's light [e], its
  /// soft floor included.
  static double _logAt(double e) {
    final s = 0.5 * (e + math.sqrt(e * e + 1e-6));
    return math.log(math.max(s, 1e-6) / 0.18) * (1 / math.ln10);
  }

  static final Float32List _lg = _bitsTable(_logAt);
  static final Float32List _lg2 = _bitsTable((e) => math.log(e) * math.log2e);

  // Row-long scratch (used only once a pass's inputs are all fetched).
  late final Float32List _ta = Float32List(w * 4), _tb = Float32List(w * 4);

  /// o[oo + 4x] = the table (its [n] steps from [lo], [k] steps per unit,
  /// starting at [base]) at xs[xo + 4x]. Returns how many values fell
  /// outside it (left for the caller to work out in full).
  @pragma('vm:never-inline')
  static int _lerp(
    Float32List tab,
    int base,
    double lo,
    double k,
    int n,
    Float32List xs,
    int xo,
    Float32List o,
    int oo,
    int w,
  ) {
    var bad = 0;
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      final pos = (xs[xo + x] - lo) * k;
      if (pos >= 0 && pos < n) {
        final i = pos.toInt();
        final v0 = tab[base + i];
        o[oo + x] = v0 + (tab[base + i + 1] - v0) * (pos - i);
      } else {
        bad++;
      }
    }
    return bad;
  }

  /// o = a + k (a - b).
  @pragma('vm:never-inline')
  static void _mixTo(Float32List a, int ao, Float32List b, int bo, double k, Float32List o, int oo, int w) {
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      final v = a[ao + x];
      o[oo + x] = v + k * (v - b[bo + x]);
    }
  }

  /// o = a + k.
  @pragma('vm:never-inline')
  static void _addTo(Float32List a, int ao, double k, Float32List o, int oo, int w) {
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      o[oo + x] = a[ao + x] + k;
    }
  }

  // ------------------------------------------------------------------- passes

  void _prep(_N n, int y, Float32List o, int oo) {
    final src = n.ins[0];
    final bytes = src.bytes;
    if (bytes != null && n.u[0] < 0.5) {
      _prepRow(bytes, y * w * 3, o, oo, w, _srgb);
    } else if (bytes == null && n.u[0] > 0.5) {
      _prepLinear(src.full!, y * w * 4, o, oo, w);
    } else {
      throw UnsupportedError('fast: an 8-bit sRGB or a linear float source');
    }
  }

  @pragma('vm:never-inline')
  static void _prepLinear(Float32List s, int so, Float32List o, int oo, int w) {
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      final r = s[so + x], g = s[so + x + 1], b = s[so + x + 2];
      o[oo + x] = r;
      o[oo + x + 1] = g;
      o[oo + x + 2] = b;
      final v = ((_r0 * r + _r1 * g + _r2 * b - 0.90) * (1 / 0.09)).clamp(0.0, 1.0);
      o[oo + x + 3] = v * v * (3 - 2 * v);
    }
  }

  /// The noise tile under a Gaussian of [size] px, around its wrap (as
  /// Fe2CpuDevice.blurredTile; cached per isolate).
  static final _tiles = <int, Float32List>{};

  static Float32List _blurredTile(double size) => _tiles[(size * 1e4).round()] ??= () {
    const n = Fe2Noise.tile, m = n - 1;
    final r = (3 * size).ceil();
    final u = Fe2Program.blurUniforms(1, 0, [size, size, size, size], r);
    final taps = Float32List((r + 1) * 4).buffer.asFloat32x4List();
    for (var i = 0; i <= r; i++) {
      taps[i] = Float32x4.splat(u[2 + i * 4]);
    }
    final src = Fe2Noise.tileData().buffer.asFloat32x4List();
    final midF = Float32List(n * n * 4), outF = Float32List(n * n * 4);
    final mid = midF.buffer.asFloat32x4List(), out = outF.buffer.asFloat32x4List();
    // along each row: a copy with the wrap either side, then the sweeps
    final row = Float32List((n + 2 * r) * 4).buffer.asFloat32x4List();
    final offs = Int32List(2 * r + 1);
    offs[0] = r;
    for (var i = 1; i <= r; i++) {
      offs[2 * i - 1] = r - i;
      offs[2 * i] = r + i;
    }
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n + 2 * r; x++) {
        row[x] = src[y * n + ((x - r) & m)];
      }
      _blurV(row, offs, mid, y * n, n, taps, r);
    }
    for (var y = 0; y < n; y++) {
      offs[0] = y * n;
      for (var i = 1; i <= r; i++) {
        offs[2 * i - 1] = ((y - i) & m) * n;
        offs[2 * i] = ((y + i) & m) * n;
      }
      _blurV(mid, offs, out, y * n, n, taps, r);
    }
    return outF;
  }();

  @pragma('vm:never-inline')
  static void _prepRow(Uint8List bytes, int p, Float32List o, int oo, int w, Float64List t) {
    for (var q = oo; q < oo + w * 4; q += 4, p += 3) {
      final r = t[bytes[p]], g = t[bytes[p + 1]], b = t[bytes[p + 2]];
      o[q] = r;
      o[q + 1] = g;
      o[q + 2] = b;
      final v = ((_r0 * r + _r1 * g + _r2 * b - 0.90) * (1 / 0.09)).clamp(0.0, 1.0);
      o[q + 3] = v * v * (3 - 2 * v);
    }
  }

  @pragma('vm:never-inline')
  static void _down(Float32x4List s, int sw, int sh, Float32x4List o, int ow, int oh, int f) {
    final inv = 1 / (f * f);
    final whole = (ow - 1) * f + f <= sw ? ow : ow - 1;
    for (var y = 0; y < oh; y++) {
      for (var x = 0; x < ow; x++) {
        var acc = Float32x4.zero();
        if (x < whole) {
          for (var j = 0; j < f; j++) {
            final yy = y * f + j < sh ? y * f + j : sh - 1;
            final p = yy * sw + x * f;
            for (var i = 0; i < f; i++) {
              acc += s[p + i];
            }
          }
        } else {
          for (var j = 0; j < f; j++) {
            final yy = (y * f + j < sh ? y * f + j : sh - 1) * sw;
            for (var i = 0; i < f; i++) {
              acc += s[yy + (x * f + i < sw ? x * f + i : sw - 1)];
            }
          }
        }
        o[y * ow + x] = acc.scale(inv);
      }
    }
  }

  static void _blurH(
    Float32x4List s,
    int sp,
    Float32x4List o,
    int op,
    int w,
    Float32x4List t,
    int r,
    Int32List offs,
  ) {
    final a = r < w ? r : w, b = w - r > a ? w - r : a;
    if (b > a) {
      // the middle (no tap leaves the row): the same sweeps as down a column
      offs[0] = sp + a;
      for (var i = 1; i <= r; i++) {
        offs[2 * i - 1] = sp + a - i;
        offs[2 * i] = sp + a + i;
      }
      _blurV(s, offs, o, op + a, b - a, t, r);
    }
    _blurEdge(s, sp, o, op, w, t, r, 0, a);
    _blurEdge(s, sp, o, op, w, t, r, b, w);
  }

  @pragma('vm:never-inline')
  static void _blurEdge(
    Float32x4List s,
    int sp,
    Float32x4List o,
    int op,
    int w,
    Float32x4List t,
    int r,
    int from,
    int to,
  ) {
    for (var x = from; x < to; x++) {
      var acc = s[sp + x] * t[0];
      for (var i = 1; i <= r; i++) {
        final lo = x - i < 0 ? 0 : x - i, hi = x + i > w - 1 ? w - 1 : x + i;
        acc += (s[sp + lo] + s[sp + hi]) * t[i];
      }
      o[op + x] = acc;
    }
  }

  /// [offs]: where each tap's row starts in [s] (the middle, then the
  /// pairs either side).
  static void _blurV(
    Float32x4List s,
    Int32List offs,
    Float32x4List o,
    int op,
    int w,
    Float32x4List t,
    int r,
  ) {
    switch (r) {
      case 0:
        _v0(s, offs[0], o, op, w, t[0]);
        return;
      case 1:
        _v1(s, offs[0], offs[1], offs[2], o, op, w, t[0], t[1]);
        return;
      case 2:
        _v2(s, offs, o, op, w, t);
        return;
    }
    _v3(s, offs, o, op, w, t);
    var i = 4;
    for (; i + 1 <= r; i += 2) {
      _va2(s, offs[2 * i - 1], offs[2 * i], offs[2 * i + 1], offs[2 * i + 2], o, op, w, t[i], t[i + 1]);
    }
    if (i <= r) _va1(s, offs[2 * i - 1], offs[2 * i], o, op, w, t[i]);
  }

  @pragma('vm:never-inline')
  static void _v0(Float32x4List s, int m, Float32x4List o, int op, int w, Float32x4 t0) {
    for (var x = 0; x < w; x++) {
      o[op + x] = s[m + x] * t0;
    }
  }

  @pragma('vm:never-inline')
  static void _v1(
    Float32x4List s,
    int m,
    int a,
    int b,
    Float32x4List o,
    int op,
    int w,
    Float32x4 t0,
    Float32x4 t1,
  ) {
    for (var x = 0; x < w; x++) {
      o[op + x] = s[m + x] * t0 + (s[a + x] + s[b + x]) * t1;
    }
  }

  @pragma('vm:never-inline')
  static void _v2(Float32x4List s, Int32List offs, Float32x4List o, int op, int w, Float32x4List t) {
    final t0 = t[0], m = offs[0];
    final t1 = t[1], a1 = offs[1], b1 = offs[2];
    final t2 = t[2], a2 = offs[3], b2 = offs[4];
    for (var x = 0; x < w; x++) {
      o[op + x] = s[m + x] * t0 + (s[a1 + x] + s[b1 + x]) * t1 + (s[a2 + x] + s[b2 + x]) * t2;
    }
  }

  @pragma('vm:never-inline')
  static void _v3(Float32x4List s, Int32List offs, Float32x4List o, int op, int w, Float32x4List t) {
    final t0 = t[0], m = offs[0];
    final t1 = t[1], a1 = offs[1], b1 = offs[2];
    final t2 = t[2], a2 = offs[3], b2 = offs[4];
    final t3 = t[3], a3 = offs[5], b3 = offs[6];
    for (var x = 0; x < w; x++) {
      o[op + x] =
          s[m + x] * t0 +
          (s[a1 + x] + s[b1 + x]) * t1 +
          (s[a2 + x] + s[b2 + x]) * t2 +
          (s[a3 + x] + s[b3 + x]) * t3;
    }
  }

  @pragma('vm:never-inline')
  static void _va1(Float32x4List s, int a, int b, Float32x4List o, int op, int w, Float32x4 t) {
    for (var x = 0; x < w; x++) {
      o[op + x] += (s[a + x] + s[b + x]) * t;
    }
  }

  @pragma('vm:never-inline')
  static void _va2(
    Float32x4List s,
    int a,
    int b,
    int c,
    int d,
    Float32x4List o,
    int op,
    int w,
    Float32x4 ta,
    Float32x4 tb,
  ) {
    for (var x = 0; x < w; x++) {
      o[op + x] += (s[a + x] + s[b + x]) * ta + (s[c + x] + s[d + x]) * tb;
    }
  }

  void _undo(_N n, int y, Float32List o, int oo) {
    _in(n, 1, 0, y);
    final core = _b, co = _o;
    _in(n, 2, 3, y);
    final soft = _b, so = _o;
    _row(n.ins[0], y);
    _undoRow(_b, _o, core, co, soft, so, o, oo, w);
  }

  @pragma('vm:never-inline')
  static void _undoRow(
    Float32List a,
    int ao,
    Float32List core,
    int co0,
    Float32List soft,
    int so0,
    Float32List o,
    int oo,
    int w,
  ) {
    final lg = _lg2, fb = _fb, ib = _ib;
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      final r = a[ao + x], g = a[ao + x + 1], b = a[ao + x + 2];
      final c = (((_r0 * r + _r1 * g + _r2 * b) - 0.72) * (1 / 0.26)).clamp(0.0, 1.0);
      final cs = c * c * (3 - 2 * c);
      final cl = a[ao + x + 3], cv = core[co0 + x + 3];
      final gain = 1 + 1.2 * cs * cs + 5.0 * cl * cv * cv;
      var orr = r * gain, og = g * gain, ob = b * gain;
      final sr = soft[so0 + x], sg = soft[so0 + x + 1], sb = soft[so0 + x + 2];
      final mx = sr > sg ? (sr > sb ? sr : sb) : (sg > sb ? sg : sb);
      if (mx > 0.86) {
        final mn = sr < sg ? (sr < sb ? sr : sb) : (sg < sb ? sg : sb);
        final sat = 0.7 * (mx - mn) / mx;
        final ar = ((sr - 0.86) * (1 / 0.13)).clamp(0.0, 1.0), br = ((r - 0.45) * (1 / 0.35)).clamp(0.0, 1.0);
        final ag = ((sg - 0.86) * (1 / 0.13)).clamp(0.0, 1.0), bg = ((g - 0.45) * (1 / 0.35)).clamp(0.0, 1.0);
        final ab = ((sb - 0.86) * (1 / 0.13)).clamp(0.0, 1.0), bb = ((b - 0.45) * (1 / 0.35)).clamp(0.0, 1.0);
        orr *= 1 + ar * ar * (3 - 2 * ar) * br * br * (3 - 2 * br) * sat;
        og *= 1 + ag * ag * (3 - 2 * ag) * bg * bg * (3 - 2 * bg) * sat;
        ob *= 1 + ab * ab * (3 - 2 * ab) * bb * bb * (3 - 2 * bb) * sat;
      }
      o[oo + x] = orr;
      o[oo + x + 1] = og;
      o[oo + x + 2] = ob;
      // log2 of the luminance (from 1e-4 up), from the table
      var l = _r0 * orr + _r1 * og + _r2 * ob;
      l = l < 1e-4 ? 1e-4 : (l > 255 ? 255.0 : l);
      fb[0] = l;
      final bits = ib[0], j = (bits >> 15) - _lgBase;
      final v0 = lg[j];
      o[oo + x + 3] = v0 + (lg[j + 1] - v0) * ((bits & 0x7fff) * (1 / 32768));
    }
  }

  static final _fb = Float32List(1);
  static final _ib = _fb.buffer.asInt32List();

  /// light: the phone's large-scale brightness undone (2^(0.28 (base -
  /// ref))), as a table over the base's log2 brightness.
  static const _gLo = -20.0, _gHi = 12.0, _gK = _tn / (_gHi - _gLo);

  void _light(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    final phone = u[3] > 0.5, ref = u[4];
    final glass = u[8] > 0.5;
    final gain = _ta;
    const k28 = 0.28 * math.ln2;
    if (phone) {
      var tab = n.table;
      if (tab == null) {
        tab = n.table = Float32List(_tn + 2);
        for (var k = 0; k < _tn + 2; k++) {
          tab[k] = math.exp(k28 * (_gLo + k / _gK - ref));
        }
      }
      _in(n, 1, 0, y);
      final base = _b, bo = _o;
      if (_lerp(tab, 0, _gLo, _gK, _tn, base, bo + 3, gain, 0, w) > 0) {
        for (var x = 0; x < w; x++) {
          final v = base[bo + x * 4 + 3];
          if (!(v >= _gLo && v < _gHi)) gain[x * 4] = math.exp(k28 * (v - ref));
        }
      }
    }
    _row(n.ins[0], y);
    if (!glass) {
      _lightPlain(_b, _o, phone ? gain : null, o, oo, w, u[5], u[6], u[7]);
      return;
    }
    // the glass: each colour's nine ways through it, in the middle and at the rim
    var gt = n.glass;
    if (gt == null) {
      gt = n.glass = Float64List(48);
      for (var half = 0; half < 2; half++) {
        final at = 14 + half * 12, to = half * 24;
        for (var c = 0; c < 3; c++) {
          gt[to + c] = u[at + c];
        }
        // the secondary's pair, by the smallest channel (r, g, b)
        gt.setAll(to + 3, [0, u[at + 3], u[at + 4], u[at + 5], 0, u[at + 6], u[at + 7], u[at + 8], 0]);
        // the primary, by the largest
        gt.setAll(to + 12, [u[at + 9], 0, 0, 0, u[at + 10], 0, 0, 0, u[at + 11]]);
      }
    }
    final cy = (h - 1) / 2, cx = (w - 1) / 2;
    _lightGlass(_b, _o, phone ? gain : null, o, oo, w, u, gt, (y - cy) * (y - cy), cx, cy * cy + cx * cx);
  }

  @pragma('vm:never-inline')
  static void _lightPlain(
    Float32List b,
    int ao,
    Float32List? gain,
    Float32List o,
    int oo,
    int w,
    double mr,
    double mg,
    double mb,
  ) {
    final end = w * 4;
    if (gain == null) {
      for (var x = 0; x < end; x += 4) {
        o[oo + x] = b[ao + x] * mr;
        o[oo + x + 1] = b[ao + x + 1] * mg;
        o[oo + x + 2] = b[ao + x + 2] * mb;
        o[oo + x + 3] = 0;
      }
      return;
    }
    for (var x = 0; x < end; x += 4) {
      final k = gain[x];
      o[oo + x] = b[ao + x] * k * mr;
      o[oo + x + 1] = b[ao + x + 1] * k * mg;
      o[oo + x + 2] = b[ao + x + 2] * k * mb;
      o[oo + x + 3] = 0;
    }
  }

  @pragma('vm:never-inline')
  static void _lightGlass(
    Float32List b,
    int ao,
    Float32List? gain,
    Float32List o,
    int oo,
    int w,
    Float64List u,
    Float64List gt,
    double dy2,
    double cx,
    double den,
  ) {
    final mr = u[5], mg = u[6], mb = u[7];
    final mono = u[9] > 0.5, vivid = u[10], ir = u[11];
    final edgeFrom = u[12], glowFrom = u[13];
    for (var x = 0; x < w; x++) {
      final i = ao + x * 4, q = oo + x * 4;
      final k = gain == null ? 1.0 : gain[x * 4];
      final r = b[i] * k * mr, g = b[i + 1] * k * mg, bb = b[i + 2] * k * mb;
      // glass.through: white + one secondary + one primary, each through its pair
      final rmin = r <= g && r <= bb;
      final lo = rmin ? 0 : (g <= bb ? 1 : 2);
      final isR = r >= g && r >= bb;
      final hi = isR ? 0 : (g >= bb ? 1 : 2);
      final m = lo == 0 ? r : (lo == 1 ? g : bb), top = hi == 0 ? r : (hi == 1 ? g : bb);
      final second = lo == 0 ? (g < bb ? g : bb) : (lo == 1 ? (r < bb ? r : bb) : (r < g ? r : g));
      final ks = second - m, kp = top - second;
      final sa = 3 + lo * 3, pa = 12 + hi * 3;
      var orr = m * gt[0] + ks * gt[sa] + kp * gt[pa];
      var og = m * gt[1] + ks * gt[sa + 1] + kp * gt[pa + 1];
      var ob = m * gt[2] + ks * gt[sa + 2] + kp * gt[pa + 2];
      final rad = math.sqrt((dy2 + (x - cx) * (x - cx)) / den);
      final xm = ((rad - edgeFrom) / (1 - edgeFrom)).clamp(0.0, 1.0);
      if (xm > 0) {
        final mix = xm * xm * (3 - 2 * xm);
        orr += (m * gt[24] + ks * gt[24 + sa] + kp * gt[24 + pa] - orr) * mix;
        og += (m * gt[25] + ks * gt[25 + sa] + kp * gt[25 + pa] - og) * mix;
        ob += (m * gt[26] + ks * gt[26 + sa] + kp * gt[26 + pa] - ob) * mix;
      }
      if (mono && ir > 0) {
        final leaf = math.max(g - math.max(r, bb), 0.0) / (g + 1e-4);
        final add = ir * leaf * g * u[15];
        orr += add;
        og += add;
        ob += add;
      }
      if (!mono && vivid > 0) {
        final yy = _r0 * orr + _r1 * og + _r2 * ob;
        orr = math.max(yy + (orr - yy) * (1 + vivid), 0.0);
        og = math.max(yy + (og - yy) * (1 + vivid), 0.0);
        ob = math.max(yy + (ob - yy) * (1 + vivid), 0.0);
      }
      o[q] = orr;
      o[q + 1] = og;
      o[q + 2] = ob;
      o[q + 3] = math.max(top - glowFrom, 0.0);
    }
  }

  void _glow(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    _in(n, 1, 0, y);
    final br = _b, bo = _o;
    _row(n.ins[0], y);
    _glowRow(_b, _o, br, bo, o, oo, w, u[3], u[4], u[5]);
  }

  @pragma('vm:never-inline')
  static void _glowRow(
    Float32List c,
    int co,
    Float32List br,
    int bo,
    Float32List o,
    int oo,
    int w,
    double g0,
    double g1,
    double g2,
  ) {
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      final a = br[bo + x + 3];
      o[oo + x] = c[co + x] + a * g0;
      o[oo + x + 1] = c[co + x + 1] + a * g1;
      o[oo + x + 2] = c[co + x + 2] + a * g2;
      o[oo + x + 3] = 0;
    }
  }

  void _soft(_N n, int y, Float32List o, int oo) {
    _in(n, 1, 0, y);
    final s = _b, so = _o;
    _row(n.ins[0], y);
    _softRow(_b, _o, s, so, o, oo, w, n.u[3]);
  }

  @pragma('vm:never-inline')
  static void _softRow(
    Float32List dd,
    int d0,
    Float32List s,
    int so,
    Float32List o,
    int oo,
    int w,
    double mg,
  ) {
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      for (var k = 0; k < 3; k++) {
        final v = dd[d0 + x + k], sv = s[so + x + k];
        o[oo + x + k] = v + mg * math.max(sv - v, 0.0) + 0.25 * mg * sv;
      }
    }
  }

  /// lens: the vignette (2^(-vig r2)) as a table over r2 (0 to 1).
  static const _vgN = 2048;

  void _lens(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    final src = n.ins[0];
    _ensure(src);
    var tab = n.table;
    if (tab == null) {
      tab = n.table = Float32List(_vgN + 2);
      for (var k = 0; k < _vgN + 2; k++) {
        tab[k] = math.exp(-u[2] * math.ln2 * k / _vgN);
      }
    }
    if (u[0] == 0 && u[1] == 0) {
      _lensPlain(src.full!, y * w * 4, o, oo, w, h, y, tab);
    } else {
      _lensRemap(src.full!, o, oo, w, h, y, tab, u[0], u[1]);
    }
  }

  @pragma('vm:never-inline')
  static void _lensPlain(Float32List s, int so, Float32List o, int oo, int w, int h, int y, Float32List tab) {
    final cy = (h - 1) / 2, cx = (w - 1) / 2;
    final kd = _vgN / (cy * cy + cx * cx);
    final dy2 = (y - cy) * (y - cy);
    for (var x = 0; x < w; x++) {
      final dx = x - cx;
      final pos = (dy2 + dx * dx) * kd;
      final i = pos.toInt();
      final v0 = tab[i];
      final v = v0 + (tab[i + 1] - v0) * (pos - i);
      final p = x * 4;
      o[oo + p] = s[so + p] * v;
      o[oo + p + 1] = s[so + p + 1] * v;
      o[oo + p + 2] = s[so + p + 2] * v;
    }
  }

  @pragma('vm:never-inline')
  static void _lensRemap(
    Float32List s,
    Float32List o,
    int oo,
    int w,
    int h,
    int y,
    Float32List tab,
    double dist,
    double ca,
  ) {
    final cy = (h - 1) / 2, cx = (w - 1) / 2;
    final den = cy * cy + cx * cx;
    final dy = y - cy, dy2 = dy * dy;
    final xMax = (w - 1).toDouble(), yMax = (h - 1).toDouble();
    final w4 = w * 4;
    for (var x = 0; x < w; x++) {
      final q = oo + x * 4;
      final dx = x - cx;
      final r2 = (dy2 + dx * dx) / den;
      final pos = r2 * _vgN;
      final i = pos.toInt();
      final t0 = tab[i];
      final v = t0 + (tab[i + 1] - t0) * (pos - i);
      final k0 = (1 + dist * r2) / (1 + dist);
      for (var c = 0; c < 3; c++) {
        final k = k0 + (c == 0 ? ca : (c == 2 ? -ca : 0.0));
        var sx = cx + dx * k, sy = cy + dy * k;
        sx = sx < 0 ? 0 : (sx > xMax ? xMax : sx);
        sy = sy < 0 ? 0 : (sy > yMax ? yMax : sy);
        var x0 = sx.toInt(), y0 = sy.toInt();
        if (x0 > w - 2) x0 = w - 2;
        if (y0 > h - 2) y0 = h - 2;
        final fx = sx - x0, fy = sy - y0;
        final p = (y0 * w + x0) * 4 + c;
        final a = s[p] * (1 - fx) + s[p + 4] * fx;
        final b = s[p + w4] * (1 - fx) + s[p + w4 + 4] * fx;
        o[q + c] = (a * (1 - fy) + b * fy) * v;
        if (ca == 0) {
          // one remap for the three colours
          for (var p2 = p + 1; p2 < p + 3; p2++) {
            final a2 = s[p2] * (1 - fx) + s[p2 + 4] * fx;
            final b2 = s[p2 + w4] * (1 - fx) + s[p2 + w4 + 4] * fx;
            o[q + p2 - p] = (a2 * (1 - fy) + b2 * fy) * v;
          }
          break;
        }
      }
    }
  }

  void _lens2(_N n, int y, Float32x4List o, int op) {
    final u = n.u;
    final glow = u[3], glare = u[4], mult = u[8];
    final k = Float32x4.splat((1 - glare) * mult);
    final add = Float32x4(glare * u[5] * mult, glare * u[6] * mult, glare * u[7] * mult, 0);
    if (glow > 0) {
      _in(n, 1, 0, y);
      final gl = _bx, go = _o >> 2;
      _row(n.ins[0], y);
      _lens2Glow(_bx, _o >> 2, gl, go, o, op, w, Float32x4.splat(glow), k, add);
    } else {
      _row(n.ins[0], y);
      _lens2Plain(_bx, _o >> 2, o, op, w, k, add);
    }
  }

  @pragma('vm:never-inline')
  static void _lens2Glow(
    Float32x4List f,
    int fo,
    Float32x4List gl,
    int go,
    Float32x4List o,
    int op,
    int w,
    Float32x4 gw,
    Float32x4 k,
    Float32x4 add,
  ) {
    for (var x = 0; x < w; x++) {
      o[op + x] = (f[fo + x] + gl[go + x] * gw) * k + add;
    }
  }

  @pragma('vm:never-inline')
  static void _lens2Plain(
    Float32x4List f,
    int fo,
    Float32x4List o,
    int op,
    int w,
    Float32x4 k,
    Float32x4 add,
  ) {
    for (var x = 0; x < w; x++) {
      o[op + x] = f[fo + x] * k + add;
    }
  }

  /// Ordinary light turned down, bright light kept (Fe2CpuDevice._spill).
  @pragma('vm:never-inline')
  static void _spill(
    Float32x4List a,
    int ao,
    Float32x4List o,
    int op,
    int w,
    double all,
    double lo,
    double hi,
  ) {
    final ka = Float32x4.splat(all), kb = Float32x4.splat(1 - all);
    final from = Float32x4.splat(lo), per = Float32x4.splat(1 / (hi - lo));
    final zero = Float32x4.zero(),
        one = Float32x4.splat(1),
        two = Float32x4.splat(2),
        three = Float32x4.splat(3);
    for (var x = 0; x < w; x++) {
      final p = a[ao + x];
      final top = p.max(p.shuffle(Float32x4.yzxw)).max(p.shuffle(Float32x4.zxyw));
      // (the fourth lane is spare: it only ever multiplies itself)
      final t = ((top - from) * per).max(zero).min(one);
      o[op + x] = p * (ka + kb * (t * t * (three - two * t)));
    }
  }

  void _halation(_N n, int y, Float32x4List o, int op) {
    final u = n.u;
    _in(n, 1, 0, y);
    final h1 = _bx, o1 = _o >> 2;
    _in(n, 2, 3, y);
    final h2 = _bx, o2 = _o >> 2;
    _in(n, 3, 6, y);
    final h3 = _bx, o3 = _o >> 2;
    _row(n.ins[0], y);
    final k1 = Float32x4(u[9] / 1.75, u[10] / 1.75, u[11] / 1.75, 0);
    // (two sweeps: the light and the first halo, then the wider two)
    _mad1(_bx, _o >> 2, h1, o1, o, op, w, k1);
    _mad2(h2, o2, h3, o3, o, op, w, k1.scale(0.5), k1.scale(0.25));
  }

  /// o = a + b k.
  @pragma('vm:never-inline')
  static void _mad1(
    Float32x4List a,
    int ao,
    Float32x4List b,
    int bo,
    Float32x4List o,
    int op,
    int w,
    Float32x4 k,
  ) {
    for (var x = 0; x < w; x++) {
      o[op + x] = a[ao + x] + b[bo + x] * k;
    }
  }

  /// o += a ka + b kb.
  @pragma('vm:never-inline')
  static void _mad2(
    Float32x4List a,
    int ao,
    Float32x4List b,
    int bo,
    Float32x4List o,
    int op,
    int w,
    Float32x4 ka,
    Float32x4 kb,
  ) {
    for (var x = 0; x < w; x++) {
      o[op + x] += a[ao + x] * ka + b[bo + x] * kb;
    }
  }

  /// o = a ka + b kb.
  @pragma('vm:never-inline')
  static void _mix2(
    Float32x4List a,
    int ao,
    Float32x4List b,
    int bo,
    Float32x4List o,
    int op,
    int w,
    Float32x4 ka,
    Float32x4 kb,
  ) {
    for (var x = 0; x < w; x++) {
      o[op + x] = a[ao + x] * ka + b[bo + x] * kb;
    }
  }

  void _sharp(_N n, int y, Float32x4List o, int op) {
    final edge = n.u[0] > 0.5;
    _row(n.ins[0], y);
    final c1 = _bx, p1 = _o >> 2;
    _row(n.ins[1], y);
    final c2 = _bx, p2 = _o >> 2;
    final ka = Float32x4.splat(0.38), kb = Float32x4.splat(0.62);
    _mix2(c1, p1, c2, p2, o, op, w, ka, kb);
    if (!edge) return;
    _row(n.ins[2], y);
    final e1 = _bx, q1 = _o >> 2;
    _row(n.ins[3], y);
    final tmp = _tx ??= Float32List(w * 4).buffer.asFloat32x4List();
    _mix2(e1, q1, _bx, _o >> 2, tmp, 0, w, ka, kb);
    final cy = (h - 1) / 2, cx = (w - 1) / 2;
    _sharpEdge(tmp, o, op, w, (y - cy) * (y - cy), cx, 1 / (cy * cy + cx * cx));
  }

  Float32x4List? _tx;

  /// o += (e - o) x how far out the pixel is.
  @pragma('vm:never-inline')
  static void _sharpEdge(Float32x4List e, Float32x4List o, int op, int w, double dy2, double cx, double inv) {
    for (var x = 0; x < w; x++) {
      final dx = x - cx;
      final k = (dy2 + dx * dx) * inv;
      final c = o[op + x];
      o[op + x] = c + (e[x] - c).scale(k > 1 ? 1.0 : k);
    }
  }

  /// expose: the interimage's weight (sigmoid((n - t - 0.9) / 0.35)) as a
  /// table over the middle layer's log exposure.
  static const _iLo = -8.0, _iHi = 8.0, _iK = _tn / (_iHi - _iLo);

  void _expose(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    _row(n.ins[0], y);
    final s = _b, so = _o;
    final mono = u[0] > 0.5;
    final nc = mono ? 1 : 3;
    for (var c = 0; c < nc; c++) {
      final at = mono ? 1 : 4 + c * 3;
      if (_logRow(s, so, o, oo + c, w, u[at], u[at + 1], u[at + 2], _lg, _fb, _ib) > 0) {
        // outside the table: in full
        for (var x = 0; x < w * 4; x += 4) {
          final e = u[at] * s[so + x] + u[at + 1] * s[so + x + 1] + u[at + 2] * s[so + x + 2];
          _f1[0] = e;
          final v = _f1[0];
          if (!(v >= 9.5367431640625e-7 && v < 256)) o[oo + c + x] = _logAt(e);
        }
      }
    }
    if (mono) {
      _spread(o, oo, w, 0, 0, 0);
      return;
    }
    if (u[13] == 0) return;
    var tab = n.table;
    if (tab == null) {
      tab = n.table = Float32List(_tn + 2);
      for (var k = 0; k < _tn + 2; k++) {
        tab[k] = _sig((_iLo + k / _iK - u[14] - 0.9) / 0.35) / u[15];
      }
    }
    _interimage(o, oo, w, u, tab);
  }

  /// o[oo + 4x] = log10 exposure of (k0 r + k1 g + k2 b), from the table;
  /// returns how many were outside it.
  @pragma('vm:never-inline')
  static int _logRow(
    Float32List s,
    int so,
    Float32List o,
    int oo,
    int w,
    double k0,
    double k1,
    double k2,
    Float32List lg,
    Float32List fb,
    Int32List ib,
  ) {
    var bad = 0;
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      fb[0] = k0 * s[so + x] + k1 * s[so + x + 1] + k2 * s[so + x + 2];
      final bits = ib[0], j = (bits >> 15) - _lgBase;
      if (j >= 0 && j < _lgN) {
        final v0 = lg[j];
        o[oo + x] = v0 + (lg[j + 1] - v0) * ((bits & 0x7fff) * (1 / 32768));
      } else {
        bad++;
      }
    }
    return bad;
  }

  /// The first channel plus a constant each, into all three (black and white).
  @pragma('vm:never-inline')
  static void _spread(Float32List o, int oo, int w, double a0, double a1, double a2) {
    for (var q = oo; q < oo + w * 4; q += 4) {
      final v = o[q];
      o[q] = v + a0;
      o[q + 1] = v + a1;
      o[q + 2] = v + a2;
    }
  }

  @pragma('vm:never-inline')
  static void _interimage(Float32List o, int oo, int w, Float64List u, Float32List tab) {
    final ii = u[13];
    for (var q = oo; q < oo + w * 4; q += 4) {
      final x0 = o[q], x1 = o[q + 1], x2 = o[q + 2];
      // the middle of the three
      final lo = x0 < x1 ? x0 : x1, hi = x0 < x1 ? x1 : x0;
      final m = lo > (hi < x2 ? hi : x2) ? lo : (hi < x2 ? hi : x2);
      var pos = (m - _iLo) * _iK;
      pos = pos < 0 ? 0 : (pos > _tn ? _tn.toDouble() : pos);
      final i = pos.toInt();
      final t0 = tab[i];
      final wv = t0 + (tab[i + 1] - t0) * (pos - i);
      final k = 1 + ii * wv;
      final y0 = m + k * (x0 - m), y1 = m + k * (x1 - m), y2 = m + k * (x2 - m);
      final g01 = y1 - y0, g02 = y2 - y0, g12 = y2 - y1;
      // each layer held back by the layers above it
      o[q] = y0 - wv * ((g01 > 0 ? g01 * u[17] : 0) + (g02 > 0 ? g02 * u[18] : 0));
      o[q + 1] = y1 - wv * ((g01 < 0 ? -g01 * u[19] : 0) + (g12 > 0 ? g12 * u[21] : 0));
      o[q + 2] = y2 - wv * ((g02 < 0 ? -g02 * u[22] : 0) + (g12 < 0 ? -g12 * u[23] : 0));
    }
  }

  void _grain(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    _noiseRow(
      n.table!,
      u[0].toInt(),
      ((y + u[1].toInt()) & (Fe2Noise.tile - 1)) * Fe2Noise.tile,
      u[2],
      u[3] > 0.5,
      o,
      oo,
      w,
    );
  }

  void _noise(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    _noiseRow(
      _tile.full!,
      u[0].toInt(),
      ((y + u[1].toInt()) & (Fe2Noise.tile - 1)) * Fe2Noise.tile,
      u[2],
      u[3] > 0.5,
      o,
      oo,
      w,
    );
  }

  @pragma('vm:never-inline')
  static void _noiseRow(Float32List t, int ox, int row, double rho, bool mono, Float32List o, int oo, int w) {
    final a = math.sqrt(rho), b = math.sqrt(1 - rho);
    const m = Fe2Noise.tile - 1;
    for (var x = 0; x < w; x++) {
      final p = (row + ((x + ox) & m)) * 4;
      final q = oo + x * 4;
      final s = t[p];
      if (mono) {
        o[q] = s;
        o[q + 1] = s;
        o[q + 2] = s;
      } else {
        final as = a * s;
        o[q] = as + b * t[p + 1];
        o[q + 1] = as + b * t[p + 2];
        o[q + 2] = as + b * t[p + 3];
      }
      o[q + 3] = s;
    }
  }

  // The tone tables: [_tn] steps from a low to a high value (log exposure
  // or density), read with a straight line between entries; a value outside
  // is worked out in full.
  static const _tn = 4096;

  /// develop: per channel, three tables: the density, and the fast and
  /// slow grains' strengths there.
  static const _dLo = -6.0, _dHi = 4.0, _dK = _tn / (_dHi - _dLo);

  static void _developAt(Float64List u, int c, double xv, Float64List out) {
    final rev = u[0] > 0.5;
    final wt = u[17], ws = u[18];
    final grain = u[19] > 0.5;
    final fastUntil = u[29];
    final gm = u[2 + c], toe = u[5 + c], sh = u[8 + c], dmin = u[11 + c], dmax = u[14 + c];
    final rise = wt * _softplus((xv - toe) / wt) - ws * _softplus((xv - sh) / ws);
    out[0] = rev ? math.max(dmax - gm * rise, dmin) : dmin + gm * rise;
    out[1] = 0;
    out[2] = 0;
    if (!grain) return;
    final uu = xv - toe;
    var pf = _sig((uu - 0.1) / 0.25);
    var ps = _sig((uu - fastUntil - 0.6) / 0.35);
    var lift = 1.0;
    if (rev) {
      pf = 1 - pf;
      ps = 1 - ps;
    } else {
      final l = 1 + 2.5 * _sig((0.85 - uu) / 0.22) * _sig((uu - 0.3) / 0.12);
      lift = l * l;
    }
    final gf = pf * (1 - 0.9 * pf) * lift, gs = ps * (1 - 0.9 * ps);
    out[1] = u[20 + c] * math.sqrt(u[23 + c] * gf);
    out[2] = u[20 + c] * math.sqrt(u[26 + c] * gs);
  }

  final _x3 = Float64List(3);

  void _develop(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    final mono = u[1] > 0.5, grain = u[19] > 0.5;
    final nc = mono ? 1 : 3;
    final clump = u[30], invF = u[31], invS = u[32], mottle = u[33], invM = u[37];
    final cn = 1 / math.sqrt(1 + 2 * clump * clump);
    final t3 = _x3;
    const span = _tn + 2;
    var tab = n.table;
    if (tab == null) {
      tab = n.table = Float32List(nc * span * 3);
      for (var c = 0; c < nc; c++) {
        for (var k = 0; k < span; k++) {
          _developAt(u, c, _dLo + k / _dK, t3);
          for (var j = 0; j < 3; j++) {
            tab[(c * 3 + j) * span + k] = t3[j];
          }
        }
      }
    }
    Float32List? mot;
    var mo = 0;
    if (mottle > 0) {
      _in(n, 3, 34, y);
      mot = _b;
      mo = _o;
    }
    // each grain: its field's row, or (a field made from the blurred
    // tile) read from the tile here
    final gf = n.ins[1], gs = n.ins[2];
    final fTile = grain && gf.kind == _K.grain, sTile = grain && gs.kind == _K.grain;
    var nf = _none, ns = _none;
    var fo = 0, so = 0;
    if (grain && !fTile) {
      _row(gf, y);
      nf = _b;
      fo = _o;
    }
    if (grain && !sTile) {
      _row(gs, y);
      ns = _b;
      so = _o;
    }
    _row(n.ins[0], y);
    final xs = _b, xo = _o;
    final ta = _ta, tb = _tb;
    const m = Fe2Noise.tile - 1;
    for (var c = 0; c < nc; c++) {
      var bad = _lerp(tab, c * 3 * span, _dLo, _dK, _tn, xs, xo + c, o, oo + c, w);
      if (grain) {
        bad += _lerp(tab, (c * 3 + 1) * span, _dLo, _dK, _tn, xs, xo + c, ta, 0, w);
        bad += _lerp(tab, (c * 3 + 2) * span, _dLo, _dK, _tn, xs, xo + c, tb, 0, w);
      }
      if (bad > 0) {
        for (var x = 0; x < w * 4; x += 4) {
          final xv = xs[xo + c + x];
          if (xv >= _dLo && xv < _dHi) continue;
          _developAt(u, c, xv, t3);
          o[oo + c + x] = t3[0];
          ta[x] = t3[1];
          tb[x] = t3[2];
        }
      }
      if (grain) {
        final own = mono ? 0 : 1 + c;
        if (fTile) {
          final rho = mono ? 1.0 : gf.u[2];
          _grainTile(
            o,
            oo + c,
            ta,
            gf.table!,
            ((y + gf.u[1].toInt()) & m) * Fe2Noise.tile,
            gf.u[0].toInt(),
            own,
            w,
            math.sqrt(rho) * invF,
            math.sqrt(1 - rho) * invF,
            0,
            1,
          );
        } else {
          _grainRow(o, oo + c, ta, nf, fo + c, w, invF, 0, 1);
        }
        if (sTile) {
          final rho = mono ? 1.0 : gs.u[2];
          _grainTile(
            o,
            oo + c,
            tb,
            gs.table!,
            ((y + gs.u[1].toInt()) & m) * Fe2Noise.tile,
            gs.u[0].toInt(),
            own,
            w,
            math.sqrt(rho) * invS,
            math.sqrt(1 - rho) * invS,
            clump,
            cn,
          );
        } else {
          _grainRow(o, oo + c, tb, ns, so + c, w, invS, clump, cn);
        }
      }
      if (mot != null) _mottleRow(o, oo + c, mot, mo, w, mottle * invM);
    }
    if (mono) _spread(o, oo, w, 0, 0, 0);
  }

  static final _none = Float32List(0);

  /// o[oo + 4x] += g[4x] x the grain at that pixel, read from a blurred
  /// tile (its shared part x ka + this channel's own x kb), clumped.
  @pragma('vm:never-inline')
  static void _grainTile(
    Float32List o,
    int oo,
    Float32List g,
    Float32List tile,
    int row,
    int x0,
    int own,
    int w,
    double ka,
    double kb,
    double clump,
    double cn,
  ) {
    const m = Fe2Noise.tile - 1;
    for (var x = 0; x < w; x++) {
      final tp = (row + ((x + x0) & m)) * 4;
      var z = ka * tile[tp] + kb * tile[tp + own];
      z = (z + clump * (z * z - 1)) * cn;
      o[oo + x * 4] += g[x * 4] * z;
    }
  }

  /// The same from a grain field's row.
  @pragma('vm:never-inline')
  static void _grainRow(
    Float32List o,
    int oo,
    Float32List g,
    Float32List zr,
    int zo,
    int w,
    double k,
    double clump,
    double cn,
  ) {
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      var z = zr[zo + x] * k;
      z = (z + clump * (z * z - 1)) * cn;
      o[oo + x] += g[x] * z;
    }
  }

  @pragma('vm:never-inline')
  static void _mottleRow(Float32List o, int oo, Float32List mot, int mo, int w, double k) {
    final end = w * 4;
    for (var x = 0; x < end; x += 4) {
      o[oo + x] += mot[mo + x] * k;
    }
  }

  /// view: a negative's print curve per channel, over the film's density.
  static const _vLo = -1.0, _vHi = 5.0, _vK = _tn / (_vHi - _vLo);

  static double _printAt(Float64List u, int c, double d) {
    final wt = u[15], ws = u[16];
    final xp = -(d - u[3 + c]) - u[9 + c];
    return u[6 + c] * (wt * _softplus(xp / wt) - ws * _softplus((xp - u[12 + c]) / ws));
  }

  void _view(_N n, int y, Float32List o, int oo) {
    final u = n.u;
    final adj = u[0], neg = u[1] > 0.5, mono = u[2] > 0.5;
    final nc = mono ? 1 : 3;
    const span = _tn + 2;
    var tab = n.table;
    if (neg && tab == null) {
      tab = n.table = Float32List(nc * span);
      for (var c = 0; c < nc; c++) {
        for (var k = 0; k < span; k++) {
          tab[c * span + k] = _printAt(u, c, _vLo + k / _vK);
        }
      }
    }
    final same = identical(n.ins[0], n.ins[1]);
    Float32List? db;
    var bo = 0;
    if (!same && adj != 0) {
      _row(n.ins[1], y);
      db = _b;
      bo = _o;
    }
    _row(n.ins[0], y);
    final dn = _b, no = _o;
    final ta = _ta;
    // each channel's printed (or viewed) density into the row, then the dyes
    for (var c = 0; c < nc; c++) {
      var src = dn, so = no + c;
      if (db != null) {
        _mixTo(dn, no + c, db, bo + c, adj, ta, 0, w);
        src = ta;
        so = 0;
      }
      if (!neg) {
        _addTo(src, so, -(u[17 + c] + u[20]), o, oo + c, w);
      } else if (_lerp(tab!, c * span, _vLo, _vK, _tn, src, so, o, oo + c, w) > 0) {
        for (var x = 0; x < w * 4; x += 4) {
          final d = src[so + x];
          if (!(d >= _vLo && d < _vHi)) o[oo + c + x] = _printAt(u, c, d);
        }
      }
    }
    if (mono) {
      _spread(o, oo, w, u[30], u[31], u[32]);
    } else {
      _dyes(o, oo, w, u);
    }
  }

  @pragma('vm:never-inline')
  static void _dyes(Float32List o, int oo, int w, Float64List u) {
    final m0 = u[21],
        m1 = u[22],
        m2 = u[23],
        m3 = u[24],
        m4 = u[25],
        m5 = u[26],
        m6 = u[27],
        m7 = u[28],
        m8 = u[29];
    final a0 = u[30], a1 = u[31], a2 = u[32];
    for (var q = oo; q < oo + w * 4; q += 4) {
      final v0 = o[q], v1 = o[q + 1], v2 = o[q + 2];
      o[q] = m0 * v0 + m1 * v1 + m2 * v2 + a0;
      o[q + 1] = m3 * v0 + m4 * v1 + m5 * v2 + a1;
      o[q + 2] = m6 * v0 + m7 * v1 + m8 * v2 + a2;
    }
  }

  /// scan: per channel, the scanner's light over the print's density (as
  /// sRGB x 255; with toning, linear before the clamp).
  static const _sn = _tn * 2, _sLo = -1.0, _sHi = 5.0, _sK = _sn / (_sHi - _sLo);

  static double _scanAt(Float64List u, int c, double d) {
    final lb = u[1 + c], gain = u[4], sb = u[5];
    final l = math.exp(-d * math.ln10);
    return sb + (1 - sb) * (math.max((l - lb) / (1 - lb), 0.0) * gain);
  }

  /// The last pass, straight to bytes.
  void _scan(_N n, int y, Uint8List out, int at) {
    final u = n.u;
    final sharpen = u[0], tone = u[6] > 0.5;
    final ox = u[13].toInt(), oy = u[14].toInt();
    const span = _sn + 2;
    var tab = n.table;
    if (tab == null) {
      tab = n.table = Float32List(3 * span);
      for (var c = 0; c < 3; c++) {
        for (var k = 0; k < span; k++) {
          final lin = _scanAt(u, c, _sLo + k / _sK);
          tab[c * span + k] = tone ? lin : _encode(lin);
        }
      }
    }
    final same = identical(n.ins[0], n.ins[1]);
    Float32List? v2;
    var o2 = 0;
    if (!same && sharpen != 0) {
      _row(n.ins[1], y);
      v2 = _b;
      o2 = _o;
    }
    _row(n.ins[0], y);
    final v1 = _b, o1 = _o;
    final t = _tile.full!;
    const m = Fe2Noise.tile - 1;
    final trow = ((y + oy) & m) * Fe2Noise.tile;
    final ta = _ta, tb = _tb;
    final rows = tone ? (_tc ??= Float32List(w * 4)) : tb;
    for (var c = 0; c < 3; c++) {
      var src = v1, so = o1 + c;
      if (v2 != null) {
        _mixTo(v1, o1 + c, v2, o2 + c, sharpen, ta, 0, w);
        src = ta;
        so = 0;
      }
      final to = tone ? c : 0;
      if (_lerp(tab, c * span, _sLo, _sK, _sn, src, so, rows, to, w) > 0) {
        for (var x = 0; x < w * 4; x += 4) {
          final d = src[so + x];
          if (d >= _sLo && d < _sHi) continue;
          final l = _scanAt(u, c, d);
          rows[to + x] = tone ? l : _encode(l);
        }
      }
      if (!tone) _dither(tb, t, trow * 4 + c, ox, out, at + c, w);
    }
    if (!tone) return;
    _toneRow(rows, w, u);
    for (var c = 0; c < 3; c++) {
      _addTo(rows, c, 0, tb, 0, w);
      _dither(tb, t, trow * 4 + c, ox, out, at + c, w);
    }
  }

  Float32List? _tc;

  /// out = floor(v + the tile's dither), 0 to 255.
  @pragma('vm:never-inline')
  static void _dither(Float32List v, Float32List t, int trow, int ox, Uint8List out, int at, int w) {
    const m = Fe2Noise.tile - 1;
    for (var x = 0; x < w; x++) {
      final z = t[trow + (((x + ox) & m) << 2)] * 64.0;
      final q = (v[x << 2] + (z - z.floorToDouble())).floorToDouble();
      out[at + x * 3] = q < 0 ? 0 : (q > 255 ? 255 : q.toInt());
    }
  }

  /// Black and white through a toning glass: the scanner's light (linear)
  /// tinted from its shadow colour to its highlight colour, to sRGB x 255.
  @pragma('vm:never-inline')
  static void _toneRow(Float32List v, int w, Float64List u) {
    for (var q = 0; q < w * 4; q += 4) {
      final yy = _r0 * v[q] + _r1 * v[q + 1] + _r2 * v[q + 2];
      final wv = math.sqrt(yy.clamp(0.0, 1.0));
      final c0 = u[7] * (1 - wv) + u[10] * wv,
          c1 = u[8] * (1 - wv) + u[11] * wv,
          c2 = u[9] * (1 - wv) + u[12] * wv;
      final k = yy / (_r0 * c0 + _r1 * c1 + _r2 * c2);
      v[q] = _encode(k * c0);
      v[q + 1] = _encode(k * c1);
      v[q + 2] = _encode(k * c2);
    }
  }
}

/// Bilinear read of a shrunk image (factor f) at full-size pixel centres,
/// along one axis (Fe2CpuDevice._axis).
class _Axis {
  _Axis(int n, int f, int ln)
    : i0 = Int32List(n),
      i1 = Int32List(n),
      f = Float32List(n),
      fx = Float32List(n * 4).buffer.asFloat32x4List() {
    for (var x = 0; x < n; x++) {
      final u = ((x + 0.5) / f - 0.5).clamp(0.0, (ln - 1).toDouble());
      final x0 = ln > 1 ? math.min(u.floor(), ln - 2) : 0;
      i0[x] = x0;
      i1[x] = math.min(x0 + 1, ln - 1);
      this.f[x] = u - x0;
      fx[x] = Float32x4.splat(u - x0);
    }
  }

  final Int32List i0, i1;
  final Float32List f;
  final Float32x4List fx;
}
