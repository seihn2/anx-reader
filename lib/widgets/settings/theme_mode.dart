import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/utils/theme_mode_to_string.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:flutter/material.dart';

class ChangeThemeMode extends StatefulWidget {
  const ChangeThemeMode({super.key});

  @override
  ChangeThemeModeState createState() => ChangeThemeModeState();
}

class ChangeThemeModeState extends State<ChangeThemeMode> {
  late String _themeMode;

  @override
  void initState() {
    super.initState();
    _themeMode = themeModeToString(Prefs().themeMode);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = Theme.of(context).colorScheme;
    final modes = [
      ('auto', l10n.settingsSystemMode, Icons.brightness_auto_outlined),
      ('dark', l10n.settingsDarkMode, Icons.dark_mode_outlined),
      ('light', l10n.settingsLightMode, Icons.light_mode_outlined),
    ];
    return Material(
      color: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final (mode, label, icon) in modes)
              Expanded(
                child: Semantics(
                  selected: mode == _themeMode,
                  button: true,
                  child: Material(
                    color: mode == _themeMode
                        ? colors.primary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        Prefs().saveThemeModeToPrefs(mode);
                        setState(() => _themeMode = mode);
                      },
                      child: SizedBox(
                        height: 44,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (MediaQuery.textScalerOf(context)
                                        .scale(14) <=
                                    20) ...[
                                  Icon(
                                    icon,
                                    size: 17,
                                    color: mode == _themeMode
                                        ? colors.onPrimary
                                        : colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: mode == _themeMode
                                        ? colors.onPrimary
                                        : colors.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
