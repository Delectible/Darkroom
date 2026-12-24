import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;

import '../../features/cameras/domain/camera_catalog.dart';
import '../../features/cameras/domain/camera_spec.dart';
import '../db/app_database.dart';
import '../app_info.dart';
import '../device/heat.dart';
import '../diagnostics/develop_pace.dart';
import '../diagnostics/develop_stats.dart';
import '../db/media_repository.dart';
import '../db/party_shots.dart';
import '../paths/app_paths.dart';
import '../settings/settings_repository.dart';
import 'crop_math.dart';
import 'develop_heartbeat.dart';
import 'due_gate.dart';
import 'film/film_profile.dart';
import 'filter_glass.dart';
import '../device/white_balance.dart';
import 'fe2/fe2_engine.dart';
import 'fe2/fe2_jank.dart';
import 'fe2/fe2_photo.dart';
import 'isolate_jobs.dart';
import 'photo_pipeline.dart';
import 'video_pipeline.dart';

/// Snapshot of the user-facing settings at the moment of capture.
class CaptureContext {
  const CaptureContext({
    required this.spec,
    required this.aspect,
    required this.previewAspect,
    required this.flash,
    required this.timestamp,
    required this.global,
    this.rotationTurns = 0,
    this.grain = GrainStrength.normal,
    this.exposureComp = 0,
    this.lens = LensKind.standard,
    this.glass,
    this.leak = false,
    this.colorFx = ColorFx.none,
    this.slow = false,
    this.partyId,
  });

  /// The Party Roll event the shot goes to (lib/features/party), or null
  /// for the person's own.
  final String? partyId;

  /// The camera's special at the shutter: a light leak (stills), the
  /// colour effect (digital stills), slow motion (video).
  final bool leak;
  final ColorFx colorFx;
  final bool slow;

  /// Exposure compensation at the shutter (stops).
  final double exposureComp;

  /// The lens on the camera (film).
  final LensKind lens;

  /// The Colour filter lens's glass (only with that lens).
  final FilterGlass? glass;

  final CameraSpec spec;
  final AspectRatioOption aspect;
  final double previewAspect;
  final FlashSetting flash;
  final bool timestamp;
  final GlobalSettings global;

  /// Physical device orientation at the shutter, as clockwise quarter turns.
  final int rotationTurns;

  /// Film stocks: grain strength from settings.
  final GrainStrength grain;
}

/// Owns the capture -> processed-file lifecycle.
///
///  1. The plugin's capture file is *moved* (not copied) into our private
///     capture cache and a `processing` row is written. From this point the
///     shot survives an app kill.
///  2. Jobs run a few at a time (half the cores, soonest due first) in
///     background isolates (stills) or FFmpeg's native threads (video).
///  3. On success the row flips to `ready` (which also nulls raw_path in the
///     same UPDATE), and only then is the un-filtered file deleted.
///  4. On launch, `recover()` resumes interrupted jobs and `sweepOrphans()`
///     purges any cache file no row references (e.g. a crash between 3a
///     and 3b).
///  5. A shot that won't develop is set aside with its original ("stuck at
///     the lab") and tried again once after each app update, or when asked.
///     The original only goes when the print is made or thrown away.
class CaptureProcessor {
  /// A shot just went into a Party Roll (its id, when): the party counts it
  /// at once, before it's developed or sent (PartyNotifier.taken).
  static void Function(String partyId, String shotId, DateTime takenAt)? onPartyShot;

  CaptureProcessor({
    required this.paths,
    required this.db,
    required this.film,
    required this.sdCard,
    required this.party,
    required this.onFilmQueueChanged,
    this.onDeveloped,
    this.onPartyShotReady,
  });

  final AppPaths paths;
  final AppDatabase db;
  final MediaRepository film;
  final MediaRepository sdCard;

  /// Party Roll shots: developed at once (the event's reveal is the wait),
  /// kept apart, then uploaded (PartyUploader, told by [onPartyShotReady]).
  final PartyShots party;
  final void Function()? onPartyShotReady;

