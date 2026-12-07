import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:darkroom/core/processing/filter_glass.dart';
import 'package:darkroom/features/cameras/domain/camera_spec.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// The Colour filter in the viewfinder (shaders/lens.frag, the real shader)
/// against the photo's (FilterGlass.apply): the same glass, middle, corners
/// and glow. `SHOTS=dir` saves viewfinder | photo pairs.
void main() {
  final shots = Platform.environment['SHOTS'];

  testWidgets('the viewfinder\'s colour filter matches the photo\'s', (tester) async {
    await tester.runAsync(() async {
      final base = img.decodeJpg(File('assets/samples/sunset.jpg').readAsBytesSync())!;
      final scene = img.copyResize(base, width: 360).convert(format: img.Format.uint8, numChannels: 3);
      final w = scene.width, h = scene.height;
      final rgba = scene.convert(numChannels: 4).getBytes(order: img.ChannelOrder.rgba);
      final buffer = await ui.ImmutableBuffer.fromUint8List(Uint8List.fromList(rgba));
      final desc = ui.ImageDescriptor.raw(buffer, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
      final picture = (await (await desc.instantiateCodec()).getNextFrame()).image;
      final program = await ui.FragmentProgram.fromAsset('shaders/lens.frag');

      for (final g in FilterGlass.values) {
        final shader = program.fragmentShader()
          ..setFloat(0, w.toDouble())
          ..setFloat(1, h.toDouble())
          ..setFloat(2, LensKind.colorFilter.index.toDouble())
          ..setFloat(3, 0)
          ..setFloat(4, 0)
          ..setFloat(5, 1)
          ..setFloat(6, 1)
          ..setImageSampler(0, picture);
        final u = g.uniforms;
        for (var i = 0; i < u.length; i++) {
          shader.setFloat(7 + i, u[i]);
        }
        final rec = ui.PictureRecorder();
        ui.Canvas(rec)
            .drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..shader = shader);
        final out = await rec.endRecording().toImage(w, h);
        final finder = (await out.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();

        final photo = Uint8List.fromList(scene.getBytes(order: img.ChannelOrder.rgb));
        g.apply(photo, w, h);

        var sum = 0.0;
        for (var p = 0; p < w * h; p++) {
          for (var c = 0; c < 3; c++) {
            sum += (finder[p * 4 + c] - photo[p * 3 + c]).abs();
          }
        }
        // (the glow's taps against a true blur, and tables against the sums:
        // a level or two)
        expect(sum / (w * h * 3), lessThan(3), reason: g.name);

        if (shots != null) {
          final pair = img.Image(width: w * 2, height: h, numChannels: 3);
          img.compositeImage(
            pair,
            img.Image.fromBytes(
              width: w,
              height: h,
              bytes: finder.buffer,
              numChannels: 4,
              order: img.ChannelOrder.rgba,
            ),
          );
          img.compositeImage(
            pair,
            img.Image.fromBytes(width: w, height: h, bytes: photo.buffer, numChannels: 3),
            dstX: w,
          );
          File('$shots/glass_${g.name}.png').writeAsBytesSync(img.encodePng(pair));
        }
        shader.dispose();
      }
    });
  });
}
