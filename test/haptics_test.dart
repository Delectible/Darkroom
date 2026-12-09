import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/device/haptics.dart';
import 'package:darkroom/features/sd_card/presentation/win98/haptics_lab.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The haptic moments file and Debug > Haptics Lab (SHOTS=dir saves it).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every moment in the app\'s file reads cleanly', () {
    final m = HapticMoments.parse(File(HapticMoments.asset).readAsStringSync());
    expect(m.problems, isEmpty);
    expect(m.all.length, greaterThan(25));
    for (final x in m.all) {
      expect(x.beats, isNotEmpty, reason: x.name);
      expect(x.about, isNotEmpty, reason: x.name);
      expect(['light', 'medium', 'heavy', 'selection', 'none'], contains(x.preset), reason: x.name);
      expect(x.android, isNotEmpty, reason: x.name);
      for (final p in x.android) {
        expect(HapticPrimitive.names, contains(p.name));
      }
      expect(x.length, lessThan(2000), reason: x.name);
    }
    for (final name in ['shutter.slr', 'advance.stop', 'dial.end', 'dial.filter', 'board.pin']) {
      expect(m[name], isNotNull, reason: name);
    }
  });

  test('Android primitives from the beats', () {
    final m = HapticMoments.parse(
      jsonEncode({
        'moments': {
          'x': {
            'beats': [
              {'t': 0, 'tap': 1, 'sharp': 0.9},
              {'t': 10, 'tap': 0.5, 'sharp': 0.5},
              {'t': 20, 'tap': 0.5, 'sharp': 0.1},
              {'t': 30, 'hum': 0.1, 'sharp': 0.3, 'ms': 300, 'to': 0.8},
              {'t': 400, 'hum': 0.4, 'sharp': 0.3, 'ms': 70},
            ],
          },
          'y': {
            'beats': [
              {'t': 0, 'tap': 1},
            ],
            'android': [
              {'p': 'spin', 's': 0.3, 't': 5},
              {'p': 'nope'},
            ],
          },
        },
      }),
    );
    expect(
      [for (final p in m['x']!.android) p.name],
      ['click', 'tick', 'thud', 'slow_rise', 'low_tick', 'low_tick'],
    );
    expect(m['x']!.wire[3], [30, 0.1, 0.3, 300, 0.8]);
    expect(m['x']!.wire[0].last, -1);
    expect([for (final p in m['y']!.android) p.name], ['spin']);
    expect(m.problems.single, contains('nope'));
  });

  testWidgets('Haptics Lab lists the moments and plays them', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('darkroom/haptics'), (
      call,
    ) async {
      calls.add(call);
      return call.method == 'caps' ? {'kind': 'core haptics'} : null;
    });
    tester.view.physicalSize = const Size(1280, 2856);
    tester.view.devicePixelRatio = 3.1;
    addTearDown(tester.view.reset);
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(onPressed: () => showHapticsLab(context), child: const Text('open')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    expect(find.text('shutter.slr'), findsOneWidget);
    expect(calls.where((c) => c.method == 'define'), isNotEmpty);

    await tester.tap(find.text('shutter.slr'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final play = calls.lastWhere((c) => c.method == 'play');
    expect((play.arguments as Map)['n'], 'shutter.slr');

    final shots = Platform.environment['SHOTS'];
    if (shots != null) {
      await tester.runAsync(() async {
        final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await ro.toImage(pixelRatio: 1);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/haptics_lab.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
  });
}
