/// Shared storage identifiers for the campus-map display preference.
///
/// Kept in a pure Dart module so both the Flutter preference store and the
/// application kernel can read and write the same Hive value.
const campusMapPreferencesBoxName = 'campusMapPrefs';
const campusMapStylePreferenceKey = 'style';