  /// Lets the darkroom re-arm notifications when prints are added/finished.
  final Future<void> Function() onFilmQueueChanged;

  /// Each film shot this run developed, for the Debug stats.
  final void Function(DevelopSample sample)? onDeveloped;

  /// Waiting jobs with when their shot is due out of the darkroom.
  final _queue = <(DateTime, Future<void> Function())>[];
  final _inFlightRaw = <String>{};

  /// Shots whose Film Engine 2 front was done at capture and is waiting
  /// beside the raw (Fe2Ahead); at most [aheadMax] (~20 MB each).
  final _ahead = <String>{};
  static const aheadMax = 6;
  final _aheadLine = DueGate();
  int _workers = 0;
  Timer? _beat;

  /// Shots developed side by side: half the phone's cores (at most 4, for
  /// memory: each full-size print holds a few hundred MB while it forms),
  /// fewer on phones with little RAM (DeviceMemory, at launch).
  static final int coreWorkers = (Platform.numberOfProcessors ~/ 2).clamp(1, 4);
  static int maxWorkers = coreWorkers;

  /// Side by side right now: fewer while the phone is warm.
  static int get workersNow => Heat.now.jobs(maxWorkers);

  /// Tries that fail before a shot is set aside, and starts (the app being
  /// closed mid-print counts as one) before it's no longer picked up at
  /// launch: it may be what takes the app down.
  static const maxTries = 3;
  static const maxStarts = 6;

  /// Film shots in the lab's line now, by id (DevelopPace: the board's
  /// "Ready in about...").
  static final line = <String, PaceJob>{};

  /// Shots developing right now, and waiting.
  int get busy => _workers;
  int get waiting => _queue.length;

  /// Number of captures waiting for / in processing (drives a UI spinner).
  final ValueNotifier<int> pending = ValueNotifier<int>(0);

  final _rnd = math.Random();

  String _newId() {
    final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final r = _rnd.nextInt(1 << 32).toRadixString(36).padLeft(7, '0');
    return '$t$r';
  }

  MediaRepository _repoFor(CaptureContext ctx) =>
      ctx.partyId != null ? party : (ctx.spec.mode == AppMode.film ? film : sdCard);

  Directory _outDir(CaptureContext ctx) => ctx.partyId != null
      ? paths.partyDir
      : (ctx.spec.mode == AppMode.film ? paths.filmDir : paths.sdCardDir);

  /// The row's extra columns (a party shot's event).
  Map<String, Object?> _extra(CaptureContext ctx) =>
      ctx.partyId == null ? const {} : PartyShots.rowFor(ctx.partyId!);

  Future<String> _moveIntoCache(String captured, String id, String ext) async {
    final dest = p.join(paths.captureCacheDir.path, '$id$ext');
    try {
      await File(captured).rename(dest);
    } on FileSystemException {
      // Different filesystem (rare): copy, then delete the plugin's temp file.
      await File(captured).copy(dest);
      await File(captured).delete();
    }
    return dest;
  }

  Future<String> _fileName(CameraSpec spec, MediaKind kind) async {
    final prefix = kind == MediaKind.photo ? spec.photoPrefix : spec.videoPrefix;
    if (spec.mode == AppMode.film && kind == MediaKind.video) {
      final n = await db.nextCounter('reel');
      return '$prefix${n.toString().padLeft(3, '0')}.MP4';
    }
    final n = await db.nextCounter(spec.mode == AppMode.film ? spec.roll.counter : prefix);
    if (spec.mode == AppMode.film) {
      final r = spec.roll;
      final frame = ((n - 1) % r.frames) + 1;
      final roll = ((n - 1) ~/ r.frames) + 1;
      return '${r.prefix}${roll.toString().padLeft(3, '0')}_${frame.toString().padLeft(2, '0')}'
          '${kind == MediaKind.photo ? '.JPG' : '.MP4'}';
    }
    final digits = 8 - prefix.length;
    return '$prefix${(n % math.pow(10, digits).toInt()).toString().padLeft(digits, '0')}'
        '${kind == MediaKind.photo ? '.JPG' : '.MP4'}';
  }

