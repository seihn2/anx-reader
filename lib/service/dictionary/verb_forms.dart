// These are lookup candidates, never definitions. StarDict must confirm every
// headword. Ambiguous forms can produce several possible infinitives.
Iterable<String> verbForms(String word) sync* {
  if (word.length > 64) return;
  if (RegExp(r'[ぁ-ん]').hasMatch(word)) {
    yield* _japanese(word);
    return;
  }
  if (!RegExp(r"^[a-zàâäçéèêëîïôöùûüÿœ’'-]+$").hasMatch(word)) return;
  final token = word.replaceFirst(RegExp(r"^(?:j|m|t|s|l|n|qu)['’]"), '');
  if (token != word) yield token;
  for (final entry in _verbs.entries) {
    if (entry.value.contains(' $token ')) yield entry.key;
  }
  if (token.length < 4) return;
  for (final (ending, infinitive) in _frenchEndings) {
    final match = ending.firstMatch(token);
    if (match == null || match.start < 2) continue;
    final stem = token.substring(0, match.start);
    if (stem.endsWith('ge') && infinitive == 'er') {
      yield stem.substring(0, stem.length - 1) + 'er';
    }
    if (stem.endsWith('ç')) yield stem.substring(0, stem.length - 1) + 'cer';
    yield stem + infinitive;
  }
}

final _frenchEndings = [
  (RegExp(r'er(?:ais|ait|ions|iez|aient|ai|as|a|ons|ez|ont)$'), 'er'),
  (RegExp(r'ir(?:ais|ait|ions|iez|aient|ai|as|a|ons|ez|ont)$'), 'ir'),
  (RegExp(r'iss(?:ais|ait|ions|iez|aient|ons|ez|ent|ant|e|es)$'), 'ir'),
  (
    RegExp(r'(?:ions|iez|aient|ais|ait|ons|ez|ent|ant|ées|ée|és|é|es|e)$'),
    'er'
  ),
  (RegExp(r'(?:ions|iez|aient|ais|ait|ons|ez|ent|ant|ues|ue|us|u|s)$'), 're'),
  (RegExp(r'(?:ies|ie|is|it|i)$'), 'ir'),
];

const _verbs = {
  'be': ' am are is been being ',
  'do': ' done does doing ',
  'have': ' has having ',
  'go': ' goes going ',
  'take': ' took taken ',
  'make': ' made ',
  'write': ' wrote written ',
  'eat': ' ate eaten ',
  'drink': ' drank drunk ',
  'speak': ' spoke spoken ',
  'see': ' saw seen seeing ',
  'come': ' came ',
  'run': ' ran ',
  'buy': ' bought ',
  'bring': ' brought ',
  'think': ' thought ',
  'catch': ' caught ',
  'teach': ' taught ',
  'get': ' got gotten ',
  'know': ' knew known ',
  'find': ' found ',
  'give': ' gave given ',
  'say': ' said ',
  'tell': ' told ',
  'leave': ' left ',
  'feel': ' felt ',
  'keep': ' kept ',
  'stand': ' stood ',
  'begin': ' began begun ',
  'sit': ' sat ',
  'understand': ' understood ',
  'break': ' broke broken ',
  'choose': ' chose chosen ',
  'fall': ' fell fallen ',
  'fly': ' flew flown ',
  'lie': ' lay lain lying ',
  'die': ' dying ',
  'try': ' tried ',
  'être':
      ' suis es est sommes êtes sont étais était étions étiez étaient fus fut furent serai seras sera serons serez seront serais serait serions seriez seraient sois soit soyons soyez soient été étant ',
  'avoir':
      ' ai as a avons avez ont avais avait avions aviez avaient aurai auras aura aurons aurez auront aurais aurait aurions auriez auraient eu eue eus eues ayant ',
  'aller':
      ' vais vas va allons allez vont allais allait allions alliez allaient irai iras ira irons irez iront irais irait iraient allé allée allés allées ',
  'faire':
      ' fais fait faisons faites font faisais faisait faisaient ferai fera feront faits faite faisant ',
  'venir':
      ' viens vient venons venez viennent venu venue venus venues viendrai viendra ',
  'prendre': ' prends prend prenons prenez prennent pris prise prises ',
  'voir': ' vois voit voyons voyez voient vu vue vus vues ',
  'pouvoir':
      ' peux peut pouvons pouvez peuvent pouvais pouvait pourraient pourrait pourrais pu ',
  'vouloir': ' veux veut voulons voulez veulent voudrais voudrait voulu ',
  'dire': ' dis dit disons dites disent ',
  'lire': ' lis lit lisons lisez lisent lu lue lus lues ',
  'écrire': ' écris écrit écrivons écrivez écrivent écrite écrits écrites ',
  'savoir': ' sais sait savons savez savent su ',
  'devoir': ' dois doit devons devez doivent dû ',
};

Iterable<String> _japanese(String word) sync* {
  // Strip an auxiliary only once. For 食べていました this leaves 食べて.
  final progress = RegExp(r'([てで])(?:いました|います|いませんでした|いません|いる|いた|いなかった|いない)$')
      .firstMatch(word);
  if (progress != null) word = word.substring(0, progress.start + 1);
  if (word.endsWith('行った') || word.endsWith('行って')) {
    yield word.substring(0, word.length - 2) + 'く';
  }
  for (final (suffix, replacement) in _japaneseEndings) {
    if (!word.endsWith(suffix)) continue;
    final stem = word.substring(0, word.length - suffix.length);
    if (stem.isNotEmpty || replacement == 'する' || replacement == 'くる') {
      yield stem + replacement;
    }
  }

  final polite =
      RegExp(r'(?:ませんでした|ましょう|ません|ました|ます|たかった|たい)$').firstMatch(word);
  final negative = RegExp(r'(?:なかった|なくて|ない)$').firstMatch(word);
  final ending = polite ?? negative;
  if (ending == null || ending.start == 0) return;
  final stem = word.substring(0, ending.start);
  if (stem.endsWith('し')) yield stem.substring(0, stem.length - 1) + 'する';
  if (stem == 'き' || stem == 'こ') yield 'くる';
  yield stem + 'る';
  final row = polite != null ? 'いきぎしちにびみり' : 'わかがさたなばまら';
  final index = row.indexOf(stem[stem.length - 1]);
  if (index >= 0) yield stem.substring(0, stem.length - 1) + 'うくぐすつぬぶむる'[index];
  if (stem.length > 3 && stem.endsWith('られ')) {
    yield stem.substring(0, stem.length - 2) + 'る';
  }
}

const _japaneseEndings = [
  ('した', 'する'),
  ('して', 'する'),
  ('すれば', 'する'),
  ('きた', 'くる'),
  ('きて', 'くる'),
  ('られた', 'る'),
  ('られる', 'る'),
  ('させる', 'る'),
  ('った', 'う'),
  ('った', 'つ'),
  ('った', 'る'),
  ('って', 'う'),
  ('って', 'つ'),
  ('って', 'る'),
  ('んだ', 'む'),
  ('んだ', 'ぶ'),
  ('んだ', 'ぬ'),
  ('んで', 'む'),
  ('んで', 'ぶ'),
  ('んで', 'ぬ'),
  ('いた', 'く'),
  ('いて', 'く'),
  ('いだ', 'ぐ'),
  ('いで', 'ぐ'),
  ('した', 'す'),
  ('して', 'す'),
  ('れば', 'る'),
  ('た', 'る'),
  ('て', 'る'),
];
