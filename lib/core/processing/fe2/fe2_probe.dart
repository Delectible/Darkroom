import 'dart:math' as math;
import 'dart:typed_data';

import 'fe2_cpu.dart';
import 'fe2_cpu_engine.dart';
import 'fe2_device.dart';
import 'fe2_gpu.dart';
import 'fe2_math.dart';
import 'fe2_pack.dart';
import 'fe2_program.dart';

class Fe2ProbeResult {
  const Fe2ProbeResult(this.ok, this.reason, {this.ms = 0, this.worst = 0});

  final bool ok;
  final String reason;

  /// How long the probe took, and the largest difference from the CPU
  /// on the test frame (levels).
  final int ms;
  final int worst;

  Map<String, Object> toJson() => {'ok': ok, 'reason': reason, 'ms': ms, 'worst': worst};
}

/// Can this GPU run Film Engine 2? First: float render targets that keep
/// negatives, values over 1 and tiny steps, read back exactly. Then (with a
/// pack) a small frame of every stock through the whole chain, against the
/// CPU engine. Run once per install and app version (Fe2Engine caches it).
class Fe2Probe {
  const Fe2Probe._();

  static Future<Fe2ProbeResult> run(Fe2GpuDevice dev, {Fe2Pack? pack}) async {
    final t = Stopwatch()..start();
    try {
      // 1. float targets
      const w = 16, h = 8;
      final px = Float32List(w * h * 4);
      for (var i = 0; i < px.length; i++) {
        px[i] = switch (i % 4) {
          0 => -0.5 + i * 1e-5,
          1 => 3.0 + i * 0.25,
          2 => 1e-5 * i,
          _ => 1.0,
        };
      }
      final src = await dev.floats(px, w, h);
      final out = dev.run(Fe2Kernel.blur, [src], Fe2Program.blurUniforms(1, 0, const [0, 0, 0, 0], 0), w, h);
      final back = await Fe2GpuDevice.readFloats(out);
      dev.reset();
      if (back.length != px.length) return Fe2ProbeResult(false, 'read back ${back.length} of ${px.length}');
      for (var i = 0; i < px.length; i++) {
        final d = (back[i] - px[i]).abs();
        if (!(d <= 1e-6 * math.max(1.0, px[i].abs()))) {
          return Fe2ProbeResult(false, 'float target: ${back[i]} for ${px[i]} at $i');
        }
      }
      if (pack == null) return Fe2ProbeResult(true, 'float targets', ms: t.elapsedMilliseconds);

      // 2. a small frame of every stock (with a glass), against the CPU
      var worst = 0;
      const fw = 64, fh = 48;
      final rgb = testFrame(fw, fh);
      var k = 0;
      for (final st in pack.stocks.values) {
        final glass = st.glass.keys.elementAt(k++ % st.glass.length);
        for (final shot in [const Fe2Shot(ev: 12), Fe2Shot(ev: 10, light: 'tungsten', glass: glass)]) {
          final (meter, _, _, _) = Fe2Cpu.measure(pack, st, shot, rgb, fw, fh, proxy: 16, plain: true);
          final want = Fe2Cpu.develop(pack, st, shot, rgb, fw, fh, meter, seed: 7, device: Fe2CpuDevice());
          final frame = Fe2Frame(pack, st, shot, fw, fh);
          final (img, _) = Fe2Program(
            dev,
            frame,
            seed: 7,
            meter: meter,
          ).render(await dev.source(rgb, fw, fh));
          final got = await Fe2GpuDevice.bytes(img);
          dev.reset();
          for (var i = 0; i < got.length; i++) {
            worst = math.max(worst, (got[i] - want[i]).abs());
          }
          if (worst > 3) {
            return Fe2ProbeResult(
              false,
              '${st.id}${shot.glass == null ? '' : '+${shot.glass}'}: off by $worst',
              ms: t.elapsedMilliseconds,
              worst: worst,
            );
          }
        }
      }
      return Fe2ProbeResult(true, 'every stock', ms: t.elapsedMilliseconds, worst: worst);
    } catch (e) {
      dev.reset();
      return Fe2ProbeResult(false, 'error: $e', ms: t.elapsedMilliseconds);
    }
  }

  /// A small test picture: gradients, saturated patches, a clipped spot.
  static Uint8List testFrame(int w, int h) {
    final out = Uint8List(w * h * 3);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 3;
        final u = x / (w - 1), v = y / (h - 1);
        var r = 90 + 120 * u, g = 140 + 60 * v, b = 220 - 150 * v;
        if (y > h * 0.55) {
          r = 60 + 40 * u;
          g = 120 + 30 * math.sin(9 * u);
          b = 40;
        }
        if ((x - w * 0.75) * (x - w * 0.75) + (y - h * 0.25) * (y - h * 0.25) < 25) r = g = b = 255;
        if (x > w * 0.1 && x < w * 0.25 && y > h * 0.6 && y < h * 0.8) (r, g, b) = (200.0, 30.0, 40.0);
        if (x > w * 0.3 && x < w * 0.45 && y > h * 0.6 && y < h * 0.8) (r, g, b) = (230.0, 190.0, 30.0);
        if (x < w * 0.08 && y > h * 0.9) r = g = b = 4;
        out[i] = r.round().clamp(0, 255);
        out[i + 1] = g.round().clamp(0, 255);
        out[i + 2] = b.round().clamp(0, 255);
      }
    }
    return out;
  }
}