  Future<String> _uniqueOutput(Directory dir, String name, String id, CameraSpec spec) async {
    if (spec.mode == AppMode.film) {
      return p.join(dir.path, '$id${p.extension(name).toLowerCase()}');
    }
    var candidate = p.join(dir.path, name);
    if (await File(candidate).exists()) {
      candidate = p.join(dir.path, '${p.basenameWithoutExtension(name)}_$id${p.extension(name)}');
    }
    return candidate;
  }

  DateTime _readyAt(CaptureContext ctx, DateTime now) =>
      ctx.partyId == null && ctx.spec.mode == AppMode.film && ctx.global.darkroomEnabled
      ? now.add(ctx.spec.developTime)
      : now;

  /// A party shot's file name (no frame number: the person's own rolls keep
  /// counting as they were).
  Future<String> _nameFor(CaptureContext ctx, MediaKind kind, String id) async => ctx.partyId == null
      ? await _fileName(ctx.spec, kind)
      : 'PARTY_${id.toUpperCase()}${kind == MediaKind.photo ? '.JPG' : '.MP4'}';

  /// Queues a still. Returns as soon as the capture is safely persisted.
  /// [prepare] runs on the queued capture (its path in the cache) before
  /// it's developed: a double exposure blends its first exposure in there,
  /// while the shot is already in the darkroom.
  Future<String> enqueuePhoto(
    String capturedPath,
    CaptureContext ctx, {
    Future<void> Function(String raw)? prepare,
    (String, LensKind)? firstExposure,
  }) async {
    final id = _newId();
    final now = DateTime.now();
    final spec = ctx.spec;
    final raw = await _moveIntoCache(capturedPath, id, '.jpg');
    _inFlightRaw.add(raw);
    // a multiple exposure's held first frame comes along with it
    final first = firstExposure == null
        ? null
        : await _moveIntoCache(firstExposure.$1, '${id}_first', '.jpg');
    final fileName = await _nameFor(ctx, MediaKind.photo, id);
    final outDir = _outDir(ctx);
    // Film Engine 2: the light, from the phone's white balance
    final fe2 = Fe2Engine.mode != Fe2Mode.off && Fe2App.stockFor(spec.id) != null;
    final light = fe2 ? await WhiteBalance.light() : null;
    final job = PhotoJob(
      id: id,
      cameraId: spec.id,
      rawPath: raw,
      outputPath: await _uniqueOutput(outDir, fileName, id, spec),
      thumbPath: p.join(paths.thumbsDir.path, '$id.jpg'),
      aspect: ctx.aspect,
      previewAspect: ctx.previewAspect,
      flash: ctx.flash,
      timestamp: ctx.timestamp,
      capturedAtMs: now.millisecondsSinceEpoch,
      rotationTurns: ctx.rotationTurns,
      grain: ctx.grain,
      exposureComp: ctx.exposureComp,
      lens: ctx.lens,
      glass: ctx.glass,
      fe2: fe2,
      light: light,
      leak: ctx.leak,
      colorFx: ctx.colorFx,
      firstPath: first,
      firstLens: firstExposure?.$2 ?? LensKind.standard,
      // (never for a party shot: nobody sees those before the reveal)
      originalCopyPath: ctx.global.saveOriginalCopy && ctx.partyId == null
          ? p.join(paths.captureCacheDir.path, '${id}_original.jpg')
          : null,
    );
    final repo = _repoFor(ctx);
    await repo.insertProcessing(
      id: id,
      cameraId: spec.id,
      kind: MediaKind.photo,
      fileName: fileName,
      rawPath: raw,
      capturedAt: now,
      readyAt: _readyAt(ctx, now),
      jobJson: jsonEncode({'type': 'photo', ...job.toJson()}),
      extra: _extra(ctx),
    );
    if (ctx.partyId != null) onPartyShot?.call(ctx.partyId!, id, now);
    if (identical(repo, film)) unawaited(onFilmQueueChanged());
    final ready = prepare?.call(raw).catchError((Object _) {});
    // the darkroom's picture while it develops: lens and exposures in; for
    // Film Engine 2 from the same decode as its front, done now too and
    // kept for the print's turn (Fe2Ahead; a few at a time, they're big)
    final previewed = Future(() async {
      await ready;
      final pace = line[id];
      if (job.fe2 && _ahead.length < aheadMax) {
        _ahead.add(id);
        try {
          final json = await Fe2Engine.packJson();
          // one at a time: a burst of shots shouldn't crowd the cores
          final ok = await _aheadLine.run(DateTime.now(), () {
            pace?.aheadStarted = DateTime.now();
            return fe2AheadInIsolate(job, json, decode: Fe2Engine.decodeAsk);
          });
          if (ok) {
            if (pace != null) DevelopPace.addAhead(pace, DateTime.now());
            pace?.ahead = false;
            return;
          }
        } on Object {
          // the usual preview; the front runs at the print's turn
        }
        _ahead.remove(id);
      }
      pace?.ahead = false;
      await previewInIsolate(job, decode: Fe2Engine.decodeAsk);
    }).catchError((Object _) {});
    unawaited(previewed);
    final due = _readyAt(ctx, now);
    if (ctx.spec.mode == AppMode.film) {
      final pace = _inLine(id, spec.id, due)..ahead = job.fe2 && _ahead.length < aheadMax;
      final all = line.values.toList();
      pace.guess = DevelopPace.finishes(all, slots: Fe2Engine.atOnce, now: now)?[all.indexOf(pace)];
      // (the work alone, not its film timer)
      if (pace.guess == due) pace.guess = null;
    }
    _enqueue(due, () async {
      await ready;
      await previewed;
      await _runPhoto(repo, job, due: due);
    });
    return id;
  }

