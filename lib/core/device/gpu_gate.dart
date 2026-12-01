import 'dart:async';

import 'package:flutter/widgets.dart';

/// Reading a picture back from the GPU (`toImage`, `toByteData`) while the
/// app is in the background, with no screen to draw on, crashed phones on
/// OpenGL and Adreno drivers (Play crash reports, 1 Dec 2026). Work that can
/// wait waits here until the app is in front again.
abstract final class GpuGate {
  static bool get inFront {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  /// Returns once the app is in front (at once if it is).
  static Future<void> whenInFront() async {
    if (inFront) return;
    final done = Completer<void>();
    final listener = AppLifecycleListener(
      onResume: () {
        if (!done.isCompleted) done.complete();
      },
    );
    try {
      await done.future;
    } finally {
      listener.dispose();
    }
  }
}
