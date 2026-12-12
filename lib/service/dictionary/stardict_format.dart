import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anx_reader/models/vocabulary_entry.dart';
import 'package:anx_reader/service/dictionary/verb_forms.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

class StarDictInfo {
  const StarDictInfo({
    required this.title,
    required this.wordCount,
    required this.indexSize,
    required this.offsetBytes,
    required this.sequence,
    required this.synonymCount,
  });

  factory StarDictInfo.parse(String text) {
    final lines = const LineSplitter().convert(text.replaceFirst('\ufeff', ''));
    if (lines.isEmpty || lines.first.trim() != "StarDict's dict ifo file") {
      throw const FormatException('Missing StarDict dictionary header');
    }
    final fields = <String, String>{};
    for (final line in lines.skip(1)) {
      final separator = line.indexOf('=');
      if (separator > 0) {
        fields[line.substring(0, separator).trim()] =
            line.substring(separator + 1).trim();
      }
    }
    final version = fields['version'];
    final title = fields['bookname'];
    final wordCount = int.tryParse(fields['wordcount'] ?? '');
    final indexSize = int.tryParse(fields['idxfilesize'] ?? '');
    final offsetBits = int.tryParse(fields['idxoffsetbits'] ?? '32');
    final synonyms = fields['synwordcount'];
    final synonymCount = synonyms == null ? null : int.tryParse(synonyms);
    final sequence = fields['sametypesequence'] ?? '';
    if ((version != '2.4.2' && version != '3.0.0') ||
        title == null ||
        title.isEmpty ||
        wordCount == null ||
        wordCount <= 0 ||
        indexSize == null ||
        indexSize <= 0 ||
        (offsetBits != 32 && (version != '3.0.0' || offsetBits != 64)) ||
        (synonyms != null && (synonymCount == null || synonymCount < 0)) ||
        !RegExp(r'^[A-Za-z]*$').hasMatch(sequence)) {
      throw const FormatException('Invalid or unsupported StarDict metadata');
    }
    return StarDictInfo(
      title: title,
      wordCount: wordCount,
      indexSize: indexSize,
      offsetBytes: offsetBits! ~/ 8,
      sequence: sequence,
      synonymCount: synonymCount,
    );
  }

  final String title;
  final int wordCount;
  final int indexSize;
  final int offsetBytes;
  final String sequence;
  final int? synonymCount;
}

typedef StarDictIndexEntry = ({String term, int offset, int size});

/// A synonym record has a 32-bit index position in place of an offset and size.
Stream<StarDictIndexEntry> readStarDictIndex(
  File file, {
  required int offsetBytes,
  bool aliases = false,
}) async* {
  const maxTermBytes = 1024;
  final numberBytes = aliases ? 4 : offsetBytes + 4;
  Uint8List tail = Uint8List(0);
  await for (final chunk in file.openRead()) {
    final bytes = Uint8List(tail.length + chunk.length)
      ..setAll(0, tail)
      ..setAll(tail.length, chunk);
    final numbers = ByteData.sublistView(bytes);
    var start = 0;
    while (start < bytes.length) {
      final end = bytes.indexOf(0, start);
      if (end < 0 || end + 1 + numberBytes > bytes.length) break;
      if (end == start || end - start > maxTermBytes) {
        throw const FormatException('Invalid word in StarDict index');
      }
      final offset = offsetBytes == 8 && !aliases
          ? numbers.getUint64(end + 1)
          : numbers.getUint32(end + 1);
      yield (
        term: utf8.decode(Uint8List.sublistView(bytes, start, end)),
        offset: offset,
        size: aliases ? 0 : numbers.getUint32(end + 1 + offsetBytes),
      );
      start = end + 1 + numberBytes;
    }
    tail = Uint8List.sublistView(bytes, start);
    if (tail.length > maxTermBytes + 1 + numberBytes) {
      throw const FormatException('StarDict index contains an oversized word');
    }
  }
  if (tail.isNotEmpty) {
    throw const FormatException('Incomplete StarDict index record');
  }
}

