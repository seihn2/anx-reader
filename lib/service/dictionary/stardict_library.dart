import 'dart:typed_data';
import 'dart:convert';
import 'package:html/parser.dart' as html;
import 'mdict_import.dart';
import 'dart:io';

import 'package:anx_reader/models/vocabulary_entry.dart';
import 'package:anx_reader/utils/get_path/databases_path.dart';
import 'package:anx_reader/utils/platform_utils.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart' as sqlite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:uuid/uuid.dart';

import 'stardict_format.dart';
import 'stardict_import.dart';

final starDictLibrary = StarDictLibrary(
  directory: () async => path.join(await getAnxDataBasesPath(), 'stardict'),
  factory: switch (AnxPlatform.type) {
    AnxPlatformEnum.android ||
    AnxPlatformEnum.macos ||
    AnxPlatformEnum.ohos =>
      sqlite.databaseFactory,
    AnxPlatformEnum.ios ||
    AnxPlatformEnum.linux ||
    AnxPlatformEnum.windows =>
      ffi.databaseFactoryFfi,
  },
);

typedef InstalledStarDict = ({
  String id,
  String title,
  int wordCount,
  String? catalogId,
});

class StarDictLibrary {
  StarDictLibrary({
    required Future<String> Function() directory,
    required sqlite.DatabaseFactory factory,
  })  : _directory = directory,
        _factory = factory;

  static const _indexBatchSize = 512;
  static const _maxDefinitionBytes = 1024 * 1024;
  final Future<String> Function() _directory;
  final sqlite.DatabaseFactory _factory;

