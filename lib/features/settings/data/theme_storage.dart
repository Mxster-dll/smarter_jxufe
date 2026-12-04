/// Flutter-free storage contract for theme preferences.
library;

import 'package:smarter_jxufe/features/settings/domain/theme_accent_names.dart';

const String themePrefsBoxName = 'themePrefs';
const String themeModePrefsKey = 'themeMode';
const String themeAccentPrefsKey = 'themeAccent';

const kThemeModeNames = <String>{'system', 'light', 'dark'};

String storedThemeModeName(String? raw) =>
    kThemeModeNames.contains(raw) ? raw! : 'system';

String storedThemeAccentName(String? raw) =>
    kThemeAccentNames.contains(raw) ? raw! : 'campusRed';
