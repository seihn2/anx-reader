import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/providers/sync.dart';
import 'package:anx_reader/utils/webdav/test_webdav.dart';
import 'package:anx_reader/widgets/settings/settings_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

AbstractSettingsTile webdavSwitch(
  BuildContext context,
  Function setState,
  WidgetRef ref, {
  bool onHome = false,
}) {
  final title = Text(L10n.of(context).settingsSyncEnableWebdav);
  final enabled = Prefs().webdavStatus;
  Future<void> toggle(bool value) async {
    setState(() {
      Prefs().saveWebdavStatus(value);
    });
    if (value) {
      final result = await testEnableWebdav();
      if (!context.mounted) return;
      if (!result) {
        setState(() {
          Prefs().saveWebdavStatus(!value);
        });
      } else {
        Sync().init();
        chooseDirection(ref);
      }
    }
  }

  if (onHome) {
    return CustomSettingsTile(
      child: SwitchListTile(
        secondary: const Icon(Icons.cloud_sync_outlined, size: 22),
        title: FittedBox(
          alignment: AlignmentDirectional.centerStart,
          fit: BoxFit.scaleDown,
          child: title,
        ),
        value: enabled,
        onChanged: toggle,
      ),
    );
  }
  return SettingsTile.switchTile(
    leading: const Icon(Icons.cloud_sync_outlined),
    initialValue: enabled,
    onToggle: toggle,
    title: title,
  );
}
