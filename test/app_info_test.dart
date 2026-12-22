import 'dart:io';

import 'package:darkroom/core/app_info.dart';
import 'package:flutter_test/flutter_test.dart';

/// Help > About and error reports show AppInfo.version: keep it in step
/// with pubspec.yaml (it sat at 1.3.24 for five releases).
void main() {
  test('AppInfo.version matches pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final version = line.split(':')[1].trim().split('+').first;
    expect(AppInfo.version, version);
  });

  test("the store's What's new is AppInfo.latest, whole", () {
    // (its script reads single-quoted strings: an apostrophe in a
    // double-quoted one cut the text up)
    final r = Process.runSync('python3', ['tool/play/whats_new.py']);
    expect((r.stdout as String).trim(), '${AppInfo.version}: ${AppInfo.latest}');
  });
}
