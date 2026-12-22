import 'dart:ffi';
import 'dart:io';

import 'package:darkroom/core/background/background_worker.dart';
import 'package:darkroom/core/db/app_database.dart';
import 'package:darkroom/core/db/media_repository.dart';
import 'package:darkroom/core/db/party_shots.dart';
import 'package:darkroom/core/paths/app_paths.dart';
import 'package:darkroom/core/processing/capture_processor.dart';
import 'package:darkroom/core/processing/crop_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_photo.dart';
import 'package:darkroom/core/processing/photo_pipeline.dart';
import 'package:darkroom/core/settings/settings_repository.dart';
import 'package:darkroom/features/cameras/domain/camera_catalog.dart';
import 'package:darkroom/features/cameras/domain/camera_spec.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show createDatabaseFactoryFfi;
import 'package:sqlite3/open.dart';

void _sqlite() {
  // (machines without the -dev package only have the .so.0)
  open.overrideFor(OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
}

/// 2.6.9 lost every photo to a mistake of ours: three failed tries deleted
/// the original. Here the developer is broken on purpose (the prints'
/// folder is a file), with the app's own database and processor: the
/// original has to survive, and develop once the developer works again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late AppPaths paths;
  late AppDatabase db;
  late MediaRepository film, sd;
  late PartyShots party;

  setUpAll(() async {
    root = Directory.systemTemp.createTempSync('stuck');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (c) async => (Directory('${root.path}/${c.method}')..createSync()).path,
    );
    databaseFactory = createDatabaseFactoryFfi(ffiInit: _sqlite);
    await databaseFactory.setDatabasesPath('${root.path}/db');
    paths = await AppPaths.resolve();
    db = await AppDatabase.open();
    film = MediaRepository(db, paths, table: AppDatabase.filmTable);
    sd = MediaRepository(db, paths, table: AppDatabase.sdTable);
    party = PartyShots(db, paths);
  });
  tearDownAll(() async {
    await db.db.close();
    root.deleteSync(recursive: true);
  });

  CaptureProcessor processor() => CaptureProcessor(
    paths: paths,
    db: db,
    film: film,
    sdCard: sd,
    party: party,
    onFilmQueueChanged: () async {},
  );

  void breakDeveloper() {
    paths.filmDir.deleteSync(recursive: true);
    File(paths.filmDir.path).writeAsStringSync('');
  }

  void fixDeveloper() {
    File(paths.filmDir.path).deleteSync();
    paths.filmDir.createSync();
  }

  Future<MediaItem> until(String id, bool Function(MediaItem) ok) async {
    for (var i = 0; i < 400; i++) {
      final m = (await film.byId(id))!;
      if (ok(m)) return m;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    fail('still ${(await film.byId(id))!.status}');
  }

  test('a photo that fails keeps its original, and develops after an update', () async {
    final p = processor();
    await p.recover(version: '1.0');
    img.Image shot(int b) {
      final i = img.Image(width: 320, height: 240);
      for (final p in i) {
        p.setRgb(p.x % 256, p.y, b);
      }
      return i;
    }

    final cap = File('${root.path}/cap.jpg')..writeAsBytesSync(img.encodeJpg(shot(90)));
    final first = File('${root.path}/first.jpg')..writeAsBytesSync(img.encodeJpg(shot(160)));
    final bytes = cap.readAsBytesSync();
    breakDeveloper();
    final id = await p.enqueuePhoto(
      cap.path,
      CaptureContext(
        spec: CameraCatalog.byId('portra400'),
        aspect: AspectRatioOption.r4x3,
        previewAspect: 4 / 3,
        flash: FlashSetting.off,
        timestamp: false,
        global: const GlobalSettings(),
      ),
      firstExposure: (first.path, LensKind.standard),
    );
    expect(CaptureProcessor.line, contains(id));
    var m = await until(id, (m) => m.status == MediaStatus.failed);
    expect(m.attempts, CaptureProcessor.maxTries);
    expect(m.isStuck, isTrue);
    expect(m.error, isNotEmpty);
    expect(File(m.rawPath!).readAsBytesSync(), bytes);
    expect(CaptureProcessor.line, isNot(contains(id)));
    expect(File(Fe2Ahead.pathOf(m.rawPath!)).existsSync(), isFalse);

    // The next start, same version: left alone, and the clean-up spares the
    // original and the first exposure (but not a stray file).
    final stray = File('${paths.captureCacheDir.path}/stray.jpg')..writeAsStringSync('x');
    final again = processor();
    await again.recover(version: '1.0');
    await again.sweepOrphans();
    expect((await film.byId(id))!.isStuck, isTrue);
    expect(File(m.rawPath!).readAsBytesSync(), bytes);
    expect(File('${paths.captureCacheDir.path}/${id}_first.jpg').existsSync(), isTrue);
    expect(stray.existsSync(), isFalse);

    // An update that doesn't fix it: one try, still kept.
    final update = processor();
    await update.recover(version: '1.1');
    m = await until(id, (m) => m.status == MediaStatus.failed);
    expect(m.isStuck, isTrue);
    expect(File(m.rawPath!).readAsBytesSync(), bytes);

    // One that does.
    fixDeveloper();
    await processor().recover(version: '1.2');
    m = await until(id, (m) => m.isReady);
    expect(File(m.outputPath!).lengthSync(), greaterThan(1000));
    expect(m.rawPath, isNull);
  }, timeout: const Timeout(Duration(seconds: 90)));

  Future<MediaItem> insert(String id, {required int attempts}) async {
    final raw = File('${paths.captureCacheDir.path}/$id.jpg')..writeAsStringSync('not a photo');
    await film.insertProcessing(
      id: id,
      cameraId: 'portra400',
      kind: MediaKind.photo,
      fileName: '$id.JPG',
      rawPath: raw.path,
      capturedAt: DateTime.now(),
      readyAt: DateTime.now(),
      jobJson: '{"type":"photo"}',
    );
    await film.requeue(id, attempts: attempts);
    return (await film.byId(id))!;
  }

  test('a photo that takes the app down each time is set aside, not tried for ever', () async {
    final m = await insert('crash', attempts: CaptureProcessor.maxStarts);
    await processor().recover(version: '1.2');
    final after = (await film.byId('crash'))!;
    expect(after.isStuck, isTrue);
    expect(File(m.rawPath!).existsSync(), isTrue);
  });

  test('a photo whose original is really gone is just lost', () async {
    final m = await insert('gone', attempts: 0);
    File(m.rawPath!).deleteSync();
    await processor().recover(version: '1.2');
    final after = (await film.byId('gone'))!;
    expect(after.status, MediaStatus.failed);
    expect(after.isStuck, isFalse);
  });

  test('nothing but a finished print or the person deletes an original', () {
    // (the background worker has its own copy of the failure path)
    final src = File('lib/core/background/background_worker.dart').readAsStringSync();
    expect(BackgroundDarkroom.run, isNotNull);
    expect(RegExp(r'File\(raw\)\.delete\(\)').allMatches(src).length, 1);
    expect(src, contains('keepRaw: true'));
  });
}
