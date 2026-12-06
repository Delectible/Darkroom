import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/diagnostics/speed_test_run.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a made-up swipe is a horizontal drag the tossing way, fast enough to toss', (tester) async {
    double moved = 0;
    double? velocity;
    await tester.pumpWidget(
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => moved += d.primaryDelta ?? 0,
        onHorizontalDragEnd: (d) => velocity = d.primaryVelocity,
        child: const SizedBox.expand(),
      ),
    );
    SpeedTestRun.tossDirection = () => -1;
    // (the swipe times itself on a real stopwatch: frames are pumped until it ends)
    var finished = false;
    final done = SpeedTestRun.swipeForTest(
      0.75,
      const Duration(milliseconds: 320),
    ).then((_) => finished = true);
    await tester.runAsync(() async {
      while (!finished) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
        tester.binding.scheduleFrame();
        await tester.pump();
      }
    });
    await done;
    SpeedTestRun.tossDirection = null;
    expect(moved, lessThan(-300)); // 75% of an 800 px wide test screen, leftwards
    expect(velocity, isNotNull);
    expect(velocity!, lessThan(-500));
  });

  testWidgets('the live panel: step, countdown, frame rate', (tester) async {
    tester.view.physicalSize = const Size(1280, 2856);
    tester.view.devicePixelRatio = 3.1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    SpeedTestRun.status.value = const SpeedTestStatus(
      step: 4,
      of: 16,
      stage: 'camera still vf: swipe',
      left: 151,
      live: (fps: 58, ui: 6.4, gpu: 4.9),
    );
    addTearDown(() => SpeedTestRun.status.value = null);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: const ColoredBox(
          color: Color(0xFF3A2416),
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(padding: EdgeInsets.fromLTRB(12, 40, 12, 0), child: SpeedTestBanner()),
          ),
        ),
      ),
    );
    expect(find.text('2:31 left'), findsOneWidget);
    expect(find.textContaining('58 fps'), findsOneWidget);
    final shots = Platform.environment['SHOTS'];
    if (shots == null) return;
    await tester.runAsync(() async {
      final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await ro.toImage(pixelRatio: 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$shots/speed_test_panel.png').writeAsBytes(png!.buffer.asUint8List());
    });
  });

  test('a moving row: the frame rate while moving and the refreshes dropped', () {
    // 120 Hz: frames every 8.33 ms while moving, one refresh missed in four;
    // still frames (the camera's) in between don't count.
    final frames = <({double ui, double gpu, int vsync, bool moving})>[];
    var t = 0;
    for (var i = 0; i < 40; i++) {
      t += i % 4 == 3 ? 16667 : 8333;
      frames.add((ui: 5, gpu: 4, vsync: t, moving: true));
      if (i % 10 == 0) frames.add((ui: 1, gpu: 9, vsync: t + 1000, moving: false));
    }
    final row = SpeedTestRun.rowForTest('camera swipe', frames);
    final cells = row.substring(17).trim().split(RegExp(r' +'));
    final hz = ui.PlatformDispatcher.instance.implicitView?.display.refreshRate ?? 60;
    if (hz.round() == 120) {
      expect(int.parse(cells[0]), inInclusiveRange(94, 98)); // 39 gaps in ~0.41 s
      expect(cells[1], '20%'); // 10 missed of 49 refreshes
    }
    expect(cells[2], '0%'); // none missed at 60 Hz
    expect(cells[3], '5.0/5.0');
    expect(row.length, lessThan(77));
    // at rest: the share of frames with an animation running
    final rest = SpeedTestRun.rowForTest('camera rest', frames, motion: false);
    expect(rest.substring(17).trim().split(RegExp(r' +'))[1], 'a91%'); // 40 of 44
    // ignore: avoid_print
    print('$row\n$rest');
  });

  testWidgets('a run shows its panel at once, and stopping still gives results', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const SizedBox()));
    String? results;
    await tester.runAsync(() async {
      final run = SpeedTestRun.run(nav.currentState!, done: (r) => results = r);
      // the panel is up before anything else happens
      expect(SpeedTestRun.status.value, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      SpeedTestRun.stop();
      await run.timeout(const Duration(seconds: 10));
    });
    expect(SpeedTestRun.status.value, isNull);
    expect(results, contains('DARKROOM SPEED TEST (stopped early)'));
  });

  test("the phone's state line copes with a Pixel's Infinity peak rate", () {
    final line = SpeedTestRun.stateLine({
      'powerSave': false,
      'thermal': 1,
      'minHz': 60.0,
      'peakHz': double.infinity,
      'freeMb': 6100,
      'lowMemory': false,
    });
    expect(line, 'battery saver off, heat light, smooth display 60-max Hz, free RAM 6100 MB');
    expect(SpeedTestRun.stateLine({'peakHz': double.nan, 'thermal': 99}), contains('heat ?'));
  });

  test('every test plan in assets/speed_plans loads with each step and setting known', () {
    final files = Directory('assets/speed_plans')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'));
    expect(files, isNotEmpty);
    for (final f in files) {
      final plan = SpeedPlan.parse(f.readAsStringSync());
      expect(plan.problems, isEmpty, reason: f.path);
      expect(plan.length, greaterThan(0));
      expect(plan.about, isNotEmpty, reason: f.path);
    }
  });

  test('a plan names what it can\'t use, and runs the rest', () {
    final plan = SpeedPlan.parse(
      '{"name":"x","steps":[{"name":"a","do":["swipe","fly"],"set":{"no 3D":true,"warp":1}},{"name":"b"}]}',
    );
    expect(plan.name, 'x');
    expect(plan.length, 2);
    expect(plan.problems, ['a: no phase "fly"', 'a: no setting "warp" = 1']);
    final more = SpeedPlan.parse(
      '{"steps":[{"name":"t","do":[{"tap":[0.5,0.9]},{"swipe":{"times":2}},{"rest":3}],'
      '"set":{"hide":["body.face"],"quality gpu":2,"3D scale":0.6},"repeat":2}]}',
    );
    expect(more.problems, isEmpty);
    expect(more.length, 2);
    expect(() => SpeedPlan.parse('{"steps":[{"name":"c","do":"fly"}]}'), throwsA(isA<String>()));
  });
}