  /// Queues a recorded clip.
  Future<String> enqueueVideo(
    String capturedPath,
    CaptureContext ctx, {
    required DateTime startedAt,
    required Duration duration,
    List<double> zoomTrack = const [],
    int batteryBars = 3,
  }) async {
    final id = _newId();
    final now = DateTime.now();
    final spec = ctx.spec;
    final ext = p.extension(capturedPath).isEmpty ? '.mp4' : p.extension(capturedPath);
    final raw = await _moveIntoCache(capturedPath, id, ext);
    _inFlightRaw.add(raw);
    final fileName = await _nameFor(ctx, MediaKind.video, id);
    final outDir = _outDir(ctx);
    final job = VideoJob(
      id: id,
      cameraId: spec.id,
      rawPath: raw,
      outputPath: await _uniqueOutput(outDir, fileName, id, spec),
      thumbPath: p.join(paths.thumbsDir.path, '$id.jpg'),
      workDir: p.join(paths.captureCacheDir.path, 'work_$id'),
      aspect: ctx.aspect,
      previewAspect: ctx.previewAspect,
      timestamp: ctx.timestamp,
      capturedAtMs: startedAt.millisecondsSinceEpoch,
      durationMs: duration.inMilliseconds,
      rotationTurns: ctx.rotationTurns,
      grain: ctx.grain,
      zoomTrack: zoomTrack,
      batteryBars: batteryBars,
      slow: ctx.slow,
      lens: ctx.lens,
      glass: ctx.glass,
    );
    final repo = _repoFor(ctx);
    await repo.insertProcessing(
      id: id,
      cameraId: spec.id,
      kind: MediaKind.video,
      fileName: fileName,
      rawPath: raw,
      capturedAt: startedAt,
      readyAt: _readyAt(ctx, now),
      jobJson: jsonEncode({'type': 'video', ...job.toJson()}),
      extra: _extra(ctx),
    );
    if (ctx.partyId != null) onPartyShot?.call(ctx.partyId!, id, startedAt);
    if (identical(repo, film)) unawaited(onFilmQueueChanged());
    if (spec.mode == AppMode.film) _inLine(id, spec.id, _readyAt(ctx, now), clipMs: job.durationMs);
    _enqueue(_readyAt(ctx, now), () => _runVideo(repo, job));
    return id;
  }

