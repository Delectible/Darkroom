import 'dart:async';

/// One job at a time; when one finishes, the waiting job due soonest goes
/// next (first come first served on a tie). Film Engine 2 develops one
/// print at a time, so an instant print shot behind a roll's frames would
/// otherwise wait for all of them.
class DueGate {
  bool _busy = false;
  int _seq = 0;
  final _waiting = <(DateTime, int, Completer<void>)>[];

  /// Jobs waiting for their turn (not the one running).
  int get waiting => _waiting.length;

  Future<T> run<T>(DateTime due, Future<T> Function() job) async {
    if (_busy) {
      final c = Completer<void>();
      _waiting.add((due, _seq++, c));
      await c.future;
    } else {
      _busy = true;
    }
    try {
      return await job();
    } finally {
      _next();
    }
  }

  void _next() {
    if (_waiting.isEmpty) {
      _busy = false;
      return;
    }
    var k = 0;
    for (var i = 1; i < _waiting.length; i++) {
      final a = _waiting[i], b = _waiting[k];
      if (a.$1.isBefore(b.$1) || (a.$1 == b.$1 && a.$2 < b.$2)) k = i;
    }
    _waiting.removeAt(k).$3.complete();
  }
}
