import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anx_reader/service/dictionary/stardict_format.dart';
import 'package:anx_reader/service/dictionary/stardict_library.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory workspace;
  late StarDictLibrary library;

  setUp(() async {
    sqfliteFfiInit();
    workspace = await Directory.systemTemp.createTemp('lingoshelf-stardict-');
    library = StarDictLibrary(
      directory: () async => path.join(workspace.path, 'library'),
      factory: databaseFactoryFfi,
    );
  });

  tearDown(() async {
    await library.close();
    await workspace.delete(recursive: true);
  });

  test(
    'imports a compressed bundle and finds exact, aliased and inflected words',
    () async {
      final files = await _fixture(workspace, 'fixture', wideOffsets: true);
      final archive = Archive();
      for (final file in files) {
        final content = await file.readAsBytes();
        archive.addFile(
          ArchiveFile(
            'book/' + path.basename(file.path),
            content.length,
            content,
          ),
        );
      }
      final bundle = File(path.join(workspace.path, 'bundle.zip'));
      await bundle.writeAsBytes(ZipEncoder().encode(archive)!);
      final installed = await library.importFiles([bundle.path]);
      expect(installed.wordCount, 3);
      expect((await library.lookup('  GO! ')).single.definition, 'to move');
      expect((await library.lookup('jog')).single.term, 'run');
      expect(
        (await library.lookup('running')).single.definition,
        'to move quickly',
      );
      expect((await library.lookup('went')).single.term, 'go');
      expect((await library.lookup('猫')).single.reading, 'ねこ');
      expect(await library.lookup('nonsense'), isEmpty);
      await library.remove(installed.id);
      expect(await library.list(), isEmpty);
      expect(await library.lookup('run'), isEmpty);
    },
  );

  test('stores separate word indexes and respects dictionary order', () async {
    final a = await _fixture(workspace, 'a');
    final b = await _fixture(workspace, 'b');
    final first = await library.importFiles(
      a.map((file) => file.path).toList(),
    );
    final second = await library.importFiles(
      b.map((file) => file.path).toList(),
    );
    expect((await library.lookup('run')).map((entry) => entry.source), [
      'a',
      'b',
    ]);
    await library.reorder([second.id, first.id]);
    expect((await library.lookup('run')).map((entry) => entry.source), [
      'b',
      'a',
    ]);
    await library.close();
    expect((await library.lookup('run')).first.source, 'b');
  });

  test('catalog installs keep existing dictionaries and reject duplicates',
      () async {
    final directory = Directory(path.join(workspace.path, 'library'));
    await directory.create();
    final v1 = await databaseFactoryFfi.openDatabase(
      path.join(directory.path, 'catalog.db'),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute('''
          CREATE TABLE dictionaries (
            id TEXT PRIMARY KEY, title TEXT NOT NULL, count INTEGER NOT NULL,
            sequence TEXT NOT NULL, sort_order INTEGER NOT NULL
          )
        '''),
      ),
    );
    await v1.insert('dictionaries', {
      'id': 'existing',
      'title': 'Imported manually',
      'count': 42,
      'sequence': 'm',
      'sort_order': 0,
    });
    await v1.close();
    final existing = (await library.list()).single;
    expect(existing.catalogId, isNull);
    expect(existing.title, 'Imported manually');

    // Use an independent library for install operations with a complete schema.
    final catalog = StarDictLibrary(
      directory: () async => path.join(workspace.path, 'catalog'),
      factory: databaseFactoryFfi,
    );
    addTearDown(catalog.close);
    final files = await _fixture(workspace, 'catalog-test');
    final paths = files.map((file) => file.path).toList();
    final first = await catalog.importFiles(paths, catalogId: 'en-en');
    await expectLater(
      catalog.importFiles(paths, catalogId: 'en-en'),
      throwsA(isA<DatabaseException>()),
    );
    expect((await catalog.list()).single.catalogId, 'en-en');
    final entry = (await catalog.lookup('run')).single;
    expect(entry.language, 'en');
    expect(entry.source, 'catalog-test');
    await catalog.remove(first.id);
    final next = await catalog.importFiles(paths, catalogId: 'en-en');
    expect(next.catalogId, 'en-en');
  });

  test('rejects unsafe ZIP paths and rolls back a truncated index', () async {
    final archive = Archive()..addFile(ArchiveFile('../invalid.ifo', 1, [0]));
    final bundle = File(path.join(workspace.path, 'bad.zip'));
    await bundle.writeAsBytes(ZipEncoder().encode(archive)!);
    await expectLater(
      library.importFiles([bundle.path]),
      throwsFormatException,
    );
    final files = await _fixture(workspace, 'truncated');
    final index = files.firstWhere((file) => file.path.endsWith('.idx.gz'));
    await index.writeAsBytes(gzip.encode([114, 117, 110, 0, 0]));
    await expectLater(
      library.importFiles(files.map((file) => file.path).toList()),
      throwsFormatException,
    );
    expect(await library.list(), isEmpty);
  });

  test('verb candidates resolve to real entries from an imported dictionary',
      () async {
    const forms = {
      '食べていました': '食べる',
      '読んだ': '読む',
      '行った': '行く',
      '書きませんでした': '書く',
      '話した': '話す',
      '泳いで': '泳ぐ',
      '待たない': '待つ',
      '勉強しました': '勉強する',
      '来ました': '来る',
      'went': 'go',
      'written': 'write',
      'perched': 'perch',
      'running': 'run',
      'mangeaient': 'manger',
      'finissons': 'finir',
      'vendait': 'vendre',
      'étaient': 'être',
      'allées': 'aller',
      'j’écris': 'écrire',
      'parlerons': 'parler',
    };
    final files =
        await _fixture(workspace, 'verbs', extra: forms.values.toSet());
    await library.importFiles(files.map((f) => f.path).toList());
    for (final form in forms.entries) {
      final results = await library.lookup(form.key);
      expect(results.map((e) => e.term), contains(form.value),
          reason: form.key);
    }
  });

  test('reads mixed StarDict fields and leaves only safe visible text', () {
    final bytes = Uint8List.fromList([
      ...utf8.encode(
        't[neko]\u0000h<p>cat</p><script>unsafe</script>'
        '<img src="https://invalid.test/pixel"><p>animal</p>\u0000',
      ),
    ]);
    final result = decodeStarDictEntry('猫', bytes, '', 'Local Dictionary');
    expect(result.reading, '[neko]');
    expect(result.definition, 'cat\nanimal');
  });
}