  static PaceJob _inLine(String id, String cameraId, DateTime due, {int? clipMs}) => line[id] = clipMs == null
      ? PaceJob(cameraId, due)
      : PaceJob('$cameraId:clip', due, units: math.max(1, clipMs / 1000));

  void _enqueue(DateTime due, Future<void> Function() task) {
    _queue.add((due, task));
    if (_workers < workersNow) unawaited(_drain());
    pending.value = _queue.length + _workers;
    _syncBeat();
  }

  /// Tells the Android background worker the app is developing (and when it
  /// stops), DevelopHeartbeat.
  void _syncBeat() {
    final busy = _workers > 0 || _queue.isNotEmpty;
    if (busy && _beat == null) {
      DevelopHeartbeat.beat(paths);
      _beat = Timer.periodic(DevelopHeartbeat.every, (_) => DevelopHeartbeat.beat(paths));
    } else if (!busy && _beat != null) {
      _beat!.cancel();
      _beat = null;
      DevelopHeartbeat.stop(paths);
    }
  }

  Future<void> _drain() async {
    _workers++;
    try {
      // (warmer than when this one started: the others go on)
      while (_queue.isNotEmpty && _workers <= workersNow) {
        // Soonest out of the darkroom first (an instant print before a
        // roll's 5-minute frame), first come first served on a tie.
        var next = 0;
        for (var i = 1; i < _queue.length; i++) {
          if (_queue[i].$1.isBefore(_queue[next].$1)) next = i;
        }
        final task = _queue.removeAt(next).$2;
        pending.value = _queue.length + _workers;
        try {
          await task();
        } catch (e, st) {
          debugPrint('Capture job crashed: $e\n$st');
        }
        await Heat.read();
        // (cooled down: back to as many as before)
        if (_queue.length > 1 && _workers < workersNow) unawaited(_drain());
      }
    } finally {
      _workers--;
      pending.value = _queue.length + _workers;
      _syncBeat();
    }
  }

  Future<void> _runPhoto(MediaRepository repo, PhotoJob job, {bool resumed = false, DateTime? due}) async {
    final started = DateTime.now();
    try {
      await repo.bumpAttempts(job.id);
      // Heavy lifting (decode, crop, grade, grain, encode) never touches the
      // UI isolate.
      final PhotoResult r;
      final pace = line[job.id];
      if (job.fe2) {
        r = await Fe2Engine.develop(job, due: due, onStart: () => pace?.started = DateTime.now(), pace: pace);
      } else {
        pace?.started = DateTime.now();
        // (Debug: the Film Engine 2 report counts slow frames here too)
        final j = Fe2Jank.start('old engine');
        try {
          r = await renderPhotoInIsolate(job, decode: Fe2Engine.decodeAsk);
        } finally {
          Fe2Jank.end(j);
        }
      }
      await repo.markReady(
        id: job.id,
        outputPath: job.outputPath,
        thumbPath: job.thumbPath,
        width: r.width,
        height: r.height,
        bytes: r.bytes,
      );
      if (line.remove(job.id) case final done?) DevelopPace.add(done, DateTime.now());
      if (!resumed) unawaited(_record(repo, job.id, started));
      if (identical(repo, party)) onPartyShotReady?.call();
      await _deleteQuietly(job.rawPath);
      await _deleteQuietly(PhotoJob.previewPathOf(job.rawPath));
      await _deleteQuietly(Fe2Ahead.pathOf(job.rawPath));
      if (job.firstPath != null) await _deleteQuietly(job.firstPath!);
      if (r.originalCopyPath != null) {
        await _saveOriginalToGallery(r.originalCopyPath!);
      }
    } catch (e) {
      await _handleFailure(repo, job.id, job.rawPath, e, retry: () => _runPhoto(repo, job, due: due));
    } finally {
      _inFlightRaw.remove(job.rawPath);
      _ahead.remove(job.id);
      if (identical(repo, film)) unawaited(onFilmQueueChanged());
    }
  }

