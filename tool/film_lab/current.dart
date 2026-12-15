// Film Lab: renders the owner's samples through the CURRENT film engine, for
// side-by-side comparison with the Film Engine 2 mock-up (see README.md).
//   /tmp/flutter/bin/dart run tool/film_lab/current.dart <outdir> <scenes.json> <photo>...
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:darkroom/core/processing/film/film_profile.dart';
import 'package:darkroom/core/processing/film/film_renderer.dart';

const stocks = {
  'sunny100': 'ektar100',
  'soft400': 'portra400',
  'noir400': 'hp5plus400',
  'instant': 'polaroid600',
  'summer200': 'gold200',
  'neon800t': 'cinestill800t',
  'postcard50': 'velvia50',
  'snapshot27': 'superia400',
};

void main(List<String> args) {
  final out = Directory(args[0])..createSync(recursive: true);
  final scenes = jsonDecode(File(args[1]).readAsStringSync()) as Map<String, dynamic>;
  final only = Platform.environment['STOCKS']?.split(',');
  final short = int.parse(Platform.environment['SHORT'] ?? '2000');
  for (final path in args.skip(2)) {
    final key = path.split('/').last.substring(0, 2);
    final ev = (scenes[key] as Map<String, dynamic>)['ev'] as num;
    var src = img
        .decodeImage(File(path).readAsBytesSync())!
        .convert(format: img.Format.uint8, numChannels: 3);
    final s = short / (src.width < src.height ? src.width : src.height);
    src = img.copyResize(
      src,
      width: (src.width * s).round(),
      height: (src.height * s).round(),
      interpolation: img.Interpolation.cubic,
    );
    for (final e in stocks.entries) {
      if (only != null && !only.contains(e.key)) continue;
      final copy = src.clone();
      final data = copy.toUint8List();
      final sw = Stopwatch()..start();
      FilmRenderer(
        FilmProfile.forStock(e.value)!,
        seed: 42,
        sceneEv: ev.toDouble(),
      ).render(data, copy.width, copy.height, flash: 0);
      final done = img.Image.fromBytes(
        width: copy.width,
        height: copy.height,
        bytes: data.buffer,
        numChannels: 3,
      );
      File('${out.path}/${key}_${e.key}.jpg').writeAsBytesSync(img.encodeJpg(done, quality: 95));
      print('$key ${e.key} ${sw.elapsedMilliseconds}ms');
    }
  }
}
