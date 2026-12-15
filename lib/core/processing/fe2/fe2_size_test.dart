import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../device/gpu_gate.dart';
import 'fe2_check.dart';
import 'fe2_cpu.dart';
import 'fe2_cpu_engine.dart';
import 'fe2_device.dart';
import 'fe2_gpu.dart';
import 'fe2_math.dart';
import 'fe2_pack.dart';
import 'fe2_photo.dart';
import 'fe2_probe.dart';
import 'fe2_program.dart';

/// One frame to try: the test picture at a size, or the last real shot.
class Fe2SizeCase {
  Fe2SizeCase({
    required this.name,
    required this.stock,
    required this.shot,
    required this.seed,
    required this.rgb,
    required this.width,
    required this.height,
    required this.meter,
    required this.proxy,
    required this.lw,
    required this.lh,
    required this.f,
    this.grainScale = 1,
  });

  /// The last Film Engine 2 shot (its front half, as the GPU got it).
  factory Fe2SizeCase.shot(Fe2Prepared p, int seed) => Fe2SizeCase(
    name: 'Last shot',
    stock: p.stock,
    shot: p.shot,
    seed: seed,
    rgb: p.stage.data,
    width: p.stage.width,
    height: p.stage.height,
    meter: p.meter,
    proxy: p.proxy,
    lw: p.lw,
    lh: p.lh,
    f: p.f,
    grainScale: p.grainScale,
  );

  final String name, stock;
  final Fe2Shot shot;
  final int seed, width, height, lw, lh, f;
  final Uint8List rgb, proxy;
  final Fe2Meter meter;
  final double grainScale;

  Fe2Frame frame(Fe2Pack pack) =>
      Fe2Frame(pack, pack.stocks[stock]!, shot, width, height, grainScale: grainScale);
}

/// Debug > Film Engine 2 > GPU Size Test: where on this phone the GPU stops
/// matching the CPU. First a plain float copy and the test picture at
/// growing sizes against the CPU meter copy, then the last real shot (if
/// any); then, for the first size that fails and for the last shot if it
/// fails, every pass's average colour (whole frame and its four quarters)
/// on the GPU against the CPU, naming the first pass that goes wrong.
class Fe2SizeTest {
  const Fe2SizeTest._();

  static const sizes = [
    (96, 128),
    (300, 400),
    (600, 800),
    (1000, 1500),
    (1500, 2250),
    (2000, 3000),
    (3000, 2000),
  ];
  static const _stock = 'sunny100';
  static const _shot = Fe2Shot(ev: 9, light: 'mixed');
  static const _seed = 7;

  /// [only] and [passes] for tests: other sizes, and the pass check at
  /// the last size even if it matches. [last]: the last real shot.
  static Future<String> run(
    String packJson,
    void Function(String) progress, {
    List<(int, int)> only = sizes,
    bool passes = false,
    Fe2SizeCase? last,
  }) async {
    final pack = Fe2Pack.parse(packJson);
    final lines = <String>[
      'GPU Size Test ($_stock, ${_shot.light})',
      if (last != null) 'Last shot: ${last.width}x${last.height}, ${last.stock}, ${last.shot.light}',
    ];
    void say(String s) {
      lines.add(s);
      progress(lines.join('\n'));
    }

    final dev = await Fe2GpuDevice.create()
      ..away = (() => !GpuGate.inFront);
    final bad = <Fe2SizeCase>[];
    try {
      for (final (w, h) in only) {
        say('${w}x$h float copy: ${await _copy(dev, w, h)}');
        final c = await _measureApart(packJson, w, h);
        final ok = await _check(dev, pack, c, say);
        if ((!ok || (passes && (w, h) == only.last)) && bad.isEmpty) bad.add(c);
      }
      if (bad.isEmpty) say('Every size matches.');
      if (last != null) {
        say('${last.width}x${last.height} float copy: ${await _copy(dev, last.width, last.height)}');
        if (!await _check(dev, pack, last, say) || passes) bad.add(last);
      }
      for (final c in bad) {
        await _passes(dev, pack, packJson, c, say);
      }
    } catch (e) {
      say('Stopped: $e');
    } finally {
      dev.dispose();
    }
    return lines.join('\n');
  }

