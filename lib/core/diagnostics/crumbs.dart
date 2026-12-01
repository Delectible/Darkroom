import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

/// The app's last moments, for crash reports: a short running log (screens,
/// camera events, the app going in and out of the background) kept in a
/// small file per run, named by the process id. When Android or iOS later
/// reports that a run died, CrashLog attaches that run's file: what was on
/// screen and what had just happened, which the system's trace never says.
/// Nothing leaves the phone.
abstract final class Crumbs {
  static const _keep = 60;
  static const _runsKept = 6;
  static final _lines = <String>[];
  static File? _file;
  static Timer? _flush;
  static String _head = '';

  /// Starts this run's file (CrashLog.install), with [version] at the top.
  static void start(Directory dir, String version) {
    try {
      final folder = Directory('${dir.path}/crumbs')..createSync(recursive: true);
      _file = File('${folder.path}/$pid.txt');
      _head = 'Darkroom $version, run $pid, started ${DateTime.now().toIso8601String()}';
      // (the oldest runs go)
      final runs = folder.listSync().whereType<File>().toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      for (final f in runs.skip(_runsKept)) {
        f.deleteSync();
      }
      WidgetsBinding.instance.addObserver(_Life());
      add('app started');
    } catch (_) {}
  }

  /// One moment. Written within a second (at once for the app leaving).
  static void add(String event, {bool now = false}) {
    final t = DateTime.now();
    final hms =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}.${(t.millisecond ~/ 10).toString().padLeft(2, '0')}';
    _lines.add('$hms  $event');
    if (_lines.length > _keep) _lines.removeRange(0, _lines.length - _keep);
    if (_file == null) return; // (not started: tests)
    if (now) {
      _write();
    } else {
      _flush ??= Timer(const Duration(seconds: 1), _write);
    }
  }

  static void _write() {
    _flush?.cancel();
    _flush = null;
    final f = _file;
    if (f == null) return;
    try {
      f.writeAsStringSync('$_head\n${_lines.join('\n')}\n');
    } catch (_) {}
  }

  /// The run [runPid]'s last moments, if its file is still here.
  static String? forPid(Directory dir, int runPid) {
    final f = File('${dir.path}/crumbs/$runPid.txt');
    try {
      return f.existsSync() ? f.readAsStringSync() : null;
    } catch (_) {
      return null;
    }
  }

  /// The last moments of the latest earlier run that was still going at
  /// [before] (iOS reports no process id: matched by time).
  static String? before(Directory dir, DateTime before) {
    try {
      final runs =
          Directory('${dir.path}/crumbs')
              .listSync()
              .whereType<File>()
              .where((f) => f.path != _file?.path)
              .toList()
            ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      for (final f in runs) {
        if (!f.lastModifiedSync().isAfter(before.add(const Duration(minutes: 2)))) {
          return f.readAsStringSync();
        }
      }
    } catch (_) {}
    return null;
  }
}

class _Life with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      Crumbs.add('app ${state.name}', now: state != AppLifecycleState.resumed);

  @override
  void didHaveMemoryPressure() => Crumbs.add('memory pressure', now: true);
}
