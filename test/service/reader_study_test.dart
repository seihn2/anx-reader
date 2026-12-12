import 'package:anx_reader/models/book.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:anx_reader/models/ai_provider.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';

import 'package:anx_reader/enums/lang_list.dart';
import 'package:anx_reader/service/ai/ai_model_service.dart';
import 'package:anx_reader/service/ai/reading_study.dart';
import 'package:anx_reader/service/ai/prompt_generate.dart';
import 'package:anx_reader/service/dictionary/stardict_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'translateTo': 'zh-CN'});
    Prefs().prefs = await SharedPreferences.getInstance();
  });
  test('book notes never leak into a different book with the same title',
      () async {
    final a = Book.mock();
    final b = a.copyWith(id: 2);
    expect(await saveBookMemory(a, 'Alice = 艾丽丝'), isTrue);
    expect(bookMemory(a), contains('Alice'));
    expect(bookMemory(b), isEmpty);
    await saveBookMemory(a, '');
    expect(bookMemory(a), isEmpty);
  });
  test('selection targets are opt-in, unique and independent of full-text', () {
    final p = Prefs();
    expect(p.selectionTargets, [LangListEnum.simplifiedChinese]);
    final full = p.fullTextTranslateTargets;
    p.selectionTargets = [
      ...p.selectionTargets,
      LangListEnum.japanese,
      LangListEnum.auto,
      LangListEnum.japanese
    ];
    expect(p.selectionTargets,
        [LangListEnum.simplifiedChinese, LangListEnum.japanese]);
    expect(p.fullTextTranslateTargets, full);
    p.selectionTargets = [LangListEnum.japanese];
    expect(p.translateTo, LangListEnum.japanese);
  });
  test('clues hide the complete answer and phrase matching respects boundaries',
      () {
    expect(phraseHints('spite', 'In spite of the rain.'), ['in spite of']);
    expect(phraseHints('as', 'basis was asdf'), isEmpty);
    expect(studyMessages(StudyStep.clue, 'one').first.contentAsString,
        contains('Do not translate'));
    expect(
        studyMessages(StudyStep.recap, 'two', memory: 'unread plot')
            .last
            .contentAsString,
        isNot(contains('unread plot')));
  });
  test(
      'context limit supports both directions, can be disabled, and preserves whole characters',
      () {
    final context =
        jsonEncode({'previous': '🦉' * 460, 'following': 'next' * 20});
    Prefs().contextChars = 480;
    final request =
        generatePromptFullTextTranslate('abc', 'en', 'fr', contextText: context)
            .buildMessages();
    expect(request[1].contentAsString, contains('next' * 5));
    expect(request[1].contentAsString, isNot(contains('next' * 6)));
    expect(request.last.contentAsString, isNot(contains('next')));
    Prefs().contextChars = 0;
    expect(
        generatePromptFullTextTranslate('abc', 'en', 'fr', contextText: context)
            .buildMessages(),
        hasLength(2));
  });
  for (final protocol in AiProtocol.values) {
    test('model discovery for $protocol', () async {
      final gemini = protocol == AiProtocol.gemini,
          claude = protocol == AiProtocol.claude;
      final endpoint = gemini
          ? ''
          : claude
              ? '/v1/messages'
              : protocol == AiProtocol.openaiResponses
                  ? '/v1/responses'
                  : '/v1/chat/completions';
      int count = 0;
      final client = MockClient((r) async {
        count++;
        expect(r.url.path, gemini ? '/v1beta/models' : '/v1/models');
        expect(r.url.toString(), isNot(contains('test-key')));
        expect(
            r.headers[gemini
                ? 'x-goog-api-key'
                : claude
                    ? 'x-api-key'
                    : 'Authorization'],
            gemini || claude ? 'test-key' : 'Bearer test-key');
        return http.Response(
            jsonEncode(gemini
                ? {
                    'models': [
                      {'name': 'models/b'},
                      {
                        'name': 'models/a',
                        'supportedGenerationMethods': ['embedContent']
                      }
                    ],
                    if (count == 1) 'nextPageToken': 'next'
                  }
                : {
                    'data': [
                      {'id': 'b'}
                    ],
                    if (claude && count == 1) ...{
                      'has_more': true,
                      'last_id': 'b'
                    }
                  }),
            200);
      });
      expect(
          await fetchAiModels(
              url: 'https://example.org$endpoint',
              apiKey: 'test-key',
              protocol: protocol,
              client: client),
          ['b']);
      expect(count, gemini || claude ? 2 : 1);
    });
  }
  test('MDX links, record boundaries, MDD lookup, and safe import failure',
      () async {
    sqfliteFfiInit();
    final root = await Directory.systemTemp.createTemp('shelf-mdict');
    final lib = StarDictLibrary(
        directory: () async => root.path, factory: databaseFactoryFfi);
    try {
      final mdx = File('${root.path}/demo.mdx')
        ..writeAsBytesSync(_mdict({
          'bird': utf8.encode('@@@LINK=kingfisher'),
          'kingfisher': utf8
              .encode('<b>翠鸟</b><script>unsafe</script><img src="p/bird.png">'),
          'water': utf8.encode('river'),
        }));
      final mdd = File('${root.path}/demo.mdd')
        ..writeAsBytesSync(_mdict({
          r'\p\bird.png': [1, 2, 3]
        }, wide: true));
      final installed = await lib.importFiles([mdd.path, mdx.path]);
      expect(installed.wordCount, 3);
      final result = (await lib.lookup('bird')).single;
      expect(result.definition, '翠鸟');
      expect(await result.media.values.single(), [1, 2, 3]);
      expect((await lib.lookup('water')).single.definition, 'river');
      mdx.writeAsBytesSync([0xff, 0xff, 0xff, 0xff]);
      await expectLater(lib.importFiles([mdx.path]), throwsFormatException);
      expect((await lib.list()).length, 1);
      await lib.remove(installed.id);
      expect(await result.media.values.single(), isNull);
    } finally {
      await lib.close();
      await root.delete(recursive: true);
    }
  });
}

