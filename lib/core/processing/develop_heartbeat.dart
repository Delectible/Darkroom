import 'dart:io';

import 'package:path/path.dart' as p;

import '../paths/app_paths.dart';

/// "The app is developing shots right now", told across isolates (and
/// processes) by a small file: CaptureProcessor rewrites it every couple of
/// seconds while it has work and deletes it when its queue is empty. The
/// Android background worker reads it so it never develops a shot the app
/// itself is still developing, and knows when the app is gone (killed,
/// swiped away) and the work is its to finish.
class DevelopHeartbeat {
  const DevelopHeartbeat._();

  static const every = Duration(seconds: 2);
  static const _fresh = Duration(seconds: 6);

  static File _file(AppPaths paths) => File(p.join(paths.supportDir.path, 'developing.beat'));

  static void beat(AppPaths paths) {
    try {
      _file(paths).writeAsStringSync('${DateTime.now().millisecondsSinceEpoch}', flush: false);
    } on FileSystemException {
      // best effort
    }
  }

  static void stop(AppPaths paths) {
    try {
      _file(paths).deleteSync();
    } on FileSystemException {
      // already gone
    }
  }

  static DateTime? _last(AppPaths paths) {
    try {
      final ms = int.tryParse(_file(paths).readAsStringSync());
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    } on FileSystemException {
      return null;
    }
  }

  /// Whether the app is developing right now. A beat that has just gone
  /// quiet gets a few seconds' grace: the app may have been frozen in the
  /// background and only now be thawed by the worker's own start.
  static Future<bool> appWorking(AppPaths paths) async => await check(paths) == AppDeveloping.yes;

  /// [AppDeveloping.done]: the app emptied its queue (or never had one);
  /// [AppDeveloping.gone]: it stopped mid-way (killed) and left work behind.
  static Future<AppDeveloping> check(AppPaths paths) async {
    final t = _last(paths);
    if (t == null) return AppDeveloping.done;
    final age = DateTime.now().difference(t);
    if (age < _fresh) return AppDeveloping.yes;
    if (age < const Duration(minutes: 15)) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final again = _last(paths);
      if (again == null) return AppDeveloping.done;
      if (DateTime.now().difference(again) < _fresh) return AppDeveloping.yes;
    }
    return AppDeveloping.gone;
  }
}

enum AppDeveloping { yes, done, gone }