  /// [c] on the GPU against its meter copy; true if it matches.
  static Future<bool> _check(Fe2GpuDevice dev, Fe2Pack pack, Fe2SizeCase c, void Function(String) say) async {
    final t = Stopwatch()..start();
    final (out, _) = Fe2Program(
      dev,
      c.frame(pack),
      seed: c.seed,
      meter: c.meter,
    ).render(await dev.source(c.rgb, c.width, c.height));
    final px = await Fe2GpuDevice.rgba(out);
    final ms = t.elapsedMilliseconds, mb = dev.peakBytes >> 20;
    dev.reset();
    dev.peakBytes = 0;
    final (mean, worst) = Fe2Check.compare(px, 4, c.width, c.height, c.proxy, c.lw, c.lh, c.f);
    final ok = Fe2Check.verdict(mean, worst) == null;
    say(
      '${c.name}: ${ok ? 'ok' : 'WRONG'} ${mean.toStringAsFixed(1)}/${worst.toStringAsFixed(0)}, '
      'GPU ${_avg(px, 4)} vs ${_avg(c.proxy, 3)}, $ms ms, $mb MB',
    );
    return ok;
  }

  /// Every pass of [c], GPU against CPU.
  static Future<void> _passes(
    Fe2GpuDevice dev,
    Fe2Pack pack,
    String packJson,
    Fe2SizeCase c,
    void Function(String) say,
  ) async {
    final w = c.width, h = c.height;
    // the same with nothing freed until the end (if it fits): does an
    // image freed early go wrong?
    if (w * h * 16 * 60 < (1600 << 20)) {
      final rec = _Rec(dev, 0, 1 << 30);
      final (out, _) = Fe2Program(
        rec,
        c.frame(pack),
        seed: c.seed,
        meter: c.meter,
      ).render(await dev.source(c.rgb, w, h));
      final px = await Fe2GpuDevice.rgba(out);
      dev.reset();
      final (mean, worst) = Fe2Check.compare(px, 4, w, h, c.proxy, c.lw, c.lh, c.f);
      say('${c.name}, nothing freed early: ${mean.toStringAsFixed(1)}/${worst.toStringAsFixed(0)}');
    }
    say('\nPasses of ${c.name} (CPU takes a while)...');
    final cpu = await _cpuPassesApart(packJson, c);
    final frame = c.frame(pack);
    final gpu = List<List<double>?>.filled(cpu.length, null);
    const window = 8;
    for (var a = 0; a < cpu.length; a += window) {
      final rec = _Rec(dev, a, a + window);
      Fe2Program(rec, frame, seed: c.seed, meter: c.meter).render(await dev.source(c.rgb, w, h));
      for (final (i, img) in rec.kept) {
        // (through peek: a readback divides colour by alpha)
        final iw = img.width, ih = img.height;
        final d = await Fe2GpuDevice.readFloats(dev.run(Fe2Kernel.peek, [img], [0], iw, ih));
        final al = await Fe2GpuDevice.readFloats(dev.run(Fe2Kernel.peek, [img], [1], iw, ih));
        for (var q = 3; q < d.length; q += 4) {
          d[q] = al[q - 3];
        }
        gpu[i] = _stats(d, iw, ih);
      }
      dev.reset();
    }
    var first = -1;
    for (var i = 0; i < cpu.length; i++) {
      final (k, cs) = cpu[i];
      final g = gpu[i];
      if (g == null) {
        say('$i ${k.name}: not read');
        continue;
      }
      var off = 0.0;
      // (alpha only where the GPU pass keeps data there: rgb-only passes
      // write 1 on the GPU and leave the CPU's as it was)
      final alpha = (g[3] - 1).abs() > 1e-4;
      for (var j = 0; j < cs.length; j++) {
        if (j % 4 == 3 && !alpha) continue;
        off = math.max(off, (g[j] - cs[j]).abs() / math.max(cs[j].abs(), 0.02));
      }
      final wrong = off > 0.05;
      if (wrong && first < 0) first = i;
      say(
        '$i ${k.name}: ${(off * 100).toStringAsFixed(1)}%'
        '${wrong ? '  GPU ${_fmt(g.sublist(0, 4))} CPU ${_fmt(cs.sublist(0, 4))}' : ''}',
      );
    }
    say(first < 0 ? 'No pass off by over 5%.' : 'First pass off: $first ${cpu[first].$1.name}');
  }

  static Fe2SizeCase _measure(String packJson, int w, int h) {
    final pack = Fe2Pack.parse(packJson);
    final rgb = Fe2Probe.testFrame(w, h);
    final (meter, proxy, lw, lh) = Fe2Cpu.measure(pack, pack.stocks[_stock]!, _shot, rgb, w, h);
    return Fe2SizeCase(
      name: '${w}x$h',
      stock: _stock,
      shot: _shot,
      seed: _seed,
      rgb: rgb,
      width: w,
      height: h,
      meter: meter,
      proxy: proxy,
      lw: lw,
      lh: lh,
      f: Fe2Cpu.factor(pack, w, h),
    );
  }

  static List<(Fe2Kernel, List<double>)> _cpuPasses(String packJson, Fe2SizeCase c) {
    final pack = Fe2Pack.parse(packJson);
    final cpu = Fe2CpuDevice();
    final rec = _CpuStats(cpu);
    Fe2Program(rec, c.frame(pack), seed: c.seed, meter: c.meter).render(cpu.source(c.rgb, c.width, c.height));
    return rec.out;
  }

