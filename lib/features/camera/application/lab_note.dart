import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/processing/fe2/fe2_engine.dart';
import '../../../core/processing/fe2/fe2_math.dart';
import '../../../core/processing/fe2/fe2_pack.dart';
import '../../../core/processing/fe2/fe2_photo.dart';
import '../../../core/processing/photo_pipeline.dart' show sceneEvOf;
import '../../cameras/domain/camera_spec.dart';
import 'camera_ui_state.dart' show PrefKeys;

/// "Note from the Lab": a film shot in light too dim for the stock (no
/// flash) comes back with a word on why it's thin and grainy. Worked out at
/// capture (the phone's exposure), kept until the print is developed, and
/// shown as it comes out: the lab can't know before.
class LabNote {
  const LabNote._();

  /// Stops under before the lab says anything.
  static const double threshold = 1.5;

  /// [under]: the stops under as Film Engine 2 works them out ([fe2Under]);
  /// else the old engine's film process.
  static String? forShot(CameraSpec spec, double? sceneEv, {required bool flash, double? under}) {
    final film = spec.film;
    if (film == null || flash || sceneEv == null || spec.recordsVideo) return null;
    under ??= film.process.underFor(sceneEv);
    if (under < threshold) return null;
    final stops = under >= 3.5 ? 'about 4 stops' : 'about ${under.round()} stops';
    // The fastest film has nothing faster to suggest.
    final tip = film.process.iso >= 800
        ? 'Try the flash or a brighter spot.'
        : 'Try a faster film or the flash.';
    return 'Note from the Lab: too dark for ${spec.name} ($stops under). $tip';
  }

  /// Reads the phone's exposure from the capture at [path].
  static Future<String?> forFile(
    CameraSpec spec,
    String path, {
    required bool flash,
    double exposureComp = 0,
    String? glass,
  }) async {
    if (spec.film == null || flash) return null;
    try {
      final exif = img.decodeJpgExif(await File(path).readAsBytes());
      final ev = exif == null ? null : sceneEvOf(exif);
      if (ev == null) return null;
      final scene = ev + exposureComp;
      final stock = Fe2Engine.mode == Fe2Mode.off ? null : Fe2App.stockFor(spec.id);
      final under = stock == null
          ? null
          : fe2Under(await Fe2Engine.pack(), stock, scene, exposureComp, glass);
      return forShot(spec, scene, flash: flash, under: under);
    } on Object {
      return null;
    }
  }

  /// Stops under for Film Engine 2's camera (its range at the stock's
  /// speed, the glass's loss; the dial can't go past the range): 0 if the
  /// film was exposed as the camera means, at most 4.
  static double fe2Under(Fe2Pack pack, String stockId, double sceneEv, double comp, String? glass) {
    final st = pack.stocks[stockId]!;
    // the film against a right exposure (the dial cancels out: the phone
    // added it and the camera took it back), less any darker the dial
    // asked for on purpose
    final f = Fe2Frame(pack, st, Fe2Shot(ev: sceneEv, glass: glass), 100, 100);
    return (-(f.exposure - st.camera.bias) + math.min(comp, 0)).clamp(0.0, 4.0);
  }

  static Map<String, String> _read(SharedPreferencesWithCache prefs) {
    try {
      final raw = prefs.getString(PrefKeys.labNotes);
      return raw == null ? {} : (jsonDecode(raw) as Map).cast<String, String>();
    } on Object {
      return {};
    }
  }

  /// Keeps [note] for the shot [id] until its print is developed.
  static Future<void> keep(SharedPreferencesWithCache prefs, String id, String note) async {
    final all = _read(prefs)..[id] = note;
    await prefs.setString(PrefKeys.labNotes, jsonEncode(all));
  }

  /// The notes for the developed shots in [ids] (each once), oldest first.
  static Future<List<String>> take(SharedPreferencesWithCache prefs, Iterable<String> ids) async {
    final all = _read(prefs);
    final out = <String>[];
    for (final id in ids) {
      final n = all.remove(id);
      if (n != null) out.add(n);
    }
    if (out.isNotEmpty) await prefs.setString(PrefKeys.labNotes, jsonEncode(all));
    return out;
  }
}
