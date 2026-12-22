import 'dart:io';

import 'package:darkroom/core/performance/quality.dart';
import 'package:darkroom/core/processing/capture_decode.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:darkroom/features/camera/application/camera_ui_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Every key the app reads at start is in the preferences allowlist: one
/// that isn't throws, and the app fails to start (2.1.10: the quality
/// manager's new keys).
void main() {
  test('the quality keys are allowed', () {
    expect(PrefKeys.all, containsAll(Quality.keys));
    expect(PrefKeys.all, containsAll(Quality.oldKeys));
  });

  // 2.6.9: two new Debug switches weren't in it, and every photo asked them.
  test('every key PrefKeys names is allowed', () {
    final src = File('lib/features/camera/application/camera_ui_state.dart').readAsStringSync();
    final body = src.substring(src.indexOf('class PrefKeys'));
    final keys = [
      for (final m in RegExp(
        r"static const \w+ = '([^']+)'",
      ).allMatches(body.substring(0, body.indexOf('\n}'))))
        m[1]!,
    ];
    expect(keys.length, greaterThan(40));
    expect([
      for (final k in keys)
        if (!PrefKeys.all.contains(k)) k,
    ], isEmpty);
  });

  test("Film Engine 2's switches never throw, even off the list", () async {
    addTearDown(() => Fe2Engine.prefs = null);
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    Fe2Engine.prefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(allowList: {}),
    );
    expect(Fe2Engine.mode, Fe2Mode.cpu);
    expect(Fe2Engine.cpuWay, Fe2CpuWay.strips);
    expect(Fe2Engine.decodeWay, DecodeWay.dart);
    expect(Fe2Engine.decodeAsk, isNull);
  });
}
