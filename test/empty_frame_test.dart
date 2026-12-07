import 'package:darkroom/core/processing/empty_frame.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

img.Image _viaJpeg(img.Image i) => img.decodeJpg(img.encodeJpg(i, quality: 90))!;

void main() {
  test('an empty camera buffer (flat green) is caught', () {
    final empty = img.Image(width: 400, height: 300)..clear(img.ColorRgb8(0, 135, 0));
    // with the thin line of real data seen in the green Golden 200 shot
    img.drawLine(empty, x1: 30, y1: 120, x2: 200, y2: 120, color: img.ColorRgb8(90, 90, 90));
    expect(EmptyFrame.isEmpty(_viaJpeg(empty)), isTrue);
  });

  test('real scenes are not', () {
    final black = img.Image(width: 400, height: 300);
    final grass = img.Image(width: 400, height: 300);
    for (final p in grass) {
      p
        ..r = 40 + p.x % 30
        ..g = 110 + p.y % 50
        ..b = 30;
    }
    final half = img.Image(width: 400, height: 300)..clear(img.ColorRgb8(0, 135, 0));
    img.fillRect(half, x1: 0, y1: 0, x2: 399, y2: 60, color: img.ColorRgb8(200, 180, 150));
    for (final i in [black, grass, half]) {
      expect(EmptyFrame.isEmpty(_viaJpeg(i)), isFalse);
    }
  });

  test('recognised from its text after an isolate', () {
    expect(EmptyFrame.matches(const EmptyFrame().toString()), isTrue);
    expect(EmptyFrame.matches('Capture could not be decoded'), isFalse);
  });
}
