import 'dart:typed_data';
import 'dart:convert';

class VocabularyEntry {
  const VocabularyEntry({
    required this.term,
    required this.definition,
    this.reading = '',
    this.partOfSpeech = '',
    this.example = '',
    this.source = '',
    this.language = 'und',
    this.media = const {},
  });

  final String term;
  final String reading;
  final String partOfSpeech;
  final String definition;
  final String example;
  final String source;
  final String language;
  final Map<String, Future<Uint8List?> Function()> media;

  static String languageCode(String value) {
    final base = value.trim().toLowerCase().split(RegExp('[-_]')).first;
    if (base == 'jpn') return 'ja';
    if (base == 'eng') return 'en';
    if (base == 'fra' || base == 'fre') return 'fr';
    if (base == 'zho' || base == 'chi') return 'zh';
    return RegExp(r'^[a-z]{2,3}$').hasMatch(base) ? base : 'und';
  }

  static const outputInstructions = '''
Return only a JSON object with an entries array, using exactly these keys:
{"entries":[{"term":"","reading":"","partOfSpeech":"","definition":"","example":"","language":""}]}
Return at most 20 words or phrases from the supplied passage, as directed by
the skill. Preserve the original spelling of each term. Explain each term in
context. Term and definition are required. Reading holds a pronunciation or
transcription when useful. Use an exact excerpt of the passage for example,
or an empty string if there is none. Use empty strings for other optional
fields. Return {"entries":[]} when no terms match.
Language is the ISO 639 code of the term itself (for example en, ja, fr or zh),
independently of the definition language. Use und when it cannot be determined.
''';

  static List<VocabularyEntry> parseAiResult(String result) {
    final trimmed = result.trim();
    final fenced = RegExp(
      r'^```(?:json)?\s*([\s\S]*?)\s*```$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final decoded = jsonDecode(fenced?.group(1) ?? trimmed);
    if (decoded is! Map<String, dynamic> || decoded['entries'] is! List) {
      throw const FormatException('Expected a vocabulary entries array');
    }

    final items = decoded['entries'] as List;
    final seen = <(String, String, String)>{};
    final entries = <VocabularyEntry>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      final entry = VocabularyEntry.fromMap(item);
      if (entry.term.isEmpty || entry.definition.isEmpty) continue;
      if (seen.add((entry.language, entry.termKey, entry.definition))) {
        entries.add(entry);
      }
      if (entries.length == 20) break;
    }
    if (items.isNotEmpty && entries.isEmpty) {
      throw const FormatException(
        'The model returned no valid vocabulary entries',
      );
    }
    return entries;
  }

  factory VocabularyEntry.fromMap(Map<String, dynamic> map) {
    String read(String key) {
      final value = map[key];
      return value is String ? value.trim() : '';
    }

    return VocabularyEntry(
      term: read('term'),
      reading: read('reading'),
      partOfSpeech: read('partOfSpeech'),
      definition: read('definition'),
      example: read('example'),
      source: read('source'),
      language: languageCode(read('language')),
    );
  }

  String get termKey => term.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