  Future<void> _runVideo(MediaRepository repo, VideoJob job, {bool resumed = false}) async {
    final started = DateTime.now();
    try {
      await repo.bumpAttempts(job.id);
      line[job.id]?.started = DateTime.now();
      final r = await VideoPipeline.run(job);
      await repo.markReady(
        id: job.id,
        outputPath: job.outputPath,
        thumbPath: job.thumbPath,
        width: r.width,
        height: r.height,
        bytes: r.bytes,
        durationMs: job.durationMs,
      );
      if (line.remove(job.id) case final done?) DevelopPace.add(done, DateTime.now());
      if (!resumed) unawaited(_record(repo, job.id, started));
      if (identical(repo, party)) onPartyShotReady?.call();
      await _deleteQuietly(job.rawPath);
    } catch (e) {
      await _handleFailure(repo, job.id, job.rawPath, e, retry: () => _runVideo(repo, job));
    } finally {
      _inFlightRaw.remove(job.rawPath);
      if (identical(repo, film)) unawaited(onFilmQueueChanged());
    }
  }

  /// Film shots with a darkroom timer feed the Debug stats.
  Future<void> _record(MediaRepository repo, String id, DateTime started) async {
    final cb = onDeveloped;
    if (cb == null || !identical(repo, film)) return;
    final finished = DateTime.now();
    try {
      final item = await repo.byId(id);
      if (item == null || !item.readyAt.isAfter(item.capturedAt)) return;
      cb(
        DevelopSample(
          capturedAt: item.capturedAt,
          readyAt: item.readyAt,
          started: started,
          finished: finished,
          queued: _queue.length,
        ),
      );
    } catch (e) {
      debugPrint('Develop stats: $e');
    }
  }

  /// A job gets [maxTries] in total (counted in the DB, so they also span
  /// app restarts), then it's set aside with its original kept: 2.6.9 threw
  /// the originals away and lost every shot to a mistake of ours.
  Future<void> _handleFailure(
    MediaRepository repo,
    String id,
    String raw,
    Object e, {
    required Future<void> Function() retry,
  }) async {
    debugPrint('Processing $id failed: $e');
    final item = await repo.byId(id);
    line[id]?.started = null;
    // (made at capture and read back: if it's what's wrong, start afresh)
    await _deleteQuietly(Fe2Ahead.pathOf(raw));
    if (item == null || !File(raw).existsSync()) {
      line.remove(id);
      await repo.markFailed(id, e.toString());
      return;
    }
    if (item.attempts >= maxTries) {
      line.remove(id);
      await repo.markFailed(id, e.toString(), keepRaw: true);
      return;
    }
    // Transient (e.g. low memory while the camera is busy): back off, retry.
    Timer(Duration(seconds: 2 * item.attempts), () {
      _inFlightRaw.add(raw);
      _enqueue(item.readyAt, retry);
    });
  }

