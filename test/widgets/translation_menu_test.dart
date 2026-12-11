import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/l10n/generated/L10n_en.dart';
import 'package:anx_reader/service/translate/index.dart';
import 'package:anx_reader/widgets/common/axis_flex.dart';
import 'package:anx_reader/widgets/context_menu/translation_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('AI results are taller and shrink to the space below the toolbar',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    Prefs().prefs = await SharedPreferences.getInstance();
    Prefs().translateService = TranslateService.ai;
    Widget menu(double availableHeight) => MaterialApp(
          localizationsDelegates: const [_EnglishDelegate()],
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 350,
                height: availableHeight,
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: 60),
                    Flexible(
                      child: AxisFlex(
                        axis: Axis.horizontal,
                        children: [
                          TranslationMenu(
                            content: 'Original excerpt',
                            decoration: BoxDecoration(),
                            axis: Axis.horizontal,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    final scrollView = find.descendant(
      of: find.byType(TranslationMenu),
      matching: find.byType(SingleChildScrollView),
    );
    await tester.pumpWidget(menu(500));
    expect(tester.getSize(scrollView).height, 304);
    await tester.pumpWidget(menu(240));
    expect(tester.getSize(scrollView).height, 164);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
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