VocabularyEntry decodeStarDictEntry(
  String term,
  Uint8List bytes,
  String sequence,
  String dictionary, {
  String language = 'und',
}) {
  final fields = <String>[];
  var reading = '';
  var start = 0;
  var field = 0;
  final numbers = ByteData.sublistView(bytes);
  while (sequence.isEmpty ? start < bytes.length : field < sequence.length) {
    final type = sequence.isEmpty ? bytes[start++] : sequence.codeUnitAt(field);
    final binary = type >= 65 && type <= 90;
    final text = type >= 97 && type <= 122;
    if (!binary && !text) {
      throw const FormatException('Unknown StarDict data type');
    }
    final int end;
    if (sequence.isNotEmpty && field == sequence.length - 1) {
      end = bytes.length;
    } else if (binary) {
      if (start + 4 > bytes.length) {
        throw const FormatException('Incomplete StarDict data field');
      }
      final size = numbers.getUint32(start);
      start += 4;
      end = start + size;
    } else {
      end = bytes.indexOf(0, start);
    }
    if (end < start || end > bytes.length) {
      throw const FormatException('Invalid StarDict data field length');
    }
    if (text) {
      final value = utf8
          .decode(
            Uint8List.sublistView(bytes, start, end),
            allowMalformed: true,
          )
          .trim();
      switch (type) {
        case 116: // t: phonetic notation
          reading = value;
        case 103: // g: Pango markup
        case 104: // h: HTML
        case 107: // k: KingSoft markup
        case 119: // w: MediaWiki
        case 120: // x: XDXF
          fields.add(_plainText(value));
        case 108: // l: locale-encoded text (UTF-8 dictionaries)
        case 109: // m: plain text
          fields.add(value);
        case 121: // y: pinyin
          if (reading.isEmpty) reading = value;
      }
    }
    start = text && end < bytes.length ? end + 1 : end;
    field++;
  }
  return VocabularyEntry(
    term: term,
    definition: fields.where((line) => line.isNotEmpty).join('\n\n'),
    reading: reading,
    source: dictionary,
    language: language,
  );
}

String _plainText(String markup) {
  final fragment = html.parseFragment(markup);
  for (final element in fragment.querySelectorAll(
    'script, style, iframe, object, embed, template, noscript, svg, audio, video',
  )) {
    element.remove();
  }
  // Flutter renders the extracted text, so imported markup never opens URLs.
  final lines = <String>[];
  final current = StringBuffer();
  const blockElements = {'p', 'div', 'br', 'li', 'tr', 'hr', 'section', 'def'};
  void endLine() {
    final line = current.toString().trim();
    if (line.isNotEmpty) lines.add(line);
    current.clear();
  }

  void visit(dom.Node node) {
    final block = node is dom.Element && blockElements.contains(node.localName);
    if (block) endLine();
    if (node is dom.Text) {
      current.write(node.data);
    } else {
      for (final child in node.nodes) {
        visit(child);
      }
    }
    if (block) endLine();
  }

  for (final node in fragment.nodes) {
    visit(node);
  }
  endLine();
  return lines.join('\n');
}

String starDictKey(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

List<String> starDictFallbacks(String query) {
  final token = query.replaceAll(
    RegExp(r'^[\s"“”‘’([{「『]+|[\s"“”‘’)\]}」』.!?…,，。！？;；:：]+$'),
    '',
  );
  final candidates = <String>{if (token != query) token};
  if (RegExp(r'^[a-z]+$').hasMatch(token)) {
    const irregular = {
      'went': 'go',
      'gone': 'go',
      'was': 'be',
      'were': 'be',
      'did': 'do',
      'had': 'have',
      'children': 'child',
      'men': 'man',
      'women': 'woman',
      'mice': 'mouse',
      'feet': 'foot',
    };
    final base = irregular[token];
    if (base != null) candidates.add(base);
    if (token.length > 4 && token.endsWith('ies')) {
      candidates.add(token.substring(0, token.length - 3) + 'y');
    }
    final suffix = token.endsWith('ing') ? 'ing' : 'ed';
    if (token.length > suffix.length + 2 && token.endsWith(suffix)) {
      final stem = token.substring(0, token.length - suffix.length);
      if (RegExp(r'([bdfglmnpqrt])\1$').hasMatch(stem)) {
        candidates.add(stem.substring(0, stem.length - 1));
      }
      candidates.addAll([stem, stem + 'e']);
      if (suffix == 'ed' && stem.endsWith('i')) {
        candidates.add(stem.substring(0, stem.length - 1) + 'y');
      }
    }
    if (token.length > 3 && token.endsWith('s')) {
      candidates.add(token.substring(0, token.length - 1));
      if (token.endsWith('es')) {
        candidates.add(token.substring(0, token.length - 2));
      }
    }
  }
  candidates.addAll(verbForms(token));
  candidates.remove(query);
  return candidates.where((candidate) => candidate.isNotEmpty).toList();
}