  Future<void> _saveOriginalToGallery(String path) async {
    try {
      final ok = await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true);
      if (ok) await Gal.putImage(path, album: 'Darkroom Originals');
    } catch (e) {
      debugPrint('Could not save original: $e');
    } finally {
      await _deleteQuietly(path);
    }
  }

  static Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } on FileSystemException catch (e) {
      debugPrint('Could not delete $path: $e');
    }
  }

  /// Resumes jobs interrupted by an app kill, and after an app update the
  /// stuck ones too, once. Call once at startup.
  Future<void> recover({String version = AppInfo.version}) async {
    final updated = await db.getValue(_stuckKey) != version;
    if (updated) await db.setValue(_stuckKey, version);
    for (final repo in [film, sdCard, party]) {
      final stuck = updated ? await repo.stuck() : const <MediaItem>[];
      for (final item in await repo.processing()) {
        if (item.attempts >= maxStarts && File(item.rawPath ?? '').existsSync()) {
          await repo.markFailed(
            item.id,
            item.error ?? 'Never finished: the app closed each time it was developing',
            keepRaw: true,
          );
          continue;
        }
        await _resume(repo, item);
      }
      for (final item in stuck) {
        await retry(repo, item);
      }
    }
  }

  static const _stuckKey = 'stuck.triedOn';

  /// One more try for a stuck shot; if that fails (or takes the app down)
  /// it's set aside again.
  Future<void> retry(MediaRepository repo, MediaItem item) async {
    // (from the photo itself, not what was read ahead at capture)
    if (item.rawPath case final raw?) await _deleteQuietly(Fe2Ahead.pathOf(raw));
    await repo.requeue(item.id, attempts: maxStarts - 1);
    await _resume(repo, item);
  }

  Future<void> _resume(MediaRepository repo, MediaItem item) async {
    final raw = item.rawPath;
    final jobJson = item.job;
    if (raw == null || jobJson == null || !File(raw).existsSync()) {
      await repo.markFailed(item.id, 'Capture file missing after restart');
      return;
    }
    _inFlightRaw.add(raw);
    final map = jsonDecode(jobJson) as Map<String, Object?>;
    final film = specFor(item).mode == AppMode.film;
    if (map['type'] == 'video') {
      final job = VideoJob.fromJson(map);
      if (film) _inLine(item.id, item.cameraId, item.readyAt, clipMs: job.durationMs);
      _enqueue(item.readyAt, () => _runVideo(repo, job, resumed: true));
    } else {
      final job = PhotoJob.fromJson(map);
      if (film) _inLine(item.id, item.cameraId, item.readyAt);
      _enqueue(item.readyAt, () => _runPhoto(repo, job, resumed: true, due: item.readyAt));
    }
  }

  /// Deletes capture-cache files no DB row references, stale `.part` files
  /// and failed rows' leftovers.
  Future<void> sweepOrphans() async {
    final referenced = {
      ...await film.referencedPaths(),
      ...await sdCard.referencedPaths(),
      ...await party.referencedPaths(),
      ..._inFlightRaw,
    };
    final dir = paths.captureCacheDir;
    if (!await dir.exists()) return;
    // (the ones being developed, and the stuck ones' originals)
    final raws = {
      ..._inFlightRaw,
      for (final f in referenced)
        if (p.isWithin(dir.path, f)) f,
    };
    await for (final e in dir.list()) {
      final path = e.path;
      if (referenced.contains(path)) continue;
      // A photo's first exposure and preview sit beside it.
      if (e is File &&
          raws.any((r) {
            final id = p.basenameWithoutExtension(r), name = p.basename(path);
            return name == '${id}_first.jpg' ||
                name == PhotoJob.previewPathOf(p.basename(r)) ||
                name == Fe2Ahead.pathOf(p.basename(r));
          })) {
        continue;
      }
      // Work dirs of in-flight video jobs are named after the job id.
      if (e is Directory && raws.any((r) => p.basename(path) == 'work_${p.basenameWithoutExtension(r)}')) {
        continue;
      }
      try {
        await e.delete(recursive: true);
      } on FileSystemException {
        // in use / already gone
      }
    }
    for (final d in [paths.filmDir, paths.sdCardDir, paths.thumbsDir, paths.partyDir]) {
      if (!await d.exists()) continue;
      await for (final e in d.list()) {
        if (e is File && e.path.endsWith('.part')) {
          await _deleteQuietly(e.path);
        }
      }
    }
  }

  /// Convenience for UIs that need the spec of a stored item.
  static CameraSpec specFor(MediaItem item) => CameraCatalog.byId(item.cameraId);
}
