import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:darkroom/core/processing/fe2/fe2_device.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:flutter_test/flutter_test.dart';

/// Film Engine 2's contracts: each pass's shader and its Dart twin read
/// the same uniforms; the stock pack was baked from the lab as it is now.
void main() {
  const sizes = {'float': 1, 'vec2': 2, 'vec3': 3, 'vec4': 4};

  for (final k in Fe2Kernel.values) {
    test('shader ${k.name}: uniforms in step with Fe2Kernel, all used, no y-flip', () {
      final src = File(k.asset).readAsStringSync();
      final decl = RegExp(r'^uniform (\w+) (\w+);', multiLine: true).allMatches(src).toList();
      var floats = 0, samplers = 0;
      final body = src.substring(src.indexOf('out vec4 fragColor;'));
      for (final m in decl) {
        final type = m.group(1)!, name = m.group(2)!;
        if (type == 'sampler2D') {
          samplers++;
        } else {
          expect(sizes.containsKey(type), isTrue, reason: '$name: $type');
          floats += sizes[type]!;
        }
        // The compiler drops an unused uniform and the rest shift.
        expect(RegExp('\\b$name\\b').hasMatch(body), isTrue, reason: '$name is never used');
      }
      expect(decl.first.group(2), 'uSize');
      expect(floats, k.floats, reason: 'float uniforms');
      expect(samplers, k.samplers, reason: 'samplers');
      expect(src, isNot(contains('1.0 - uv.y')));
      expect(RegExp(r'uSize\.y\s*-\s*ij\.y').hasMatch(src), isFalse);
    });
  }

  test('pubspec bundles every FE2 shader and the stock pack', () {
    final pub = File('pubspec.yaml').readAsStringSync();
    for (final k in Fe2Kernel.values) {
      expect(pub, contains('- ${k.asset}'));
    }
    expect(pub, contains('- assets/film_engine/'));
  });

  test('stock pack was baked from the lab as it is (python3 tool/film_lab/bake.py)', () {
    final pack = Fe2Pack.parse(File(Fe2Pack.asset).readAsStringSync());
    final src = StringBuffer();
    for (final f in ['engine.py', 'glass.py', 'stocks.py', 'calib.py', 'ops.py']) {
      src.write(File('tool/film_lab/fe2/$f').readAsStringSync());
    }
    final hash = sha256.convert(utf8.encode(src.toString())).toString().substring(0, 16);
    expect(pack.source, hash);
    expect(pack.tile, 1024);
    for (final st in pack.stocks.values) {
      expect(st.glass.keys, unorderedEquals(['honey', 'sunset', 'rose', 'lilac', 'lagoon']));
      expect(st.paperT0.length, st.layers);
    }
  });
}
