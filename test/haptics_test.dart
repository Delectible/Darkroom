import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/device/haptics.dart';
import 'package:darkroom/features/sd_card/presentation/win98/haptics_lab.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The haptic moments file and Debug > Haptics Lab (SHOTS=dir saves it).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final profile = HapticProfile.parse(File(HapticProfile.asset).readAsStringSync());

  test('the profile reads cleanly', () {
    expect(profile.problems, isEmpty);
    expect(profile.missing, isEmpty);
    expect(profile.syncFor('ios'), greaterThanOrEqualTo(0));
    expect(profile.syncFor('android'), greaterThanOrEqualTo(0));
    for (final x in profile.moments.values) {
      expect(x.beats, isNotEmpty, reason: x.name);
      expect(x.about, isNotEmpty, reason: x.name);
      expect(['light', 'medium', 'heavy', 'selection', 'none'], contains(x.preset), reason: x.name);
      expect(x.android, isNotEmpty, reason: x.name);
      for (final p in x.android) {
        expect(HapticPrimitive.names, contains(p.name));
      }
      expect(x.length, lessThan(2000), reason: x.name);
    }
    for (final c in profile.cues.values) {
      expect(c.about, isNotEmpty, reason: c.name);
      if (c.sound != null) {
        expect(
          File('assets/sfx/${c.sound}.wav').existsSync() || File('assets/sfx/${c.sound}.m4a').existsSync(),
          isTrue,
          reason: c.name,
        );
      }
    }
    // repeat / every / fadeTo
    final film = profile.moments['shutter.film']!;
    expect(film.beats.length, 10);
    expect(film.beats.last.at, 120 + 7 * 27);
    expect(film.beats.last.intensity, closeTo(0.3 * 0.6, 1e-9));
  });

  test('every cue in the code is in the profile, with the same sound', () {
    // Sfx field -> file name
    final sfx = File('lib/core/audio/sfx.dart').readAsStringSync();
    final files = {
      for (final m in RegExp(r"static final (\w+) = Sfx\._\('assets/sfx/(\w+)\.").allMatches(sfx))
        m[1]!: m[2]!,
    };
    final used = <String, String?>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      for (final m in RegExp(r"Haptics\.cue\(([^;]*?)\);", dotAll: true).allMatches(text)) {
        final args = m[1]!;
        final sound = RegExp(r'sound: Sfx\.(\w+)').firstMatch(args)?[1];
        for (final n in RegExp(r"'([a-zA-Z0-9.]+)'").allMatches(args.split('sound:').first)) {
          used[n[1]!] = sound == null ? null : files[sound];
        }
      }
    }
    // the shutter button's cues are picked at run time (ShutterButton._fired)
    for (final n in ['shutter.film', 'shutter.digital', 'record.start', 'record.stop']) {
      used.putIfAbsent(n, () => null);
    }
    expect(used.length, greaterThan(90));
    for (final MapEntry(key: name, value: sound) in used.entries) {
      final c = profile.cues[name];
      expect(c, isNotNull, reason: 'no cue "$name" in the profile');
      if (sound != null) expect(c!.sound, sound, reason: name);
    }
  });

  test('a GitHub profile laid over the app\'s', () {
    final over = HapticProfile.parse(
      jsonEncode({
        'sync': {'android': 80},
        'cues': {
          'shutter.film': {'moment': 'none'},
          'zoom.button': {
            'moment': {'ios': 'dial.zoom', 'android': 'heavy'},
            'delay': {'android': 12},
          },
        },
      }),
    );
    final both = profile.under(over);
    expect(both.cues.length, profile.cues.length);
    expect(both.cue('shutter.film')!.momentFor('ios'), isNull);
    expect(both.cue('zoom.button')!.momentFor('ios'), 'dial.zoom');
    expect(both.cue('zoom.button')!.momentFor('android'), 'heavy');
    expect(both.cue('zoom.button')!.delayFor('android'), 12);
    expect(both.cue('zoom.button')!.delayFor('ios'), 0);
    expect(both.syncFor('android'), 80);
    expect(both.syncFor('ios'), 0);
    // a variant, else the plain cue
    expect(profile.cue('shutter.film', variant: 'polaroid600')!.momentFor('ios'), 'shutter.instant');
    expect(profile.cue('shutter.film', variant: 'ektar100')!.name, 'shutter.film');
  });

  test('Android primitives from the beats', () {
    final m = HapticProfile.parse(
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
      [for (final p in m.moments['x']!.android) p.name],
      ['click', 'tick', 'thud', 'slow_rise', 'low_tick', 'low_tick'],
    );
    expect(m.moments['x']!.wire[3], [30, 0.1, 0.3, 300, 0.8, -1]);
    expect(m.moments['x']!.wire[0][4], -1);
    expect([for (final p in m.moments['y']!.android) p.name], ['spin']);
    expect(m.problems.single, contains('nope'));
  });

  // Upright, and held sideways on a big and a small phone (Darkroom 98 turns).
  for (final (tag, size, ratio) in const [
    ('', Size(1280, 2856), 3.1),
    ('_land', Size(2856, 1280), 3.0),
    ('_land_small', Size(1480, 720), 2.0),
  ]) {
    testWidgets('Haptics Lab lists the moments and plays them$tag', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('darkroom/haptics'),
        (call) async {
          calls.add(call);
          return call.method == 'caps' ? {'kind': 'core haptics'} : null;
        },
      );
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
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
      expect(find.text('shutter.film'), findsOneWidget);
      // (the profile's handed over once: the first run)
      if (tag.isEmpty) expect(calls.where((c) => c.method == 'define'), isNotEmpty);

      await tester.ensureVisible(find.text('zoom.button'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('zoom.button'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (tag.isEmpty) expect(calls.where((c) => c.method == 'define'), isNotEmpty);

      final shots = Platform.environment['SHOTS'];
      if (shots != null) {
        await tester.runAsync(() async {
          final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await ro.toImage(pixelRatio: 1);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$shots/haptics_lab$tag.png').writeAsBytes(png!.buffer.asUint8List());
        });
      }
    });
  }
}
