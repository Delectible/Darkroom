import 'dart:async';

/// Up to [slots] jobs at a time; when one finishes, the waiting job due
/// soonest goes next (first come first served on a tie), so an instant
/// print shot behind a roll's frames doesn't wait for all of them.
class DueGate {
  DueGate([int Function()? slots]) : _slots = slots ?? (() => 1);

  final int Function() _slots;
  int _running = 0;
  int _seq = 0;
  final _waiting = <(DateTime, int, Completer<void>)>[];

  /// Jobs waiting for their turn (not the ones running).
  int get waiting => _waiting.length;

  /// Jobs running now.
  int get running => _running;

  /// How many may run at once now (read each time, at least one).
  int get slots => _slots() < 1 ? 1 : _slots();

  Future<T> run<T>(DateTime due, Future<T> Function() job) async {
    if (_running >= slots) {
      final c = Completer<void>();
      _waiting.add((due, _seq++, c));
      await c.future;
    } else {
      _running++;
    }
    try {
      return await job();
    } finally {
      _next();
    }
  }

  /// A job finished: its slot goes to the waiting job due soonest (the
  /// count stays the same), or is given up.
  void _next() {
    if (_waiting.isEmpty || _running > slots) {
      _running--;
      return;
    }
    _waiting.removeAt(_soonest()).$3.complete();
    // more slots than before (the mode changed): start more
    while (_waiting.isNotEmpty && _running < slots) {
      _running++;
      _waiting.removeAt(_soonest()).$3.complete();
    }
  }

  int _soonest() {
    var k = 0;
    for (var i = 1; i < _waiting.length; i++) {
      final a = _waiting[i], b = _waiting[k];
      if (a.$1.isBefore(b.$1) || (a.$1 == b.$1 && a.$2 < b.$2)) k = i;
    }
    return k;
  }
}
