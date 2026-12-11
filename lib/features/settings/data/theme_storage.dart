/// Flutter-free storage contract for theme preferences.
library;

import 'package:smarter_jxufe/features/settings/domain/theme_accent_names.dart';

const String themePrefsBoxName = 'themePrefs';
const String themeModePrefsKey = 'themeMode';
const String themeAccentPrefsKey = 'themeAccent';

const themeModeOptions = <({String id, String label, String description})>[
  (id: 'system', label: '跟随系统', description: '随系统的深色 / 浅色设置自动切换'),
  (id: 'light', label: '浅色', description: '始终使用浅色外观'),
  (id: 'dark', label: '深色', description: '始终使用深色外观'),
];

Set<String> get kThemeModeNames => themeModeOptions.map((option) => option.id).toSet();

String themeModeOptionLabel(String id) =>
    themeModeOptions.firstWhere((option) => option.id == id).label;

String themeModeOptionDescription(String id) =>
    themeModeOptions.firstWhere((option) => option.id == id).description;

List<Map<String, String>> get themeModeOptionDetails => [
  for (final option in themeModeOptions)
    {'id': option.id, 'label': option.label, 'description': option.description},
];

String storedThemeModeName(String? raw) =>
    kThemeModeNames.contains(raw) ? raw! : 'system';

String storedThemeAccentName(String? raw) =>
    kThemeAccentNames.contains(raw) ? raw! : 'campusRed';
