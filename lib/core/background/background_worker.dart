import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

import '../../features/darkroom/application/darkroom_engine.dart';
import '../db/app_database.dart';
import '../db/media_repository.dart';
import '../notifications/notification_service.dart';
import '../paths/app_paths.dart';
import '../processing/capture_processor.dart';
import '../processing/fe2/fe2_pack.dart';
import '../processing/isolate_jobs.dart';
import '../processing/photo_pipeline.dart';
import '../settings/settings_repository.dart';
import '../brand/app_look.dart';
import '../device/device_memory.dart';
import '../processing/develop_heartbeat.dart';

/// WorkManager wiring for the Darkroom on Android.
///
/// Each time a print is queued we register a one-off task that fires when the
/// next print is due. WorkManager persists it in its own database and
/// re-arms it after reboots, so it fires even if the app was swiped away or
/// the phone restarted. The worker announces what developed and chains the
/// next wake-up. Two alternating unique names are used so a running worker
/// never REPLACE-cancels itself when it schedules its successor.
class WorkmanagerDevelopScheduler implements DevelopWakeScheduler {
  const WorkmanagerDevelopScheduler({this.slot = 'a'});

  static const taskName = 'darkroom.develop';
  static const _uniquePrefix = 'darkroom.develop.';

  /// See [keepDeveloping].
  static const finishTask = 'darkroom.finish';

  /// The slot this scheduler writes to ('a' from the UI, the other slot from
  /// inside a running worker).
  final String slot;

  /// WorkManager's set-up, started after the app's first frame (main.dart)
  /// to keep it off the launch; null in the worker's own isolate.
  static Future<void>? ready;

  @override
  Future<void> wakeAt(DateTime? at) async {
    if (!Platform.isAndroid) return;
    await ready;
    final name = '$_uniquePrefix$slot';
    if (at == null) {
      await Workmanager().cancelByUniqueName(name);
      return;
    }
    var delay = at.difference(DateTime.now());
    if (delay.isNegative) delay = Duration.zero;
    await Workmanager().registerOneOffTask(
      name,
      taskName,
      // A couple of seconds of slack so the row is definitely "ready" when
      // the worker reads it.
      initialDelay: delay + const Duration(seconds: 2),
      existingWorkPolicy: ExistingWorkPolicy.replace,
      inputData: {'slot': slot},
    );
  }
}

/// Android freezes an app a few seconds after it leaves the screen, which
/// stopped a shot mid-development until its ready time (and it then came
/// out late). Called as the app goes to the background with shots still
/// developing: while a WorkManager task runs, Android keeps the process
/// awake, so the app finishes them now ([BackgroundDarkroom.finish]).
/// Expedited, so it starts at once even in doze (Android 12+; older Android
/// runs expedited work as a foreground service the plugin can't describe).
Future<void> keepDeveloping() async {
  if (!Platform.isAndroid) return;
  await WorkmanagerDevelopScheduler.ready;
  final expedited = (DeviceMemory.androidSdk ?? 0) >= 31;
  await Workmanager().registerOneOffTask(
    WorkmanagerDevelopScheduler.finishTask,
    WorkmanagerDevelopScheduler.finishTask,
    existingWorkPolicy: ExistingWorkPolicy.keep,
    expedited: expedited,
    outOfQuotaPolicy: expedited ? OutOfQuotaPolicy.runAsNonExpeditedWorkRequest : null,
  );
}

/// Entry point of the background isolate WorkManager spins up.
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task == WorkmanagerDevelopScheduler.finishTask) {
      try {
        WidgetsFlutterBinding.ensureInitialized();
        await BackgroundDarkroom.finish();
      } catch (e, st) {
        debugPrint('Darkroom finish failed: $e\n$st');
      }
      return true;
    }
    if (task != WorkmanagerDevelopScheduler.taskName) return true;
    try {
      WidgetsFlutterBinding.ensureInitialized();
      final slot = inputData?['slot'] == 'a' ? 'b' : 'a';
      await BackgroundDarkroom.run(nextSlot: slot);
      return true;
    } catch (e, st) {
      debugPrint('Darkroom worker failed: $e\n$st');
      return false; // WorkManager retries with backoff
    }
  });
}

class BackgroundDarkroom {
  const BackgroundDarkroom._();

  /// The app left the screen with shots developing ([keepDeveloping]): this
  /// task running keeps the process awake while the app develops them (and
  /// announces them itself). Only if the app is gone (killed, swiped away)
  /// with shots left are the film stills developed here, then announced and
  /// re-armed.
  static Future<void> finish() async {
    final paths = await AppPaths.resolve();
    // (WorkManager stops a task at 10 minutes)
    final until = DateTime.now().add(const Duration(minutes: 8));
    var app = await DevelopHeartbeat.check(paths);
    while (app == AppDeveloping.yes && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(DevelopHeartbeat.every);
      app = await DevelopHeartbeat.check(paths);
    }
    if (app == AppDeveloping.gone) await run(nextSlot: 'a');
  }

  static Future<void> run({required String nextSlot}) async {
    final db = await AppDatabase.open();
    final paths = await AppPaths.resolve();
    // (the notification glyph follows the app icon picked)
    Look.loadCopy(paths.supportDir);
    final film = MediaRepository(db, paths, table: AppDatabase.filmTable);
    final notifications = NotificationService(FlutterLocalNotificationsPlugin());
    await notifications.init();
    final engine = DarkroomEngine(
      film: film,
      notifications: notifications,
      settings: SettingsRepository(db),
      scheduler: WorkmanagerDevelopScheduler(slot: nextSlot),
    );

    // Finish any still that was interrupted mid-processing (app killed right
    // after the shutter). Videos are left for the next app launch: FFmpeg
    // transcodes can outlive a worker's execution window. Not while the app
    // is developing them itself (same process, thawed by this worker).
    final appWorking = await DevelopHeartbeat.appWorking(paths);
    for (final item in appWorking ? const <MediaItem>[] : await film.processing()) {
      if (item.isVideo || item.job == null) continue;
      // (it keeps taking the app down: left to the app, which sets it aside)
      if (item.attempts >= CaptureProcessor.maxStarts) continue;
      final raw = item.rawPath;
      if (raw == null || !File(raw).existsSync()) {
        await film.markFailed(item.id, 'Capture file missing');
        continue;
      }
      final map = jsonDecode(item.job!) as Map<String, Object?>;
      final job = PhotoJob.fromJson(map);
      try {
        await film.bumpAttempts(item.id);
        // (Film Engine 2 on the CPU: no GPU in the background)
        final r = job.fe2 ? await _fe2(job) : await renderPhotoInIsolate(job);
        await film.markReady(
          id: item.id,
          outputPath: job.outputPath,
          thumbPath: job.thumbPath,
          width: r.width,
          height: r.height,
          bytes: r.bytes,
        );
        // The un-filtered original can only be saved to the gallery from the
        // UI (permission prompt); in the background we just purge it.
        final orig = r.originalCopyPath;
        if (orig != null) {
          try {
            await File(orig).delete();
          } on FileSystemException {
            // already gone
          }
        }
        await File(raw).delete();
      } catch (e) {
        if (item.attempts >= 2) {
          await film.markFailed(item.id, e.toString(), keepRaw: true);
        }
      }
    }

    await engine.announceDeveloped(foreground: false);
    await engine.reschedule();
  }
}

Future<PhotoResult> _fe2(PhotoJob job) async {
  final String json;
  try {
    json = await rootBundle.loadString(Fe2Pack.asset);
  } catch (_) {
    return renderPhotoInIsolate(job);
  }
  return fe2RunInIsolate(job, json);
}
