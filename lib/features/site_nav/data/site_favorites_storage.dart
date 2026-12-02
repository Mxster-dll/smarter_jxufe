import 'dart:convert';

/// Global preference: a set of directory URLs, independent of the account.
const siteNavPrefsBoxName = 'siteNavPrefs';
const siteNavFavoritesKey = 'favorites';

Set<String> siteFavoritesFromJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return <String>{};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return <String>{};
    return {
      for (final item in decoded)
        if (item is String && item.trim().isNotEmpty) item,
    };
  } catch (_) {
    return <String>{};
  }
}

String siteFavoritesToJson(Iterable<String> keys) =>
    jsonEncode(keys.toList(growable: false));

/// An empty set deletes the preference key, preserving the existing schema.
String? siteFavoritesStorageValue(Set<String> keys) =>
    keys.isEmpty ? null : siteFavoritesToJson(keys);
