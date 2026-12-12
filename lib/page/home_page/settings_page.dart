import 'package:anx_reader/page/settings_page/settings_page.dart';
import 'package:anx_reader/page/settings_page/ai.dart';
import 'package:anx_reader/page/settings_page/translate.dart';
import 'package:anx_reader/widgets/common/shelf_design.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/page/iap_page.dart';
import 'package:anx_reader/page/settings_page/more_settings_page.dart';
import 'package:anx_reader/page/settings_page/offline_dictionaries.dart';
import 'package:anx_reader/page/vocabulary_page.dart';
import 'package:anx_reader/providers/iap.dart';
import 'package:anx_reader/service/iap/iap_service.dart';
import 'package:anx_reader/utils/env_var.dart';
import 'package:anx_reader/widgets/settings/about.dart';
import 'package:anx_reader/widgets/settings/theme_mode.dart';
import 'package:anx_reader/widgets/settings/webdav_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.controller});

  final ScrollController? controller;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final ScrollController _scrollController =
      widget.controller ?? ScrollController();
  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = Theme.of(context).colorScheme;

    Widget link(IconData icon, String title, Widget page) => ListTile(
          leading: Icon(icon, color: colors.primary, size: 22),
          title: Text(title),
          trailing: const Icon(Icons.chevron_right_rounded, size: 20),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => page)),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          controller: _scrollController,
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            ShelfHeading(
              l10n.navBarSettings,
              trailing: InkWell(
                onTap: openAboutDialog,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: Image.asset(
                        'assets/icon/lingoshelf.png',
                        width: 23,
                        height: 23,
                        cacheWidth: 92,
                      ),
                    ),
                    const SizedBox(width: 7),
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Text(
                        l10n.appName,
                        maxLines: 1,
                        style: TextStyle(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 0, 18, 19),
              child: ChangeThemeMode(),
            ),
            ShelfGroup(
              children: [
                link(
                  Icons.translate_rounded,
                  l10n.settingsTranslate,
                  SettingsPageBody(
                    title: l10n.settingsTranslate,
                    isMobile: true,
                    sections: const TranslateSetting(),
                  ),
                ),
                if (EnvVar.enableAIFeature)
                  link(
                    Icons.auto_awesome_outlined,
                    l10n.settingsAi,
                    SettingsPageBody(
                      title: l10n.settingsAi,
                      isMobile: true,
                      sections: const AISettings(),
                    ),
                  ),
                link(
                  Icons.menu_book_outlined,
                  l10n.dictionarySettings,
                  const OfflineDictionariesPage(),
                ),
                link(
                  Icons.bookmarks_outlined,
                  l10n.vocabularyBook,
                  const VocabularyPage(),
                ),
              ],
            ),
            ShelfGroup(
              children: [
                webdavSwitch(context, setState, ref, onHome: true),
                const MoreSettings(),
                const About(),
                if (EnvVar.enableInAppPurchase)
                  ListTile(
                    title: Text(L10n.of(context).iapPageTitle),
                    leading: const Icon(Icons.star_outline),
                    subtitle: Text(
                      ref.watch(iapProvider).maybeWhen(
                            data: (state) => state.status.title(context),
                            orElse: () => L10n.of(context).iapStatusUnknown,
                          ),
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const IAPPage(),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
