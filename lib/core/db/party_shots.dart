import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'media_repository.dart';

/// A Party Roll shot waiting for its upload.
class PartyUpload {
  const PartyUpload({required this.item, required this.partyId, required this.attempts, this.sha256});

  final MediaItem item;
  final String partyId;
  final int attempts;
  final String? sha256;
}

/// The Party Roll shots (lib/features/party): the same rows as the person's
/// own prints, in a table of their own, so nothing here ever shows on their
/// Corkboard, in Darkroom 98 or on the widgets. Each shot also knows its
/// event and its upload: waiting until the server confirms it, then sent.
class PartyShots extends MediaRepository {
  PartyShots(super.db, super.paths) : super(table: AppDatabase.partyTable);

  /// The columns a new shot for [partyId] is written with (insertProcessing).
  static Map<String, Object?> rowFor(String partyId) => {'party_id': partyId};

  /// Developed shots still to send, the soonest due first; [now] skips the
  /// ones waiting out a back-off.
  Future<List<PartyUpload>> waiting(DateTime now) async {
    final rows = await sql.query(
      table,
      where: "upload_state = 'waiting' AND status = ? AND (next_try_at IS NULL OR next_try_at <= ?)",
      whereArgs: [MediaStatus.ready.name, now.millisecondsSinceEpoch],
      orderBy: 'captured_at ASC',
    );
    return [
      for (final r in rows)
        PartyUpload(
          item: itemFromRow(r),
          partyId: r['party_id']! as String,
          attempts: r['upload_attempts'] as int? ?? 0,
          sha256: r['sha256'] as String?,
        ),
    ];
  }

  /// When the next waiting shot is due (a back-off ending), if any.
  Future<DateTime?> nextTry() async {
    final rows = await sql.rawQuery(
      "SELECT MIN(next_try_at) AS t FROM $table WHERE upload_state = 'waiting' AND next_try_at IS NOT NULL",
    );
    final t = rows.first['t'] as int?;
    return t == null ? null : DateTime.fromMillisecondsSinceEpoch(t);
  }

  /// Shots not yet confirmed by the server (developing ones included), for
  /// one event or all.
  Future<int> unsent([String? partyId]) async {
    final rows = await sql.rawQuery(
      "SELECT COUNT(*) AS n FROM $table WHERE upload_state = 'waiting' AND status != ?"
      '${partyId == null ? '' : ' AND party_id = ?'}',
      [MediaStatus.failed.name, ?partyId],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Shots waiting to send, per party.
  Future<Map<String, int>> unsentByParty() async {
    final rows = await sql.rawQuery(
      "SELECT party_id, COUNT(*) AS n FROM $table WHERE upload_state = 'waiting' AND status != ? GROUP BY party_id",
      [MediaStatus.failed.name],
    );
    return {for (final r in rows) r['party_id']! as String: r['n']! as int};
  }

  /// Every shot taken for [partyId] on this phone.
  Future<int> countFor(String partyId) async {
    final rows = await sql.rawQuery('SELECT COUNT(*) AS n FROM $table WHERE party_id = ?', [partyId]);
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<void> rememberChecksum(String id, String sha256) =>
      sql.update(table, {'sha256': sha256}, where: 'id = ?', whereArgs: [id]);

  /// The server has [id] (and checked it).
  Future<void> markSent(String id, DateTime at) async {
    await sql.update(
      table,
      {'upload_state': 'sent', 'sent_at': at.millisecondsSinceEpoch, 'next_try_at': null},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyChanged();
  }

  /// A try failed: the next one waits until [next].
  Future<void> retryAt(String id, DateTime next) async {
    await sql.rawUpdate(
      'UPDATE $table SET upload_attempts = upload_attempts + 1, next_try_at = ? WHERE id = ?',
      [next.millisecondsSinceEpoch, id],
    );
    notifyChanged();
  }

  /// Every shot of [partyId] (to clear the event off the phone once its
  /// photos are no longer kept).
  Future<List<MediaItem>> shotsFor(String partyId) async {
    final rows = await sql.query(table, where: 'party_id = ?', whereArgs: [partyId]);
    return rows.map(itemFromRow).toList();
  }
}
