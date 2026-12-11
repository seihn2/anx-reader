import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import 'stardict_library.dart';

part 'dictionary_pack_checksums.dart';

enum DictionaryPack {
  englishEnglish(
    'en-en',
    'Princeton WordNet 3.0',
    'https://wordnet.princeton.edu/',
    'WordNet License',
    'https://wordnet.princeton.edu/license-and-commercial-use',
  ),
  englishChinese(
    'en-zh',
    '中文維基詞典（英中）',
    'https://zh.wiktionary.org/',
    'CC BY-SA 4.0',
    'https://creativecommons.org/licenses/by-sa/4.0/',
  ),
  japaneseChinese(
    'ja-zh',
    '中文維基詞典（日中）',
    'https://zh.wiktionary.org/',
    'CC BY-SA 4.0',
    'https://creativecommons.org/licenses/by-sa/4.0/',
  ),
  japaneseJapanese(
    'ja-ja',
    '日本語ウィクショナリー（日日）',
    'https://ja.wiktionary.org/',
    'CC BY-SA 4.0',
    'https://creativecommons.org/licenses/by-sa/4.0/',
  ),
  chineseChinese(
    'zh-zh',
    '教育部《重編國語辭典修訂本》',
    'https://dict.revised.moe.edu.tw/',
    'CC BY-ND 3.0 TW',
    'https://creativecommons.org/licenses/by-nd/3.0/tw/',
  );

  const DictionaryPack(
    this.id,
    this.title,
    this.sourceUrl,
    this.license,
    this.licenseUrl,
  );

  final String id;
  final String title;
  final String sourceUrl;
  final String license;
  final String licenseUrl;

  String get filename => 'lingoshelf-$id.zip';
  Uri get downloadUrl => Uri.https(
    'github.com',
    '/seihn2/anx-reader/releases/download/dictionary-packs-v1/$filename',
  );
  int get downloadBytes => _packChecksums[id]!.bytes;
  String get sha256Hex => _packChecksums[id]!.sha256;

  static Uri? originalWiktionaryEntry(String source, String headword) {
    final host = switch (source) {
      final title
          when title == englishChinese.title ||
              title == japaneseChinese.title =>
        'zh.wiktionary.org',
      final title when title == japaneseJapanese.title => 'ja.wiktionary.org',
      _ => null,
    };
    return host == null
        ? null
        : Uri(
            scheme: 'https',
            host: host,
            pathSegments: ['wiki', headword.replaceAll(' ', '_')],
          );
  }
}

Future<InstalledStarDict> installDictionaryPack(
  DictionaryPack pack, {
  required void Function(double progress) onProgress,
  required void Function() onImport,
}) async {
  final temp = await Directory.systemTemp.createTemp('lingoshelf-dict-');
  final zip = File(path.join(temp.path, pack.filename));
  final client = http.Client();
  const timeout = Duration(seconds: 45);
  try {
    final request = http.Request('GET', pack.downloadUrl);
    final response = await client.send(request).timeout(timeout);
    if (response.statusCode != 200) {
      throw HttpException(
        'Dictionary download returned HTTP ${response.statusCode}',
        uri: pack.downloadUrl,
      );
    }
    var bytes = 0;
    final destination = zip.openWrite();
    try {
      await destination.addStream(
        response.stream.timeout(timeout).map((chunk) {
          bytes += chunk.length;
          if (bytes > pack.downloadBytes) {
            throw const FormatException('Dictionary download is too large');
          }
          onProgress(bytes / pack.downloadBytes);
          return chunk;
        }),
      );
    } finally {
      await destination.close();
    }
    if (bytes != pack.downloadBytes ||
        (await sha256.bind(zip.openRead()).single).toString() !=
            pack.sha256Hex) {
      throw const FormatException('Dictionary checksum does not match');
    }
    onImport();
    return await starDictLibrary.importFiles([zip.path], catalogId: pack.id);
  } finally {
    client.close();
    // createTemp returns a newly created directory belonging to this download.
    await temp.delete(recursive: true);
  }
}
