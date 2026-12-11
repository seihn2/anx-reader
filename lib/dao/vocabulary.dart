import 'package:anx_reader/models/vocabulary_entry.dart';
import 'package:anx_reader/utils/get_path/databases_path.dart';
import 'package:anx_reader/utils/platform_utils.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart' as sqlite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

final vocabularyDao = VocabularyDao();

class VocabularyDao {
  static const _table = 'vocabulary';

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
        version: 1,
        onCreate: (db, _) => db.execute('''
          CREATE TABLE $_table (
            term_key TEXT NOT NULL,
            term TEXT NOT NULL,
            definition TEXT NOT NULL,
            reading TEXT NOT NULL,
            partOfSpeech TEXT NOT NULL,
            example TEXT NOT NULL,
            source TEXT NOT NULL,
            saved_at INTEGER NOT NULL,
            PRIMARY KEY (term_key, definition)
          )
        '''),
      ),
    );
  }

  Future<List<VocabularyEntry>> list() async {
    final db = await _open();
    final rows = await db.query(_table, orderBy: 'saved_at DESC, term_key');
    return rows.map(VocabularyEntry.fromMap).toList(growable: false);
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
