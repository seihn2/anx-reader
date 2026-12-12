import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/service/ai/prompt_generate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('previous text is bounded and separate from the paragraph', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = Prefs();
    await prefs.initPrefs();
    expect(prefs.translationLookAhead, isTrue);
    expect(prefs.translationUseContext, isTrue);
    prefs.translationLookAhead = false;
    prefs.translationUseContext = false;
    expect(prefs.translationLookAhead, isFalse);
    expect(prefs.translationUseContext, isFalse);
    final without = generatePromptFullTextTranslate(
      'He nodded.',
      '日本語',
      'English',
    ).buildMessages();
    expect(without, hasLength(2));
    prefs.translationUseContext = true;
    final tail = '🦉' * 232 + ' Alex.  ';
    final withContext = generatePromptFullTextTranslate(
      'He nodded.',
      '日本語',
      'English',
      contextText: 'outside the limit' + tail,
    ).buildMessages();
    expect(withContext, hasLength(3));
    final reference = withContext[1].contentAsString;
    expect(reference, isNot(contains('outside')));
    expect(reference, endsWith(tail.trimRight()));
    expect(withContext.last.contentAsString, contains('He nodded.'));
    expect(withContext.last.contentAsString, isNot(contains('Alex')));
  });
}