  Future<sqlite.Database> _open() async {
    final directory = await _directory();
    await Directory(directory).create(recursive: true);
    return _factory.openDatabase(
      path.join(directory, 'catalog.db'),
      options: sqlite.OpenDatabaseOptions(
        version: 2,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE dictionaries (
              id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              count INTEGER NOT NULL,
              sequence TEXT NOT NULL,
              sort_order INTEGER NOT NULL,
              catalog_id TEXT UNIQUE
            )
          ''');
          await db.execute('''
            CREATE TABLE words (
              dictionary TEXT NOT NULL REFERENCES dictionaries(id) ON DELETE CASCADE,
              ordinal INTEGER NOT NULL,
              term TEXT NOT NULL,
              lookup_key TEXT NOT NULL,
              byte_offset INTEGER NOT NULL,
              byte_count INTEGER NOT NULL,
              PRIMARY KEY (dictionary, ordinal)
            )
          ''');
          await db.execute('CREATE INDEX word_lookup ON words(lookup_key)');
          await db.execute('''
            CREATE TABLE synonyms (
              dictionary TEXT NOT NULL,
              ordinal INTEGER NOT NULL,
              lookup_key TEXT NOT NULL,
              PRIMARY KEY (lookup_key, dictionary, ordinal),
              FOREIGN KEY (dictionary, ordinal)
                REFERENCES words(dictionary, ordinal) ON DELETE CASCADE
            )
          ''');
          await db.execute(
            'CREATE INDEX synonym_word ON synonyms(dictionary, ordinal)',
          );
        },
        onUpgrade: (db, oldVersion, _) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE dictionaries ADD COLUMN catalog_id TEXT',
            );
            await db.execute(
              'CREATE UNIQUE INDEX dictionary_catalog_id ON dictionaries(catalog_id)',
            );
          }
        },
      ),
    );
  }

  Future<void> close() async => (await _open()).close();

  Future<List<InstalledStarDict>> list() async {
    final db = await _open();
    final rows = await db.query('dictionaries', orderBy: 'sort_order');
    return rows
        .map(
          (row) => (
            id: row['id'] as String,
            title: row['title'] as String,
            wordCount: row['count'] as int,
            catalogId: row['catalog_id'] as String?,
          ),
        )
        .toList();
  }

  Future<void> reorder(List<String> ids) async {
    final db = await _open();
    final batch = db.batch();
    for (var index = 0; index < ids.length; index++) {
      batch.update(
        'dictionaries',
        {'sort_order': index},
        where: 'id = ?',
        whereArgs: [ids[index]],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<InstalledStarDict> importFiles(
    List<String> files, {
    String? catalogId,
  }) async {
    final directory = Directory(await _directory()).absolute;
    await directory.create(recursive: true);
    final staging = await directory.createTemp('import-');
    final id = const Uuid().v4();
    final data = File(path.join(directory.path, '$id.dict'));
    try {
      final prepared = await prepareStarDict(files, staging.path);
      final dataSize = await prepared.data.length();
      await prepared.data.rename(data.path);
      final db = await _open();
      await db.transaction((txn) async {
        final info = prepared.info;
        final order = (await txn.rawQuery(
          'SELECT COALESCE(MAX(sort_order), -1) + 1 AS next FROM dictionaries',
        ))
            .single['next'] as int;
        await txn.insert('dictionaries', {
          'id': id,
          'title': info.title,
          'count': info.wordCount,
          'sequence': info.sequence,
          'sort_order': order,
          'catalog_id': catalogId,
        });
        var count = 0;
        var batch = txn.batch();
        await for (final word in readStarDictIndex(
          prepared.index,
          offsetBytes: info.offsetBytes,
        )) {
          if (count >= info.wordCount ||
              word.offset < 0 ||
              word.offset > dataSize ||
              word.size > dataSize - word.offset ||
              starDictKey(word.term).isEmpty) {
            throw const FormatException(
              'Invalid word offset in StarDict index',
            );
          }
          batch.insert('words', {
            'dictionary': id,
            'ordinal': count,
            'term': word.term,
            'lookup_key': starDictKey(word.term),
            'byte_offset': word.offset,
            'byte_count': word.size,
          });
          count++;
          if (count % _indexBatchSize == 0) {
            await batch.commit(noResult: true);
            batch = txn.batch();
          }
        }
        await batch.commit(noResult: true);
        if (count != info.wordCount) {
          throw const FormatException(
            'StarDict word count does not match its index',
          );
        }

        final resources = File(path.join(staging.path, 'resources'));
        if (await resources.exists()) {
          await txn.execute('''CREATE TABLE IF NOT EXISTS mdict_media(
            dictionary TEXT NOT NULL REFERENCES dictionaries(id) ON DELETE CASCADE,
            name TEXT NOT NULL, offset INTEGER NOT NULL, size INTEGER NOT NULL,
            PRIMARY KEY(dictionary,name))''');
          var mediaBatch = txn.batch();
          var pending = 0;
          await for (final item
              in readStarDictIndex(resources, offsetBytes: 8)) {
            if (item.size <= 0 ||
                item.size > 8 * 1024 * 1024 ||
                item.offset < 0 ||
                item.offset + item.size > dataSize) continue;
            mediaBatch.insert(
                'mdict_media',
                {
                  'dictionary': id,
                  'name': item.term,
                  'offset': item.offset,
                  'size': item.size
                },
                conflictAlgorithm: sqlite.ConflictAlgorithm.ignore);
            if (++pending % _indexBatchSize == 0) {
              await mediaBatch.commit(noResult: true);
              mediaBatch = txn.batch();
            }
          }
          await mediaBatch.commit(noResult: true);
        }

        final synonyms = prepared.synonyms;
        if (synonyms != null) {
          await _addSynonyms(txn, id, count, synonyms, info.synonymCount);
        }
      });
      return (
        id: id,
        title: prepared.info.title,
        wordCount: prepared.info.wordCount,
        catalogId: catalogId,
      );
    } catch (_) {
      if (await data.exists()) await data.delete();
      rethrow;
    } finally {
      if (path.isWithin(directory.path, staging.absolute.path)) {
        await staging.delete(recursive: true);
      }
    }
  }

  Future<void> _addSynonyms(
    sqlite.Transaction txn,
    String id,
    int wordCount,
    File synonyms,
    int? expectedCount,
  ) async {
    var count = 0;
    var batch = txn.batch();
    await for (final alias in readStarDictIndex(
      synonyms,
      offsetBytes: 4,
      aliases: true,
    )) {
      if (alias.offset >= wordCount || starDictKey(alias.term).isEmpty) {
        throw const FormatException('Invalid synonym in StarDict index');
      }
      batch.insert(
          'synonyms',
          {
            'dictionary': id,
            'ordinal': alias.offset,
            'lookup_key': starDictKey(alias.term),
          },
          conflictAlgorithm: sqlite.ConflictAlgorithm.ignore);
      if (++count % _indexBatchSize == 0) {
        await batch.commit(noResult: true);
        batch = txn.batch();
      }
    }
    await batch.commit(noResult: true);
    if (expectedCount != null && count != expectedCount) {
      throw const FormatException(
        'StarDict synonym count does not match its index',
      );
    }
  }

  Future<void> remove(String id) async {
    final db = await _open();
    final rows = await db.delete(
      'dictionaries',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows == 0) return;
    final data = File(path.join(await _directory(), '$id.dict'));
    if (await data.exists()) await data.delete();
  }

  Future<List<VocabularyEntry>> lookup(String selection) async {
    final key = starDictKey(selection);
    if (key.isEmpty || key.length > 1024) return [];
    final db = await _open();
    final directory = await _directory();
    for (final candidate in [key, ...starDictFallbacks(key)]) {
      final rows = await db.rawQuery(
        '''
        WITH matches AS (
          SELECT dictionary, ordinal FROM words WHERE lookup_key = ?
          UNION
          SELECT dictionary, ordinal FROM synonyms WHERE lookup_key = ?
        )
        SELECT w.dictionary, w.term, w.byte_offset, w.byte_count,
               d.title, d.sequence, d.catalog_id
        FROM matches m
        JOIN words w ON w.dictionary = m.dictionary AND w.ordinal = m.ordinal
        JOIN dictionaries d ON d.id = w.dictionary
        ORDER BY d.sort_order, w.ordinal
        LIMIT 24
      ''',
        [candidate, candidate],
      );
      final results = <VocabularyEntry>[];
      for (final row in rows) {
        final size = row['byte_count'] as int;
        if (size <= 0 || size > _maxDefinitionBytes) continue;
        final id = row['dictionary'] as String;
        final file = File(path.join(directory, '$id.dict'));
        if (!await file.exists()) continue;
        final data = await file.open();
        try {
          await data.setPosition(row['byte_offset'] as int);
          final bytes = await data.read(size);
          if (bytes.length != size) continue;
          final sequence = row['sequence'] as String;
          if (sequence == 'MDX8' || sequence == 'MDX16') {
            final entry = await _mdictEntry(db, file, id, row['term'] as String,
                row['title'] as String, sequence == 'MDX16', bytes);
            if (entry != null) results.add(entry);
            continue;
          }
          final entry = decodeStarDictEntry(
            row['term'] as String,
            bytes,
            row['sequence'] as String,
            row['title'] as String,
            language: VocabularyEntry.languageCode(
              row['catalog_id'] as String? ?? '',
            ),
          );
          if (entry.definition.isNotEmpty) results.add(entry);
        } on FormatException {
          // A broken entry must not hide matches from other dictionaries.
          continue;
        } finally {
          await data.close();
        }
      }
      if (results.isNotEmpty) return results;
    }
    return [];
  }

  Future<VocabularyEntry?> _mdictEntry(sqlite.Database db, File file, String id,
      String term, String title, bool wide, Uint8List bytes) async {
    final seen = <String>{};
    while (true) {
      final raw = mdictString(bytes, wide).replaceAll('\u0000', '').trim();
      if (raw.startsWith('@@@LINK=')) {
        final target = starDictKey(raw.substring(8));
        if (!seen.add(target) || seen.length > 5) return null;
        final rows = await db.query('words',
            where: 'dictionary=? AND lookup_key=?',
            whereArgs: [id, target],
            limit: 1);
        if (rows.isEmpty) return null;
        final row = rows.single;
        final size = row['byte_count'] as int;
        if (size <= 0 || size > _maxDefinitionBytes) return null;
        final handle = await file.open();
        try {
          await handle.setPosition(row['byte_offset'] as int);
          bytes = await handle.read(size);
        } finally {
          await handle.close();
        }
        continue;
      }
      final entry = decodeStarDictEntry(term, utf8.encode(raw), 'h', title);
      final names = <String>{};
      final fragment = html.parseFragment(raw);
      for (final element in fragment
          .querySelectorAll('img[src],audio[src],source[src],a[href]')) {
        final url =
            (element.attributes['src'] ?? element.attributes['href'] ?? '')
                .trim();
        if (url.contains('://') && !url.startsWith('sound://')) continue;
        final key = mediaKey(url.replaceFirst('sound://', ''));
        if (RegExp(r'\.(?:mp3|ogg|wav|m4a|png|jpe?g|webp)$').hasMatch(key))
          names.add(key);
        if (names.length >= 6) break;
      }
      final media = <String, Future<Uint8List?> Function()>{};
      if (names.isNotEmpty &&
          (await db.rawQuery(
                  "SELECT 1 FROM sqlite_master WHERE name='mdict_media'"))
              .isNotEmpty) {
        for (final name in names) {
          final resource = await db.query('mdict_media',
              where: 'dictionary=? AND name=?',
              whereArgs: [id, name],
              limit: 1);
          if (resource.isEmpty) continue;
          final row = resource.single;
          media[name] = () async {
            if (!await file.exists()) return null;
            final handle = await file.open();
            try {
              await handle.setPosition(row['offset'] as int);
              return await handle.read(row['size'] as int);
            } finally {
              await handle.close();
            }
          };
        }
      }
      if (entry.definition.isEmpty && media.isEmpty) return null;
      return VocabularyEntry(
          term: term,
          source: title,
          definition: entry.definition,
          media: media);
    }
  }
}
