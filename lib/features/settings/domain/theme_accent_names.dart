/// Flutter-free names for the supported theme accent presets.
///
/// The GUI maps these names to concrete colors; the kernel uses the same set
/// to validate writes without importing Flutter.
const kThemeAccentOptions = <({String id, String label})>[
  (id: 'campusRed', label: '校红'),
  (id: 'blue', label: '蓝'),
  (id: 'purple', label: '紫'),
  (id: 'stoneBlue', label: '石青'),
  (id: 'graphite', label: '深灰'),
];

List<String> get kThemeAccentNames =>
    kThemeAccentOptions.map((option) => option.id).toList(growable: false);

String themeAccentOptionLabel(String id) =>
    kThemeAccentOptions.firstWhere((option) => option.id == id).label;

List<Map<String, String>> get themeAccentOptionDetails => [
  for (final option in kThemeAccentOptions)
    {'id': option.id, 'label': option.label},
];
