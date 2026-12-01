import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// SQLite schema owner. Opened by the UI isolate *and* by the WorkManager
/// background isolate; sqflite shares the native connection per path, and
/// SQLite's own locking serialises writers, so both can use it safely.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static const _name = 'darkroom.db';
  static const _version = 6;

  static const filmTable = 'film_prints';
  static const sdTable = 'sd_card';

  /// Party Roll shots (lib/features/party): kept apart from the person's own
  /// prints, with where each upload stands (PartyShots).
  static const partyTable = 'party_shots';

  static Future<AppDatabase> open() async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, _name),
      version: _version,
      onConfigure: (db) async {
        // WAL lets the UI read while the background worker writes.
        await db.rawQuery('PRAGMA journal_mode=WAL');
        await db.execute('PRAGMA foreign_keys=ON');
      },
      onCreate: (db, version) async {
        final batch = db.batch();
        for (final table in [filmTable, sdTable]) {
          batch.execute(mediaTableSql(table));
          batch.execute('CREATE INDEX idx_${table}_status ON $table(status, ready_at)');
        }
        batch.execute('''
          CREATE TABLE camera_settings(
            camera_id TEXT PRIMARY KEY,
            aspect TEXT,
            timestamp INTEGER,
            grain TEXT
          )''');
        batch.execute('''
          CREATE TABLE app_settings(
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )''');
        _partyTable(batch);
        await batch.commit(noResult: true);
      },
      onUpgrade: (db, from, to) async {
        if (from < 2) {
          // v2: SD files can live on the card or on "C:" (moved off it), film
          // prints remember when they were saved, stocks have a grain setting.
          for (final table in [filmTable, sdTable]) {
            await db.execute("ALTER TABLE $table ADD COLUMN location TEXT NOT NULL DEFAULT 'sd'");
            await db.execute('ALTER TABLE $table ADD COLUMN saved_at INTEGER');
          }
          await db.execute('ALTER TABLE camera_settings ADD COLUMN grain TEXT');
        }
        if (from < 3) {
          // v3: instant prints carry a handwritten note.
          for (final table in [filmTable, sdTable]) {
            await db.execute('ALTER TABLE $table ADD COLUMN note TEXT');
          }
        }
        if (from < 4) {
          // v4: Party Roll shots, in a table of their own.
          final batch = db.batch();
          _partyTable(batch);
          await batch.commit(noResult: true);
        }
        if (from < 5) {
          // v5: prints saved from a Party Roll remember the event (the
          // Corkboard's "Event" filter). (A party table made just above has it.)
          for (final table in [filmTable, sdTable, if (from >= 4) partyTable]) {
            await db.execute('ALTER TABLE $table ADD COLUMN origin TEXT');
          }
        }
        if (from < 6) {
          // v6: ...and who took them. (A party table made just above has it.)
          for (final table in [filmTable, sdTable, if (from >= 4) partyTable]) {
            await db.execute('ALTER TABLE $table ADD COLUMN taken_by TEXT');
          }
        }
      },
    );
    return AppDatabase._(db);
  }

  /// A media table as it stands now (every column of every version), with
  /// [extra] columns after them.
  static String mediaTableSql(String table, {String extra = ''}) =>
      '''
            CREATE TABLE $table(
              id TEXT PRIMARY KEY,
              camera_id TEXT NOT NULL,
              kind TEXT NOT NULL,
              status TEXT NOT NULL,
              raw_path TEXT,
              output_path TEXT,
              thumb_path TEXT,
              file_name TEXT NOT NULL,
              width INTEGER,
              height INTEGER,
              bytes INTEGER,
              duration_ms INTEGER,
              captured_at INTEGER NOT NULL,
              ready_at INTEGER NOT NULL,
              notified INTEGER NOT NULL DEFAULT 0,
              seen INTEGER NOT NULL DEFAULT 0,
              job TEXT,
              attempts INTEGER NOT NULL DEFAULT 0,
              error TEXT,
              location TEXT NOT NULL DEFAULT 'sd',
              saved_at INTEGER,
              note TEXT,
              origin TEXT,
              taken_by TEXT$extra
            )''';

  /// The Party Roll shots: a media table plus the event each belongs to and
  /// its upload (waiting until the server confirms it by its checksum).
  static void _partyTable(Batch batch) {
    batch.execute(
      mediaTableSql(
        partyTable,
        extra: ''',
              party_id TEXT NOT NULL,
              upload_state TEXT NOT NULL DEFAULT 'waiting',
              upload_attempts INTEGER NOT NULL DEFAULT 0,
              next_try_at INTEGER,
              sha256 TEXT,
              sent_at INTEGER''',
      ),
    );
    batch.execute('CREATE INDEX idx_${partyTable}_upload ON $partyTable(upload_state, next_try_at)');
  }

  // ---- key/value helpers (app_settings) -----------------------------------

  Future<String?> getValue(String key) async {
    final rows = await db.query('app_settings', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setValue(String key, String value) =>
      db.insert('app_settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Atomically increments a named counter and returns the new value
  /// (used for DSC00001-style file numbering).
  Future<int> nextCounter(String key) => db.transaction((txn) async {
    final rows = await txn.query('app_settings', where: 'key = ?', whereArgs: ['counter.$key']);
    final next = rows.isEmpty ? 1 : int.parse(rows.first['value']! as String) + 1;
    await txn.insert('app_settings', {
      'key': 'counter.$key',
      'value': '$next',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return next;
  });
}
