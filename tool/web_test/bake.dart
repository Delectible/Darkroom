// The browser test page's data: one stock from the pack, its viewfinder
// LUT and film.frag's uniforms, as the app makes them.
//   dart run tool/web_test/bake.dart > film.json
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:darkroom/core/processing/crop_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_look.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/film/film_profile.dart';
import 'package:darkroom/core/processing/film/film_uniforms.dart';

void main() {
  // (a free film: nothing Pro on the page)
  const app = 'portra400', id = 'soft400';
  final text = File('assets/film_engine/fe2.json').readAsStringSync();
  final pack = Fe2Pack.parse(text);
  final json = jsonDecode(text) as Map<String, dynamic>;
  final stock = Map<String, dynamic>.of((json['stocks'] as Map<String, dynamic>)[id] as Map<String, dynamic>)
    ..['glass'] = <String, dynamic>{};
  final strip = Fe2Look.strip(pack, id);
  final rgb = Uint8List(strip.length ~/ 4 * 3);
  for (var i = 0, j = 0; i < strip.length; i += 4, j += 3) {
    rgb.setRange(j, j + 3, strip, i);
  }
  print(
    jsonEncode({
      'pack': {
        ...json,
        'stocks': {id: stock},
      },
      'stock': id,
      'lut': base64Encode(rgb),
      'view': FilmUniformLayout.floats(
        FilmProfile.forStock(app)!,
        time: 0,
        crop: const UnitRect(0, 0, 1, 1),
        grain: GrainStrength.normal,
        fps: 24,
        vignette: Fe2Look.vignette(pack.stocks[id]!),
      ),
    }),
  );
}
