import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';

/// How warm the phone says it is, in the steps developing cares about.
///
/// A hot phone slows its own processor, so working it harder makes every
/// print later. Read before and after each print (the phone's own thermal
/// status, no permission); fewer prints at once, on fewer cores, until it
/// has cooled. A phone that doesn't say counts as cool.
enum Heat {
  cool('cool'),
  warm('warm'),
  hot('hot');

  const Heat(this.label);
  final String label;

  /// The last reading.
  static Heat now = Heat.cool;

  static Future<Heat> read() async {
    try {
      final m =
          await (Platform.isAndroid
                  ? const MethodChannel('darkroom/display').invokeMethod<Object?>('deviceState')
                  : const MethodChannel('darkroom/device').invokeMethod<Object?>('state'))
              .timeout(const Duration(milliseconds: 500));
      if (m is Map) now = of(m['thermal'], android: Platform.isAndroid);
    } catch (_) {
      // no answer: the last reading stands
    }
    return now;
  }

  /// Android: 0 none, 1 light, 2 moderate, 3 severe and up. iPhone: 0
  /// nominal, 1 fair, 2 serious, 3 critical.
  static Heat of(Object? level, {required bool android}) {
    if (level is! int || level < 0) return Heat.cool;
    final step = android ? level - 1 : level;
    return step <= 0
        ? Heat.cool
        : step == 1
        ? Heat.warm
        : Heat.hot;
  }

  /// Jobs side by side, out of [most]: one fewer warm, one at a time hot.
  int jobs(int most) => switch (this) {
    Heat.cool => most,
    Heat.warm => math.max(1, most - 1),
    Heat.hot => 1,
  };

  /// Cores developing may keep busy, out of [most]. One print alone spreads
  /// over the cores a second one would have used, so fewer prints without
  /// this would heat the phone just the same.
  int cores(int most) => switch (this) {
    Heat.cool => most,
    Heat.warm => math.max(1, most * 3 ~/ 4),
    Heat.hot => math.max(1, most ~/ 2),
  };
}
