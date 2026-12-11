import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/device_memory.dart';
import '../providers.dart';

/// Android 12+'s "Alarms & reminders" for Darkroom: with it the developing
/// bar on the lock screen keeps exact time and the "finished developing"
/// card lands on the minute even while the phone dozes. Optional; asked on
/// the onboarding's permissions page, switched in Settings. Null where it
/// isn't offered (iPhone, older Android: always allowed there). Rechecked
/// whenever the app comes back to the front (the user may have flipped it).
class ExactAlarmsNotifier extends Notifier<bool?> {
  static const _channel = MethodChannel('darkroom/permissions');

  /// Whether the switch exists on this phone.
  static bool get offered => Platform.isAndroid && (DeviceMemory.androidSdk ?? 0) >= 31;

  @override
  bool? build() {
    if (!Platform.isAndroid) return null;
    ref.listen<AppLifecycleState>(appLifecycleProvider, (_, next) {
      if (next == AppLifecycleState.resumed) unawaited(refresh());
    });
    unawaited(refresh());
    return null;
  }

  Future<void> refresh() async {
    final allowed = await ref.read(notificationServiceProvider).canExactAlarms();
    if (!ref.mounted) return;
    final was = state;
    state = allowed;
    // Just allowed: the next card can be scheduled ahead now.
    if (allowed && was == false) unawaited(ref.read(darkroomEngineProvider).reschedule());
  }

  /// Opens Android's page for it; true if allowed on the way back.
  Future<bool> request() async {
    final allowed = await ref.read(notificationServiceProvider).requestExactAlarms();
    if (ref.mounted) state = allowed;
    if (allowed) unawaited(ref.read(darkroomEngineProvider).reschedule());
    return allowed;
  }

  /// Settings: the same page either way (it's the user's switch to flip).
  Future<void> openPage() async {
    try {
      await _channel.invokeMethod<bool>('openExactAlarms');
    } on PlatformException {
      // (older app shell)
    } on MissingPluginException {
      // (tests)
    }
  }
}

final exactAlarmsProvider = NotifierProvider<ExactAlarmsNotifier, bool?>(ExactAlarmsNotifier.new);
