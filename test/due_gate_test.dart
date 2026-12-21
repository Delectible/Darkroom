import 'dart:async';

import 'package:darkroom/core/processing/due_gate.dart';
import 'package:flutter_test/flutter_test.dart';

/// Engine 2's line: as many at once as it allows, the print due out soonest
/// goes next.
void main() {
  test('one at a time, soonest due next, ties in arrival order', () async {
    final gate = DueGate();
    final t0 = DateTime(2026);
    final order = <String>[];
    var running = 0, most = 0;
    final first = Completer<void>();
    Future<void> job(String name, int dueMin, [Future<void>? hold]) =>
        gate.run(t0.add(Duration(minutes: dueMin)), () async {
          running++;
          most = running > most ? running : most;
          order.add(name);
          await (hold ?? Future<void>.delayed(Duration.zero));
          running--;
        });
    final all = [
      job('roll a', 5, first.future), // running when the rest arrive
      job('roll b', 5),
      job('roll c', 6),
      job('instant', 1),
      job('roll d', 5),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(gate.waiting, 4);
    first.complete();
    await Future.wait(all);
    expect(order, ['roll a', 'instant', 'roll b', 'roll d', 'roll c']);
    expect(most, 1);
  });

  test('a failed job lets the next one through', () async {
    final gate = DueGate();
    final t = DateTime(2026);
    final a = gate.run<void>(t, () async => throw StateError('x'));
    final b = gate.run(t, () async => 'ok');
    await expectLater(a, throwsStateError);
    expect(await b, 'ok');
  });

  test('several at once: never more than the slots, the soonest due next', () async {
    var slots = 3;
    final gate = DueGate(() => slots);
    final t0 = DateTime(2026);
    final started = <String>[];
    final holds = <String, Completer<void>>{};
    var running = 0, most = 0;
    Future<void> job(String name, int dueMin) => gate.run(t0.add(Duration(minutes: dueMin)), () async {
      running++;
      most = running > most ? running : most;
      started.add(name);
      await (holds[name] = Completer<void>()).future;
      running--;
    });
    final all = [
      for (final (n, d) in [('a', 5), ('b', 5), ('c', 5), ('d', 9), ('instant', 1), ('e', 7)]) job(n, d),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(started, ['a', 'b', 'c']);
    expect(gate.waiting, 3);
    expect(gate.running, 3);
    holds['b']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(started.last, 'instant');
    // more slots (the mode changed): the next one to finish lets two through
    slots = 4;
    holds['a']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(started, ['a', 'b', 'c', 'instant', 'e', 'd']);
    for (final h in holds.values) {
      if (!h.isCompleted) h.complete();
    }
    await Future.wait(all);
    expect(most, 4);
    expect(gate.running, 0);
  });
}
