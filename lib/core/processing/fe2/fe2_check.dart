import 'dart:math' as math;
import 'dart:typed_data';

/// The per-shot check of a full render against the metering copy's own
/// picture (Fe2Cpu.measure: the same chain on the CPU, without grain, at
/// about the pack's proxy size). Both are shrunk to blocks big enough to
/// average the grain away; a GPU that drew garbage, black, a wrong channel
/// or half a frame is far off in some block.
class Fe2Check {
  const Fe2Check._();

  /// Proxy pixels per block side.
  static const block = 8;

  /// Largest mean and single-block difference (8-bit levels, per channel)
  /// a good render shows; the lab's fixtures stay well under (fe2_check_test).
  static const meanLimit = 6.0, worstLimit = 34.0;

  /// The mean and worst block difference of [full] (RGB or RGBA, [channels]
  /// bytes a pixel, [width] x [height]) from [proxy] (RGB, [lw] x [lh],
  /// made from the full frame shrunk by [f], edges clamped).
  static (double, double) compare(
    Uint8List full,
    int channels,
    int width,
    int height,
    Uint8List proxy,
    int lw,
    int lh,
    int f,
  ) {
    final bw = (lw + block - 1) ~/ block, bh = (lh + block - 1) ~/ block;
    final a = Float64List(bw * bh * 3), b = Float64List(bw * bh * 3);
    final n = Int32List(bw * bh), m = Int32List(bw * bh);
    for (var y = 0; y < lh; y++) {
      for (var x = 0; x < lw; x++) {
        final k = (y ~/ block) * bw + x ~/ block;
        final q = (y * lw + x) * 3;
        b[k * 3] += proxy[q];
        b[k * 3 + 1] += proxy[q + 1];
        b[k * 3 + 2] += proxy[q + 2];
        m[k]++;
      }
    }
    // the full frame, pixel by pixel into the block its proxy pixel is in
    for (var y = 0; y < height; y++) {
      final by = math.min(y ~/ f, lh - 1) ~/ block;
      for (var x = 0; x < width; x++) {
        final k = by * bw + math.min(x ~/ f, lw - 1) ~/ block;
        final p = (y * width + x) * channels;
        a[k * 3] += full[p];
        a[k * 3 + 1] += full[p + 1];
        a[k * 3 + 2] += full[p + 2];
        n[k]++;
      }
    }
    var sum = 0.0, worst = 0.0;
    var count = 0;
    for (var k = 0; k < bw * bh; k++) {
      if (n[k] == 0 || m[k] == 0) continue;
      for (var c = 0; c < 3; c++) {
        final d = (a[k * 3 + c] / n[k] - b[k * 3 + c] / m[k]).abs();
        sum += d;
        if (d > worst) worst = d;
        count++;
      }
    }
    return (count == 0 ? double.infinity : sum / count, worst);
  }

  /// Null if the render passes, else why not.
  static String? verdict(double mean, double worst) {
    if (!(mean <= meanLimit)) return 'off the meter copy by ${mean.toStringAsFixed(1)} levels on average';
    if (!(worst <= worstLimit)) return 'one part off the meter copy by ${worst.toStringAsFixed(0)} levels';
    return null;
  }
}
