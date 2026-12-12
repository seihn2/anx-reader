import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/l10n/generated/L10n_en.dart';
import 'package:anx_reader/service/translate/index.dart';
import 'package:anx_reader/widgets/context_menu/context_menu.dart';
import 'package:anx_reader/widgets/context_menu/excerpt_menu.dart';
import 'package:anx_reader/widgets/context_menu/translation_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'translateTo': 'zh-CN'});
    Prefs().prefs = await SharedPreferences.getInstance();
    Prefs().translateService = TranslateService.ai;
  });

  test('selection layout fits above, below, and beside text within safe bounds',
      () {
    for (final axis in Axis.values) {
      for (final size in [
        const Size(320, 600),
        const Size(360, 780),
        const Size(780, 360)
      ]) {
        final bounds = (Offset.zero & size).deflate(12);
        for (final pos in [.05, .5, .95]) {
          final selected = Rect.fromCenter(
              center: Offset(size.width * pos, size.height * pos),
              width: 35,
              height: 25);
          for (final expanded in [false, true]) {
            final layout = SelectionLayout(
                bounds: bounds,
                selection: selected,
                axis: axis,
                expanded: expanded,
                showResult: true,
                footnote: false);
            final child = layout
                .getConstraintsForChild(BoxConstraints.tight(size))
                .biggest;
            final rect = layout.getPositionForChild(size, child) & child;
            expect(bounds.intersect(rect), rect);
            if (expanded) expect(rect.height, bounds.height);
            if (!expanded && size.height > 700 && axis == Axis.horizontal) {
              expect(rect.overlaps(selected), isFalse);
            }
          }
        }
      }
    }
  });

  testWidgets(
      'long source starts collapsed and expanded result uses the available height',
      (tester) async {
    const original =
        'A long passage with room for more than a single short line of selected text.';
    bool expanded = false;
    bool closed = false;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [_EnglishDelegate()],
      home: Scaffold(body: StatefulBuilder(builder: (context, update) {
        return SizedBox(
            width: 300,
            height: expanded ? 580 : 270,
            child: Row(children: [
              TranslationMenu(
                  content: original,
                  expanded: expanded,
                  onExpand: () => update(() => expanded = !expanded),
                  onClose: () => closed = true),
            ]));
      })),
    ));
    final result = find.byKey(const ValueKey('selection-result'));
    expect(tester.getSize(result).height, greaterThan(210));
    expect(tester.widget<Text>(find.text(original)).maxLines, 1);
    await tester.tap(find.text(original));
    await tester.pump();
    expect(tester.widget<Text>(find.text(original)).maxLines, isNull);
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    expect(tester.getSize(result).height, greaterThan(520));
    await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
    await tester.pump();
    expect(tester.getSize(result).height, lessThan(270));
    await tester.tap(find.byIcon(Icons.close_rounded));
    expect(closed, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'narrow toolbar keeps lookup, AI skills, translation and overflow reachable at 200%',
      (tester) async {
    bool translated = false;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [_EnglishDelegate()],
      home: Scaffold(
          body: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: SizedBox(
            width: 276,
            child: ExcerptMenu(
              annoCfi: '',
              annoContent: 'kingfisher',
              id: null,
              footnote: false,
              translating: false,
              onClose: () {},
              toggleTranslationMenu: () => translated = true,
              toggleReaderNoteMenu: ({show}) {},
              toggleSearchMenu: ({show, query}) {},
              openReaderNoteMenu: (_) async {},
              onNoteCreated: (_) {},
            )),
      )),
    ));
    for (final icon in [
      Icons.menu_book_outlined,
      Icons.translate,
      Icons.auto_awesome_outlined,
      Icons.more_horiz_rounded
    ]) {
      expect(find.byIcon(icon).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.byIcon(Icons.translate));
    expect(translated, isTrue);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.headphones), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _EnglishDelegate extends LocalizationsDelegate<L10n> {
  const _EnglishDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<L10n> load(Locale locale) => SynchronousFuture<L10n>(L10nEn());

  @override
  bool shouldReload(_EnglishDelegate old) => false;
}
