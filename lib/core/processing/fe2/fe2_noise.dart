import 'dart:math' as math;
import 'dart:typed_data';

/// Film Engine 2's noise: one tile of four independent standard normals per
/// pixel, from an integer hash (lowbias32) and Box-Muller, read with a
/// per-shot offset per field. Bit-identical to the lab (fe2/ops.py), and
/// uploaded as is for the GPU.
class Fe2Noise {
  const Fe2Noise._();

  static const tile = 1024;

  static int hash(int x) {
    x &= 0xffffffff;
    x ^= x >> 16;
    x = (x * 0x7feb352d) & 0xffffffff;
    x ^= x >> 15;
    x = (x * 0x846ca68b) & 0xffffffff;
    x ^= x >> 16;
    return x;
  }

  static Float32List? _tile;

  /// tile x tile x 4 floats (cached per isolate).
  static Float32List tileData() {
    final cached = _tile;
    if (cached != null) return cached;
    const n = tile * tile * 2;
    final out = Float32List(n * 2);
    for (var i = 0; i < n; i++) {
      final a = hash(i * 2) >> 8;
      final b = hash(i * 2 + 1) >> 8;
      final u1 = (a + 0.5) / 16777216.0;
      final u2 = b / 16777216.0;
      final r = math.sqrt(-2.0 * math.log(u1));
      final t = 2 * math.pi * u2;
      out[i * 2] = r * math.cos(t);
      out[i * 2 + 1] = r * math.sin(t);
    }
    return _tile = out;
  }

  /// Where field [k] of shot [seed] starts in the tile (x, y).
  static (int, int) offset(int seed, int k) {
    final h = hash((seed * 4 + k) & 0xffffffff);
    return (h & (tile - 1), (h >> 10) & (tile - 1));
  }
}
