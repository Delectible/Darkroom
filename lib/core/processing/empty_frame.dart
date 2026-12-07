import 'package:image/image.dart' as img;

/// A capture the phone's camera handed over empty: a buffer of zeros turns
/// into flat green (Y = U = V = 0 is RGB 0, 135, 0) once it is a JPEG. Seen
/// once on the Pixel 9 Pro among good shots; developed, it printed as a green
/// frame with grain on it. The darkroom refuses it instead.
class EmptyFrame implements Exception {
  const EmptyFrame();

  /// Starts the error text, so it is recognised after crossing an isolate.
  static const tag = 'Empty frame from the camera';

  /// True when nearly all of [image] is that flat green (a 48 x 48 grid of
  /// samples). A real scene is never green with no red and no blue at all.
  static bool isEmpty(img.Image image) {
    const n = 48;
    var green = 0;
    for (var j = 0; j < n; j++) {
      final y = ((j + 0.5) * image.height / n).floor();
      for (var i = 0; i < n; i++) {
        final p = image.getPixel(((i + 0.5) * image.width / n).floor(), y);
        final r = p.rNormalized * 255, g = p.gNormalized * 255, b = p.bNormalized * 255;
        if (r <= 24 && b <= 24 && g >= 115 && g <= 155) green++;
      }
    }
    return green >= n * n * 0.9;
  }

  /// Whether [error] (maybe re-thrown from another isolate) is this one.
  static bool matches(Object error) => error.toString().startsWith(tag);

  @override
  String toString() => tag;
}
