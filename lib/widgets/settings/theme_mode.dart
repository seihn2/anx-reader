import 'package:anx_reader/l10n/generated/L10n.dart';
import 'package:anx_reader/utils/theme_mode_to_string.dart';
import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/widgets/common/anx_segmented_button.dart';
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
    return AnxSegmentedButton<String>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
        selectedBackgroundColor: Theme.of(context).colorScheme.primary,
        selectedForegroundColor: Theme.of(context).colorScheme.onPrimary,
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      segments: <SegmentButtonItem<String>>[
        SegmentButtonItem(
          value: 'auto',
          label: L10n.of(context).settingsSystemMode,
          icon: MediaQuery.sizeOf(context).width < 350 ||
                  MediaQuery.textScalerOf(context).scale(13) > 17
              ? null
              : const Icon(Icons.brightness_auto_outlined, size: 17),
        ),
        SegmentButtonItem(
          value: 'dark',
          label: L10n.of(context).settingsDarkMode,
          icon: MediaQuery.sizeOf(context).width < 350 ||
                  MediaQuery.textScalerOf(context).scale(13) > 17
              ? null
              : const Icon(Icons.dark_mode_outlined, size: 17),
        ),
        SegmentButtonItem(
          value: 'light',
          label: L10n.of(context).settingsLightMode,
          icon: MediaQuery.sizeOf(context).width < 350 ||
                  MediaQuery.textScalerOf(context).scale(13) > 17
              ? null
              : const Icon(Icons.light_mode_outlined, size: 17),
        ),
      ],
      selected: {_themeMode},
      onSelectionChanged: (Set<String> newSelection) {
        final String mode = newSelection.first;
        Prefs().saveThemeModeToPrefs(mode);
        setState(() {
          _themeMode = mode;
        });
      },
    );
  }
}
