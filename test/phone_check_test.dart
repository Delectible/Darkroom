import 'dart:async';
import 'dart:io';

import 'package:darkroom/core/diagnostics/phone_check.dart';
import 'package:darkroom/core/diagnostics/speed_test_run.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:darkroom/features/sd_card/presentation/win98/debug_menu.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// Debug > Phone Check: its report, that it leaves nothing behind, and that
/// it stops when asked.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<FileSystemEntity> left() => [
    for (final f in Directory.systemTemp.listSync())
      if (f.path.contains('phone_check_')) f,
  ];

  PhoneCheck small({int photos = 10, Future<String> Function()? decode}) =>
      PhoneCheck(photos: photos, width: 480, height: 360, decodeTest: decode ?? () async => 'decoded');

  test('ten photos through the film engine, every stock, nothing left behind', () async {
    final old = Directory.systemTemp.createTempSync('phone_check_'); // the app closed in an earlier one
    final log = Fe2Engine.log.length;
    final check = small();
    final report = await check.bench();
    // ignore: avoid_print
    print(report);
    expect(report, contains('decoded'));
    expect(report, contains('10 done, 0 failed'));
    expect(RegExp(r' ok, ').allMatches(report).length, 10);
    expect(report, contains('portra400'));
    expect(check.status.value.$2, 1);
    expect(Fe2Engine.log.length, log, reason: "the samples aren't the person's shots");
    expect(old.existsSync(), isFalse);
    expect(left(), isEmpty);
  });

  test('a slow phone does fewer photos, not a longer check', () async {
    final check = PhoneCheck(
      width: 480,
      height: 360,
      photos: 500,
      developFor: const Duration(seconds: 2),
      decodeTest: () async => 'decoded',
    );
    final t = Stopwatch()..start();
    final report = await check.bench();
    expect(t.elapsed, lessThan(const Duration(seconds: 12)));
    expect(report, contains(', 0 failed'));
    expect(left(), isEmpty);
  });

  test('Stop does not wait for a step that takes long', () async {
    final check = small(decode: () => Completer<String>().future);
    final run = check.bench();
    check.stop();
    expect(await run.timeout(const Duration(seconds: 1)), contains('not finished'));
  });

  test('stopped part way: what was done until then, files gone', () async {
    final check = small(photos: 40);
    check.status.addListener(() {
      if (check.status.value.$1.contains(': 2 done')) check.stop();
    });
    final report = await check.bench();
    final done = int.parse(RegExp(r'(\d+) done').firstMatch(report)!.group(1)!);
    expect(done, inInclusiveRange(2, 8));
    // (the ones being developed finish first, unseen)
    for (var i = 0; i < 100 && left().isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(left(), isEmpty);
  });

  test('a Decode Test that breaks does not end the check', () async {
    final report = await small(photos: 1, decode: () async => throw StateError('gone')).bench();
    expect(report, contains('failed (Bad state: gone)'));
    expect(report, contains('1 done, 0 failed'));
  });

  test('a print of one flat tone, or none, counts as failed', () {
    final dir = Directory.systemTemp.createTempSync('flat');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/a.jpg');
    expect(PhoneCheck.faulty(f.path), 'no picture');
    f.writeAsBytesSync(img.encodeJpg(img.Image(width: 60, height: 40)));
    expect(PhoneCheck.faulty(f.path), contains('flat'));
    f.writeAsBytesSync(PhoneCheck.sample(120, 90, night: true));
    expect(PhoneCheck.faulty(f.path), isNull);
  });

  test('its swipe and corkboard steps are all known', () {
    expect(SpeedPlan.phoneCheck.problems, isEmpty);
    expect(SpeedPlan.phoneCheck.length, 3);
    expect(SpeedTestRun.brief('a\n\nfps: frames a second while moving. more'), 'a');
  });

  testWidgets('stopping the swipe ends the whole check, with a report', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const SizedBox()));
    var shown = false;
    late String report;
    await tester.runAsync(() async {
      final check = small();
      final run = check.run(nav.currentState!, showStatus: () => shown = true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      check.stop('the app was left');
      report = await run.timeout(const Duration(seconds: 20));
    });
    expect(report, startsWith('DARKROOM PHONE CHECK (stopped early: the app was left)'));
    expect(report, isNot(contains('drop: refreshes with no new frame')));
    expect(shown, isFalse);
  });

  testWidgets('with its window open, as on a phone', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const SizedBox()));
    final check = small(photos: 2);
    unawaited(showPhoneCheckStatus(nav.currentContext!, check));
    await tester.pumpAndSettle();
    final report = await tester.runAsync(() => check.bench().timeout(const Duration(seconds: 20)));
    expect(report, contains('2 done, 0 failed'));
  });
}
