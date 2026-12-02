import 'dart:io';

import 'package:darkroom/features/party/application/party_upload_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Party Roll uploads: a big photo goes as a 4K JPEG, a board copy small.
void main() {
  test('a big photo shrinks to 3840 on its long side, a JPEG', () {
    final big = img.Image(width: 6000, height: 4000);
    for (final p in big) {
      p
        ..r = (p.x * 7 + p.y * 3) % 256
        ..g = (p.x ^ p.y) % 256
        ..b = (p.y * 5) % 256;
    }
    final out = PartyUploadFiles.shrink(img.encodeJpg(big, quality: 95), 3840, 85)!;
    final back = img.decodeJpg(out)!;
    expect(back.width, 3840);
    expect(back.height, 2560);
    final sample = Platform.environment['SAMPLE'];
    if (sample != null) {
      final src = File(sample).readAsBytesSync();
      final s = PartyUploadFiles.shrink(src, 3840, 85)!;
      final t = PartyUploadFiles.shrink(src, 480, 78)!;
      // ignore: avoid_print
      print('sample ${src.length >> 10} KB -> ${s.length >> 10} KB, thumb ${t.length >> 10} KB');
    }
  });

  test('a small one keeps its size', () {
    final small = img.Image(width: 400, height: 300);
    final out = PartyUploadFiles.shrink(img.encodeJpg(small), 3840, 85)!;
    expect(img.decodeJpg(out)!.width, 400);
  });

  test('a fat-pixel photo goes at its true size, and comes back the same', () {
    // a 160 x 120 picture of flat colour blocks, blown up 6x as the toy camera saves it
    final small = img.Image(width: 160, height: 120);
    for (var y = 0; y < 120; y++) {
      for (var x = 0; x < 160; x++) {
        small.setPixelRgb(x, y, (x * 7) % 256, (y * 11) % 256, ((x + y) * 5) % 256);
      }
    }
    final saved = img.copyResize(small, width: 960, height: 720, interpolation: img.Interpolation.nearest);
    final sent = PartyUploadFiles.unscale(img.encodeJpg(saved, quality: 100), 6)!;
    final back = img.decodeJpg(sent)!;
    expect((back.width, back.height), (160, 120));
    // 36 times fewer pixels, and the file far smaller than what the camera saved
    expect(sent.length, lessThan(img.encodeJpg(saved, quality: 92).length ~/ 4));
    final grown = img.decodeJpg(PartyUploadFiles.blowUp(sent, 6)!)!;
    expect((grown.width, grown.height), (960, 720));
  });
}
