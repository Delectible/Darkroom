import 'dart:math' as math;
import 'dart:typed_data';

import 'fe2_cpu.dart';
import 'fe2_fast.dart';
import 'fe2_math.dart';
import 'fe2_pack.dart';
import 'fe2_program.dart';

/// Film Engine 2 on the CPU, start to finish (isolate-safe): the metering
/// copy for every frame, and the whole frame when the GPU can't.
class Fe2Cpu {
  const Fe2Cpu._();

  /// How much [measure] shrinks a [width] x [height] frame.
  static int factor(Fe2Pack pack, int width, int height, {int? proxy}) =>
      math.max(1, math.min(width, height) ~/ (proxy ?? pack.proxy));

  /// The whole-frame numbers, from the chain on a copy of [rgb] (8-bit sRGB,
  /// already at the scan size) shrunk by a whole factor to about the pack's
  /// proxy size. Also returns that copy's picture (8-bit RGB) for checking
  /// the full render against.
  static (Fe2Meter, Uint8List, int, int) measure(
    Fe2Pack pack,
    Fe2Stock stock,
    Fe2Shot shot,
    Uint8List rgb,
    int width,
    int height, {
    int? proxy,
    bool plain = false,
  }) {
    final f = factor(pack, width, height, proxy: proxy);
    final lw = (width + f - 1) ~/ f, lh = (height + f - 1) ~/ f;
    final lut = Float64List(256);
    for (var i = 0; i < 256; i++) {
      final v = i / 255;
      lut[i] = v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }
    final small = Float32List(lw * lh * 4);
    final inv = 1 / (f * f);
    for (var y = 0; y < lh; y++) {
      for (var x = 0; x < lw; x++) {
        var r = 0.0, g = 0.0, b = 0.0;
        for (var j = 0; j < f; j++) {
          final row = (y * f + j < height ? y * f + j : height - 1) * width;
          for (var i = 0; i < f; i++) {
            final p = (row + (x * f + i < width ? x * f + i : width - 1)) * 3;
            r += lut[rgb[p]];
            g += lut[rgb[p + 1]];
            b += lut[rgb[p + 2]];
          }
        }
        final q = (y * lw + x) * 4;
        small[q] = r * inv;
        small[q + 1] = g * inv;
        small[q + 2] = b * inv;
      }
    }
    final frame = Fe2Frame(pack, stock, shot, lw, lh);
    if (!plain) {
      final fast = Fe2Fast(lw, lh, metering: true);
      final prog = Fe2Program(fast, frame, seed: 0, measure: fast, grain: false);
      final (out, meter) = prog.render(fast.linear(small), linear: true);
      return (meter, fast.bytes(out), lw, lh);
    }
    final dev = Fe2CpuDevice();
    final prog = Fe2Program(dev, frame, seed: 0, measure: dev, grain: false);
    final (out, meter) = prog.render(dev.linear(small, lw, lh), linear: true);
    return (meter, dev.bytes(out), lw, lh);
  }

  /// The whole frame on the CPU: 8-bit RGB out, the same size. The fast
  /// way (Fe2Fast) unless a [device] asks for the plain passes.
  static Uint8List develop(
    Fe2Pack pack,
    Fe2Stock stock,
    Fe2Shot shot,
    Uint8List rgb,
    int width,
    int height,
    Fe2Meter meter, {
    required int seed,
    double grainScale = 1,
    Fe2CpuDevice? device,
    double rest = 0,
    bool coarse = true,
    void Function(int peakBytes)? peak,
    Map<String, int>? profile,
  }) {
    final frame = Fe2Frame(pack, stock, shot, width, height, grainScale: grainScale);
    if (device == null) {
      final fast = Fe2Fast(width, height, rest: rest, coarse: coarse)..profile = profile;
      final (out, _) = Fe2Program(fast, frame, seed: seed, meter: meter).render(fast.source(rgb));
      final res = fast.bytes(out);
      peak?.call(fast.peakBytes);
      return res;
    }
    final (out, _) = Fe2Program(
      device,
      frame,
      seed: seed,
      meter: meter,
    ).render(device.source(rgb, width, height));
    return device.bytes(out);
  }

  /// [develop] the fast way with the back of the chain in [bands] strips,
  /// each in its own isolate (Fe2Fast.bytesBanded).
  static Future<Uint8List> developBanded(
    Fe2Pack pack,
    Fe2Stock stock,
    Fe2Shot shot,
    Uint8List rgb,
    int width,
    int height,
    Fe2Meter meter, {
    required int seed,
    required int bands,
    double grainScale = 1,
    double rest = 0,
    void Function(int peakBytes)? peak,
  }) async {
    final frame = Fe2Frame(pack, stock, shot, width, height, grainScale: grainScale);
    final fast = Fe2Fast(width, height, rest: rest);
    final (out, _) = Fe2Program(fast, frame, seed: seed, meter: meter).render(fast.source(rgb));
    final res = await fast.bytesBanded(out, bands);
    peak?.call(fast.peakBytes);
    return res;
  }
}