Future<List<File>> _fixture(
  Directory directory,
  String name, {
  bool wideOffsets = false,
  Set<String> extra = const {},
}) async {
  final data = BytesBuilder();
  final index = BytesBuilder();
  final offsetBytes = wideOffsets ? 8 : 4;
  for (final row in [
    ('go', 'gəʊ', 'to move'),
    ('run', 'rʌn', 'to move quickly'),
    ('猫', 'ねこ', 'cat'),
    for (final term in extra.where((term) => term != 'run' && term != 'go'))
      (term, '', 'verb'),
  ]) {
    final definition = utf8.encode(row.$2 + '\x00' + row.$3);
    final fields = ByteData(offsetBytes + 4);
    if (wideOffsets) {
      fields.setUint64(0, data.length);
    } else {
      fields.setUint32(0, data.length);
    }
    fields.setUint32(offsetBytes, definition.length);
    index.add([...utf8.encode(row.$1), 0, ...fields.buffer.asUint8List()]);
    data.add(definition);
  }
  final alias = ByteData(4)..setUint32(0, 1);
  final synonyms = [...utf8.encode('jog'), 0, ...alias.buffer.asUint8List()];
  final info = File(path.join(directory.path, '$name.ifo'));
  await info.writeAsString(
    "StarDict's dict ifo file\n"
            'version=3.0.0\n'
            'bookname=$name\n'
            'wordcount=${3 + extra.difference({'run', 'go'}).length}\n'
            'synwordcount=1\n'
            'idxfilesize=' +
        index.length.toString() +
        '\n'
            'idxoffsetbits=' +
        (offsetBytes * 8).toString() +
        '\n'
            'sametypesequence=tm\n',
  );
  return [
    info,
    await File(path.join(directory.path, '$name.idx.gz'))
        .writeAsBytes(gzip.encode(index.takeBytes())),
    await File(path.join(directory.path, '$name.dict.dz'))
        .writeAsBytes(gzip.encode(data.takeBytes())),
    await File(path.join(directory.path, '$name.syn')).writeAsBytes(synonyms),
  ];
}