List<int> _mdict(Map<String, List<int>> words, {bool wide = false}) {
  Uint8List num(int n) => (ByteData(8)..setUint64(0, n)).buffer.asUint8List();
  Uint8List u32(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();
  List<int> utf16(String s) =>
      s.codeUnits.expand((c) => [c & 255, c >> 8]).toList();
  List<int> key(String k) => wide ? utf16('$k\u0000') : utf8.encode('$k\u0000');
  List<int> block(List<int> bytes) {
    int a = 1, b = 0;
    for (final v in bytes) {
      a = (a + v) % 65521;
      b = (a + b) % 65521;
    }
    return [2, 0, 0, 0, ...u32((b << 16) | a), ...zlib.encode(bytes)];
  }

  final header = utf16(
      '<Dictionary GeneratedByEngineVersion="2.0" Encoding="UTF-8" Encrypted="No"/>');
  final records = <int>[], keys = <int>[];
  for (final word in words.entries) {
    keys.addAll([...num(records.length), ...key(word.key)]);
    records.addAll(word.value);
  }
  final index = block(keys);
  final info = [
    ...num(words.length),
    for (final k in [words.keys.first, words.keys.last]) ...[
      0,
      k.length,
      ...key(k)
    ],
    ...num(index.length),
    ...num(keys.length)
  ];
  final parts = [records.sublist(0, 1), records.sublist(1)];
  return [
    ...u32(header.length),
    ...header,
    ...u32(0),
    ...num(1),
    ...num(words.length),
    ...num(info.length),
    ...num(block(info).length),
    ...num(index.length),
    ...u32(0),
    ...block(info),
    ...index,
    ...num(2),
    ...num(words.length),
    ...num(32),
    ...num(parts.map(block).fold<int>(0, (n, b) => n + b.length)),
    for (final p in parts) ...[...num(block(p).length), ...num(p.length)],
    for (final p in parts) ...block(p)
  ];
}
