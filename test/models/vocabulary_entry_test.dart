import 'package:anx_reader/models/vocabulary_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizes and deduplicates vocabulary from different skills', () {
    final entries = VocabularyEntry.parseAiResult('''
```json
{"entries":[
  {"term":" 台所 ","reading":"だいどころ","partOfSpeech":"名词","definition":"厨房"},
  {"term":"台所","definition":"厨房"},
  {"term":"affordable housing","definition":"可负担住房"},
  {"term":"missing definition"}
]}
```
''');

    expect(entries.map((entry) => entry.term), ['台所', 'affordable housing']);
    expect(entries.first.reading, 'だいどころ');
    expect(entries.first.partOfSpeech, '名词');
    expect(entries.last.example, isEmpty);
  });

  test('distinguishes empty vocabulary from invalid AI output', () {
    expect(VocabularyEntry.parseAiResult('{"entries":[]}'), isEmpty);
    expect(() => VocabularyEntry.parseAiResult('Error: invalid key'),
        throwsFormatException);
    expect(() => VocabularyEntry.parseAiResult('{"entries":[{"term":"x"}]}'),
        throwsFormatException);
  });
}

