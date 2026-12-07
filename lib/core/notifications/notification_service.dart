import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../brand/app_look.dart';

/// Local notifications for the Darkroom.
///
/// Consolidation strategy: there is exactly ONE darkroom notification id.
/// Every time prints finish developing we *re-post the same id* with the
/// cumulative count of developed-but-unseen prints ("3 photos have finished
/// developing"), with `onlyAlertOnce` so updates replace the card silently
/// instead of stacking or buzzing again.
///
/// iOS cannot run our Dart code on a timer while suspended, so there the
/// future updates are pre-scheduled with zonedSchedule in coalesced batches
/// (one per ~minute window) grouped under one thread. Android, when exact
/// alarms are allowed ("Alarms & reminders"), pre-schedules just the next
/// batch ([scheduleNextDeveloped]) so it lands on time even while the phone
/// dozes; the background worker then re-posts it as [darkroomId].
class NotificationService {
  NotificationService(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;

  static const darkroomId = 4100;

  /// Android: the next batch, scheduled ahead (exact alarm). A separate id
  /// so cancelling the schedule never takes down a card already showing.
  static const _nextId = 4101;
  static const _iosBatchBase = 4200;
  static const _iosMaxBatches = 32;
  static const corkboardPayload = 'route:corkboard';

  /// Android notification channels are immutable once created, so the quiet
  /// version needs a new id (the old, buzzing 'darkroom' channel is deleted
  /// at start-up).
  static const _channelId = 'darkroom_quiet';
  static const _legacyChannelId = 'darkroom';

  /// The status-bar glyph follows the app icon picked (Look).
  static AndroidNotificationDetails get _android => AndroidNotificationDetails(
    _channelId,
    'Darkroom',
    channelDescription: 'Quietly tells you when film has finished developing.',
    importance: Importance.low, // shade + status bar only: no sound, no vibration
    priority: Priority.low,
    playSound: false,
    enableVibration: false,
    silent: true,
    onlyAlertOnce: true,
    category: AndroidNotificationCategory.status,
    groupKey: 'darkroom',
    icon: Look.notificationIcon,
  );

  static const _darwin = DarwinNotificationDetails(
    threadIdentifier: 'darkroom',
    presentBanner: false, // in foreground the app shows its own banner
    presentList: true,
    presentSound: false,
    interruptionLevel: InterruptionLevel.passive, // no sound, no vibration, no wake
  );

  static NotificationDetails get _details => NotificationDetails(android: _android, iOS: _darwin);

  Future<void> init({void Function(String? payload)? onTap}) async {
    InitializationSettings settings(String icon) => InitializationSettings(
      android: AndroidInitializationSettings(icon),
      iOS: const DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    try {
      await _plugin.initialize(
        settings: settings(Look.notificationIcon),
        onDidReceiveNotificationResponse: (r) => onTap?.call(r.payload),
      );
    } on PlatformException {
      // The glyph missing from the build (2.4.11 shipped with the new ones
      // shrunk away, res/raw/keep.xml): start anyway. This default is never
      // shown (every notification names its own glyph).
      await _plugin.initialize(
        settings: settings('@mipmap/ic_launcher'),
        onDidReceiveNotificationResponse: (r) => onTap?.call(r.payload),
      );
    }
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      try {
        await android?.deleteNotificationChannel(channelId: _legacyChannelId);
      } catch (_) {
        // never existed
      }
    }
  }

  /// Payload of the notification that cold-started the app, if any.
  Future<String?> launchPayload() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp ?? false) {
      return details!.notificationResponse?.payload;
    }
    return null;
  }

  Future<bool> requestPermission() async {
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? false;
    }
    if (Platform.isIOS) {
      final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      return await ios?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    }
    return false;
  }

  AndroidFlutterLocalNotificationsPlugin? get _androidPlugin => Platform.isAndroid
      ? _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      : null;

  /// Android 12+: whether the app may set exact alarms ("Alarms & reminders";
  /// on by default on 12 and 13, off on 14+ until the user allows it).
  /// Always true on older Android; false on iPhone (it has no such thing:
  /// its notifications are scheduled ahead and arrive on time anyway).
  Future<bool> canExactAlarms() async {
    final android = _androidPlugin;
    if (android == null) return false;
    try {
      return await android.canScheduleExactNotifications() ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens Android's "Alarms & reminders" page for the app; true if allowed
  /// when the user comes back.
  Future<bool> requestExactAlarms() async {
    final android = _androidPlugin;
    if (android == null) return false;
    try {
      if (await android.canScheduleExactNotifications() ?? false) return true;
      return await android.requestExactAlarmsPermission() ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Super 8 clips are "reels".
  @visibleForTesting
  static String developedMessage({required int photos, required int videos}) {
    const tail = 'finished developing in the Darkroom.';
    final total = photos + videos;
    if (total <= 1) return videos == 1 ? 'A reel has $tail' : 'A photo has $tail';
    if (videos == 0) return '$photos photos have $tail';
    if (photos == 0) return '$videos reels have $tail';
    String n(int c, String one) => c == 1 ? 'a $one' : '$c ${one}s';
    final head = n(photos, 'photo');
    return '${head[0].toUpperCase()}${head.substring(1)} and ${n(videos, 'reel')} have $tail';
  }

  /// Posts / updates the single consolidated darkroom notification.
  Future<void> showDeveloped({required int photos, required int videos}) async {
    if (photos + videos == 0) return;
    // (replaces the card the exact alarm posted, if it went off)
    if (Platform.isAndroid) await _plugin.cancel(id: _nextId);
    await _plugin.show(
      id: darkroomId,
      title: 'Darkroom',
      body: developedMessage(photos: photos, videos: videos),
      notificationDetails: _details,
      payload: corkboardPayload,
    );
  }

  Future<void> cancelDeveloped() async {
    await _plugin.cancel(id: darkroomId);
    if (Platform.isAndroid) await _plugin.cancel(id: _nextId);
  }

  /// Android with exact alarms: the next "finished developing" card, posted
  /// by the system at [at] even if the app is gone or the phone dozes.
  /// [photos]/[videos] are the cumulative counts it will show. A null [at]
  /// drops a schedule that hasn't gone off (never a card already showing).
  Future<void> scheduleNextDeveloped({DateTime? at, int photos = 0, int videos = 0}) async {
    if (!Platform.isAndroid) return;
    if (at == null || photos + videos == 0) {
      try {
        final pending = await _plugin.pendingNotificationRequests();
        if (pending.any((r) => r.id == _nextId)) await _plugin.cancel(id: _nextId);
      } on PlatformException {
        // nothing to drop
      }
      return;
    }
    try {
      await _plugin.zonedSchedule(
        id: _nextId,
        title: 'Darkroom',
        body: developedMessage(photos: photos, videos: videos),
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: corkboardPayload,
      );
    } on PlatformException catch (e) {
      // Exact alarms taken away meanwhile: the worker still announces it.
      debugPrint('Exact darkroom notification: $e');
    }
  }

  /// Prints finishing within a minute of the first go out as one batch,
  /// fired when the last of them is ready. Returns each batch's time and how
  /// many photos / reels it adds; [pending] must be sorted by ready time.
  static List<({DateTime at, int photos, int videos})> batches(
    List<({DateTime readyAt, bool isVideo})> pending, {
    int max = 1 << 30,
  }) {
    const window = Duration(seconds: 60);
    final out = <({DateTime at, int photos, int videos})>[];
    var i = 0;
    while (i < pending.length && out.length < max) {
      final start = pending[i].readyAt;
      var fireAt = start;
      var photos = 0, videos = 0;
      while (i < pending.length && pending[i].readyAt.difference(start) <= window) {
        fireAt = pending[i].readyAt;
        if (pending[i].isVideo) {
          videos++;
        } else {
          photos++;
        }
        i++;
      }
      out.add((at: fireAt, photos: photos, videos: videos));
    }
    return out;
  }

  /// iOS only: pre-schedules the cumulative updates for prints still in the
  /// developer. [readyTimes] must be sorted ascending; [alreadyUnseen] is
  /// the number of developed-but-unseen prints right now.
  Future<void> scheduleIosBatches({
    required List<({DateTime readyAt, bool isVideo})> pending,
    required int alreadyUnseenPhotos,
    required int alreadyUnseenVideos,
  }) async {
    if (!Platform.isIOS) return;
    for (var i = 0; i < _iosMaxBatches; i++) {
      await _plugin.cancel(id: _iosBatchBase + i);
    }
    if (pending.isEmpty) return;

    var photos = alreadyUnseenPhotos, videos = alreadyUnseenVideos;
    var batch = 0;
    for (final b in batches(pending, max: _iosMaxBatches)) {
      photos += b.photos;
      videos += b.videos;
      await _plugin.zonedSchedule(
        id: _iosBatchBase + batch,
        title: 'Darkroom',
        body: developedMessage(photos: photos, videos: videos),
        scheduledDate: tz.TZDateTime.from(b.at, tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: corkboardPayload,
      );
      batch++;
    }
  }

  // ---- Darkroom Party Roll -------------------------------------------------

  static const _partyBase = 4300;
  static const _partySlots = 30;

  /// `route:party:<event id>`: opens that event's info.
  static const partyPayloadPrefix = 'route:party:';

  /// Party Roll's reminders (PartyReminders): replaces any set before. Each
  /// is a time, a title and a line; the payload opens the event.
  Future<void> scheduleParty(
    List<({DateTime at, String title, String body, String eventId})> reminders,
  ) async {
    for (var i = 0; i < _partySlots; i++) {
      await _plugin.cancel(id: _partyBase + i);
    }
    final now = DateTime.now();
    var slot = 0;
    for (final r in reminders) {
      if (slot >= _partySlots || !r.at.isAfter(now)) continue;
      await _plugin.zonedSchedule(
        id: _partyBase + slot++,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: '$partyPayloadPrefix${r.eventId}',
      );
    }
  }
}
