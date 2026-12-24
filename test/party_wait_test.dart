import 'package:darkroom/core/diagnostics/net_log.dart';
import 'package:darkroom/core/theme/fold.dart';
import 'package:darkroom/features/party/presentation/party_wait.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The "still waiting" note, frame by frame: when the wait ends its words
/// stay, fading, until its room has closed.
void main() {
  // (its log starts by reading files: outside the tests' own clock)
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await NetLog.report();
  });

  for (final boxed in [false, true]) {
    testWidgets('a wait that ends folds its note away${boxed ? ' (boxed)' : ''}', (tester) async {
      const words = 'Asking for the party…';
      Widget at(bool waiting) => MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PartyWait.note(
                screen: 'test$boxed',
                kinds: const ['no such request'],
                local: words,
                boxed: boxed,
                waiting: waiting,
              ),
              const Text('below'),
            ],
          ),
        ),
      );
      final note = find.textContaining(words);
      // (the wait's clock is a real one)
      Future<void> twoSeconds() async {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2100)));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
      }

      // nothing to wait for: nothing said, however long
      await tester.pumpWidget(at(false));
      await twoSeconds();
      expect(note, findsNothing);

      await tester.pumpWidget(at(true));
      await tester.pump(const Duration(seconds: 1));
      expect(note, findsNothing);
      await twoSeconds();
      expect(note, findsOneWidget);

      final fold = find.byType(Fold);
      final full = tester.getSize(fold).height;
      expect(full, greaterThan(20));
      await tester.pumpWidget(at(false));
      var last = full, moving = 0;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final h = tester.getSize(fold).height;
        expect(h, lessThanOrEqualTo(last));
        if (h > 0) expect(note, findsOneWidget);
        if (h > 0 && h < full) moving++;
        last = h;
      }
      expect(moving, greaterThan(8));
      expect(last, 0);
      expect(note, findsNothing);
      expect(await tester.runAsync(NetLog.report), contains('test$boxed: loaded after'));

      // and the next wait starts from nothing
      await tester.pumpWidget(at(true));
      await tester.pump(const Duration(seconds: 1));
      expect(note, findsNothing);
    });
  }
}