  /// Average RGBA (whole frame, then each quarter) of RGBA floats.
  static List<double> _stats(Float32List d, int w, int h) {
    final s = List<double>.filled(20, 0);
    final n = List<int>.filled(5, 0);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final p = (y * w + x) * 4;
        final q = 1 + (y * 2 ~/ h) * 2 + (x * 2 ~/ w);
        for (final k in [0, q]) {
          for (var c = 0; c < 4; c++) {
            s[k * 4 + c] += d[p + c];
          }
          n[k]++;
        }
      }
    }
    return [for (var i = 0; i < 20; i++) s[i] / math.max(1, n[i ~/ 4])];
  }

  /// A float image of [w] x [h] through one pass (peek) and back: does a
  /// float target of this size hold its numbers at all?
  static Future<String> _copy(Fe2GpuDevice dev, int w, int h) async {
    final n = w * h;
    final src = Float32List(n * 4);
    for (var i = 0; i < n; i++) {
      final x = i % w, y = i ~/ w;
      src[i * 4] = x / w;
      src[i * 4 + 1] = y / h;
      src[i * 4 + 2] = ((x * 7 + y * 13) % 997) / 996 * 4; // (above 1 too)
      src[i * 4 + 3] = 1;
    }
    try {
      final img = await dev.floats(src, w, h);
      final back = await Fe2GpuDevice.readFloats(dev.run(Fe2Kernel.peek, [img], [0], w, h));
      var worst = 0.0, sum = 0.0, bad = 0;
      for (var i = 0; i < n; i++) {
        for (var c = 0; c < 3; c++) {
          final e = (back[i * 4 + c] - src[i * 4 + c]).abs();
          sum += e;
          if (e > worst) worst = e;
          if (e > 1e-3) bad++;
        }
      }
      return '${bad == 0 ? 'ok' : 'WRONG'} worst ${worst.toStringAsFixed(4)}, '
          'mean ${(sum / (n * 3)).toStringAsFixed(5)}, ${(bad * 100 / (n * 3)).toStringAsFixed(1)}% off';
    } catch (e) {
      return 'failed: $e';
    } finally {
      dev.reset();
    }
  }

  static String _avg(Uint8List px, int ch) {
    final s = [0.0, 0.0, 0.0];
    final n = px.length ~/ ch;
    for (var i = 0; i < px.length; i += ch) {
      for (var c = 0; c < 3; c++) {
        s[c] += px[i + c];
      }
    }
    return s.map((v) => (v / n).round()).join('/');
  }

  static String _fmt(List<double> v) => v.map((x) => x.toStringAsPrecision(3)).join('/');
}

// (Isolate.run closures made here, away from run(): a closure there would
// carry run's whole context, the Debug window's callback included, which
// can't be sent to an isolate)
Future<Fe2SizeCase> _measureApart(String packJson, int w, int h) =>
    Isolate.run(() => Fe2SizeTest._measure(packJson, w, h));

Future<List<(Fe2Kernel, List<double>)>> _cpuPassesApart(String packJson, Fe2SizeCase c) =>
    Isolate.run(() => Fe2SizeTest._cpuPasses(packJson, c));

/// Keeps passes [from] to [to] alive (for reading back) and records them.
class _Rec implements Fe2Device {
  _Rec(this.inner, this.from, this.to);

  final Fe2GpuDevice inner;
  final int from, to;
  final kept = <(int, Fe2Image)>[];
  final _keep = <Fe2Image>{};
  int _i = 0;

  @override
  Fe2Image get tile => inner.tile;

  @override
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    final o = inner.run(kernel, inputs, uniforms, width, height);
    if (_i >= from && _i < to) {
      kept.add((_i, o));
      _keep.add(o);
    }
    _i++;
    return o;
  }

  @override
  void free(Fe2Image image) {
    if (!_keep.contains(image)) inner.free(image);
  }
}

/// The CPU passes' averages (Fe2SizeTest._stats).
class _CpuStats implements Fe2Device {
  _CpuStats(this.inner);

  final Fe2CpuDevice inner;
  final out = <(Fe2Kernel, List<double>)>[];

  @override
  Fe2Image get tile => inner.tile;

  @override
  Fe2Image run(Fe2Kernel kernel, List<Fe2Image> inputs, List<double> uniforms, int width, int height) {
    final o = inner.run(kernel, inputs, uniforms, width, height) as Fe2CpuImage;
    out.add((kernel, Fe2SizeTest._stats(o.data, o.width, o.height)));
    return o;
  }

  @override
  void free(Fe2Image image) => inner.free(image);
}
