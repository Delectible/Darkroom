import '../../../core/notifications/notification_service.dart';
import '../domain/party_event.dart';
import '../presentation/party_text.dart';

/// Party Roll's reminders, all set on the phone (nothing from a server):
/// the party opening, the party ending, and the photos being ready. Set
/// again whenever the events change; a removed or left event has none.
abstract final class PartyReminders {
  static List<({DateTime at, String title, String body, String eventId})> forEvents(List<PartyEvent> events) {
    final now = DateTime.now();
    final out = <({DateTime at, String title, String body, String eventId})>[];
    for (final e in events) {
      if (e.removed) continue;
      if (e.startsAt.isAfter(now)) {
        out.add((
          at: e.startsAt,
          title: '${e.name} is open',
          body: 'Your shots go to the party now. Have fun!',
          eventId: e.id,
        ));
      }
      if (e.endsAt.isAfter(now)) {
        out.add((
          at: e.endsAt,
          title: '${e.name} is over',
          body: e.reveal == PartyReveal.instant
              ? 'Thanks for shooting! The last photos are developing.'
              : 'Thanks for shooting! Photos will be available ${PartyText.when(e.revealAt, e.endsAt)}.',
          eventId: e.id,
        ));
      }
      if (e.reveal == PartyReveal.morningAfter && e.revealAt.isAfter(now)) {
        out.add((
          at: e.revealAt,
          title: 'The photos are ready',
          body: 'See everyone\'s photos from ${e.name}.',
          eventId: e.id,
        ));
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  static Future<void> schedule(NotificationService service, List<PartyEvent> events) async {
    try {
      await service.scheduleParty(forEvents(events));
    } catch (_) {
      // (no notifications here: the app still works)
    }
  }
}
