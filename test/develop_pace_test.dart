import 'package:darkroom/core/device/heat.dart';
import 'package:darkroom/core/diagnostics/develop_pace.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 22, 12);
  DateTime at(num s) => now.add(Duration(milliseconds: (s * 1000).round()));
  void took(String key, num s, {double units = 1}) =>
      DevelopPace.add(PaceJob(key, now, units: units)..started = now, at(s));

  setUp(DevelopPace.clear);

  test('nothing to go by: no guess', () {
    expect(DevelopPace.finishes([PaceJob('a', now)], slots: 2, now: now), isNull);
    took('a', 10);
    expect(DevelopPace.finishes([PaceJob('b', now)], slots: 2, now: now), [at(10)]);
    expect(DevelopPace.finishes([PaceJob('super8:clip', now, units: 4)], slots: 2, now: now), isNull);
  });

  test('two at once, soonest due first, the film timer when longer', () {
    took('a', 10);
    final jobs = [
      PaceJob('a', at(1))..started = at(-4),
      PaceJob('a', at(4)),
      PaceJob('a', at(3)),
      PaceJob('a', at(300)),
    ];
    expect(DevelopPace.finishes(jobs, slots: 2, now: now), [at(6), at(16), at(10), at(300)]);
    // one at a time (a hot phone)
    expect(DevelopPace.finishes(jobs, slots: 1, now: now), [at(6), at(26), at(16), at(300)]);
  });

  test('one freak time (the app frozen mid-print) moves nothing; clips go by length', () {
    for (final s in [10, 11, 900, 10, 12]) {
      took('a', s);
    }
    expect(DevelopPace.msFor(PaceJob('a', now)), 11000);
    took('super8:clip', 20, units: 10);
    expect(DevelopPace.msFor(PaceJob('super8:clip', now, units: 5)), 10000);
  });

  test('the first half counts, one photo at a time (the owner\'s iPhone, 24 December)', () {
    took('a', 2);
    PaceJob shot() => PaceJob('a', now)..ahead = true;
    // no history of first halves: as before
    expect(DevelopPace.finishes([shot()], slots: 3, now: now), [at(2)]);
    DevelopPace.addAhead(PaceJob('b', now)..aheadStarted = now, at(3));
    // alone: 3 + 2; behind one that began 1 s ago: 2 + 3 + 2
    expect(DevelopPace.finishes([shot()], slots: 3, now: now), [at(5)]);
    final jobs = [shot()..aheadStarted = at(-1), shot(), PaceJob('a', now)];
    expect(DevelopPace.finishes(jobs, slots: 3, now: now), [at(4), at(7), at(2)]);
    // ('front' times aren't taken for a whole print's)
    expect(DevelopPace.msFor(PaceJob('c', now)), 2000);
  });

  test('words', () {
    String? w(int s) => DevelopPace.words(Duration(seconds: s));
    expect(w(5), isNull);
    expect(w(30), 'under a minute');
    expect(w(65), 'about a minute');
    expect(w(100), 'about 2 minutes');
    expect(w(3600), 'about an hour');
    expect(w(7300), 'about 2 hours');
  });

  test('a warm phone does less at once and on fewer cores', () {
    expect(
      [for (var i = -1; i < 5; i++) Heat.of(i, android: true)],
      [Heat.cool, Heat.cool, Heat.cool, Heat.warm, Heat.hot, Heat.hot],
    );
    expect(
      [for (var i = 0; i < 4; i++) Heat.of(i, android: false)],
      [Heat.cool, Heat.warm, Heat.hot, Heat.hot],
    );
    expect(Heat.of(null, android: true), Heat.cool);
    // prints x strips = busy cores, for an 8-core Android and a 6-core iPhone
    int busy(Heat h, int cores, int most) {
      final n = h.jobs(most);
      return n * Fe2Engine.stripsFor(Fe2CpuWay.strips, cores: cores, developing: n, heat: h);
    }

    expect([for (final h in Heat.values) busy(h, 8, 2)], [4, 3, 2]);
    expect([for (final h in Heat.values) busy(h, 6, 3)], [3, 2, 1]);
  });
}
