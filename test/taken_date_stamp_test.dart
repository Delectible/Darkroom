import 'package:darkroom/core/processing/taken_date.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('the date stamp mark survives a JPEG round trip', () {
    for (final on in [true, false]) {
      final image = img.Image(width: 8, height: 8);
      image.exif = img.ExifData();
      TakenDate.stamp(image.exif, DateTime(2026, 12, 2, 9));
      TakenDate.markStamped(image.exif, on);
      final back = img.decodeJpg(img.encodeJpg(image))!;
      expect(TakenDate.stamped(back.exif), on);
    }
    final plain = img.decodeJpg(img.encodeJpg(img.Image(width: 8, height: 8)))!;
    expect(TakenDate.stamped(plain.exif), isNull);
  });
}
