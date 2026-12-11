import 'package:anx_reader/models/vocabulary_entry.dart';
import 'package:anx_reader/utils/get_path/databases_path.dart';
import 'package:anx_reader/utils/platform_utils.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart' as sqlite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

final vocabularyDao = VocabularyDao();

class VocabularyDao {
  static const _table = 'vocabulary';

  Future<void> _createTable(sqlite.Database db) => db.execute('''
    CREATE TABLE $_table (
      language TEXT NOT NULL DEFAULT 'und',
      term_key TEXT NOT NULL,
      term TEXT NOT NULL,
      definition TEXT NOT NULL,
      reading TEXT NOT NULL,
      partOfSpeech TEXT NOT NULL,
      example TEXT NOT NULL,
      source TEXT NOT NULL,
      saved_at INTEGER NOT NULL,
      PRIMARY KEY (language, term_key, definition)
    )
  ''');

  Future<sqlite.Database> _open() async {
    final directory = await getAnxDataBasesPath();
    final factory = switch (AnxPlatform.type) {
      AnxPlatformEnum.android ||
      AnxPlatformEnum.ohos ||
      AnxPlatformEnum.macos => sqlite.databaseFactory,
      AnxPlatformEnum.ios ||
      AnxPlatformEnum.windows ||
      AnxPlatformEnum.linux => ffi.databaseFactoryFfi,
    };
    return factory.openDatabase(
      path.join(directory, 'vocabulary.db'),
      options: sqlite.OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) => _createTable(db),
        onUpgrade: (db, from, _) async {
          if (from >= 2) return;
          await db.execute('ALTER TABLE $_table RENAME TO vocabulary_v1');
          await _createTable(db);
          const columns =
              'term_key, term, definition, reading, partOfSpeech, example, source, saved_at';
          await db.execute('''
            INSERT INTO $_table ($columns) SELECT $columns FROM vocabulary_v1
          ''');
          await db.execute('DROP TABLE vocabulary_v1');
        },
      ),
    );
  }

  Future<List<VocabularyEntry>> list() async {
    final db = await _open();
    final rows = await db.query(_table, orderBy: 'saved_at DESC, term_key');
    return rows.map(VocabularyEntry.fromMap).toList(growable: false);
  }

  Future<void> updateLanguage(VocabularyEntry entry, String language) async {
    final db = await _open();
    await db.update(
      _table,
      {'language': VocabularyEntry.languageCode(language)},
      where: 'language = ? AND term_key = ? AND definition = ?',
      whereArgs: [entry.language, entry.termKey, entry.definition],
    );
  }

  Future<void> saveAll(
    Iterable<VocabularyEntry> entries,
    String source, {
    bool includeEntrySource = false,
  }) async {
    final db = await _open();
    final batch = db.batch();
    final savedAt = DateTime.now().millisecondsSinceEpoch;
    for (final entry in entries) {
      batch.insert(_table, {
        'language': VocabularyEntry.languageCode(entry.language),
        'term_key': entry.termKey,
        'term': entry.term,
        'definition': entry.definition,
        'reading': entry.reading,
        'partOfSpeech': entry.partOfSpeech,
        'example': entry.example,
        'source': [
          if (source.isNotEmpty) source,
          if (includeEntrySource && entry.source.isNotEmpty) entry.source,
        ].join(' · '),
        'saved_at': savedAt,
      }, conflictAlgorithm: sqlite.ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }
}
