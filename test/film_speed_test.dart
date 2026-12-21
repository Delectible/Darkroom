import 'dart:io';

import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/film/film_profile.dart';
import 'package:darkroom/features/camera/application/lab_note.dart';
import 'package:darkroom/features/cameras/domain/camera_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

/// A slow film runs out of light in the dark long before a fast one.
void main() {
  double under(String id, double ev) => FilmProfile.forStock(id)!.process.underFor(ev);

  test('daylight: every 35 mm film is fine', () {
    for (final id in ['velvia50', 'ektar100', 'portra400', 'cinestill800t']) {
      expect(under(id, 14), 0, reason: id);
    }
  });

  test('a dim street: the slow films fall behind, the fast one copes', () {
    expect(under('ektar100', 4), 3); // 3.9, capped
    expect(under('portra400', 4), closeTo(1.9, 0.05));
    expect(under('cinestill800t', 4), 0); // a fast lens: f/2
    expect(under('cinestill800t', 3), closeTo(0.9, 0.05));
    expect(under('velvia50', 1), 3); // capped: past that the lab can't print it
  });

  test('the lab leaves a note when it was too dark for the film', () {
    final vivid = CameraCatalog.film.firstWhere((s) => s.film?.id == 'ektar100');
    final note = LabNote.forShot(vivid, 4, flash: false)!;
    expect(note, startsWith('Note from the Lab: too dark for ${vivid.name}'));
    expect(LabNote.forShot(vivid, 4, flash: true), isNull);
    expect(LabNote.forShot(vivid, 13, flash: false), isNull);
    expect(LabNote.forShot(vivid, null, flash: false), isNull);
    expect(note, endsWith('Try a faster film or the flash.'));
    final night = CameraCatalog.film.firstWhere((s) => s.film?.id == 'cinestill800t');
    expect(LabNote.forShot(night, 1, flash: false), endsWith('Try the flash or a brighter spot.'));
  });

  test('Film Engine 2: the note follows its camera, not the dial', () {
    final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());
    double u(double ev, double comp, [String? glass]) =>
        LabNote.fe2Under(pack, 'postcard50', ev, comp, glass);
    expect(u(13, 0), 0); // daylight
    expect(u(13, -2), 0); // turned down on purpose
    final dark = u(6, 0);
    expect(dark, greaterThan(1));
    expect(u(6, 2), closeTo(dark, 1e-6)); // the dial can't brighten past the camera
    expect(u(6, -1), closeTo(dark - 1, 1e-6)); // asked for darker: less short of it
    expect(u(6, 0, 'rose'), greaterThan(dark)); // the glass costs light
  });
}
