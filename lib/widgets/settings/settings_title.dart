import 'package:anx_reader/main.dart';
import 'package:anx_reader/widgets/settings/settings_section.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

Widget settingsTitle({
  required Icon icon,
  required String title,
  required bool isMobile,
  required int id,
  required int selectedIndex,
  required Function setDetail,
  required Widget subPage,
  required List<String> subtitle,
}) {
  BuildContext context = navigatorKey.currentContext!;
  return ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
    leading: Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(12)),
      child: IconTheme(
          data: IconThemeData(
              size: 21, color: Theme.of(context).colorScheme.primary),
          child: icon),
    ),
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    selected: !isMobile && selectedIndex == id,
    subtitle: Text(subtitle.join(' · '),
        maxLines: 2, overflow: TextOverflow.ellipsis),
    onTap: () {
      if (!isMobile) {
        setDetail(subPage, id);
        return;
      }
      Navigator.push(
        context,
        CupertinoPageRoute(builder: (context) => subPage),
      );
    },
  );
}

Widget settingsSections({
  required List<AbstractSettingsSection> sections,
}) {
  // return SettingsList(sections: sections);
  return ListView.builder(
    itemCount: sections.length,
    itemBuilder: (context, index) {
      return sections[index];
    },
  );
}
