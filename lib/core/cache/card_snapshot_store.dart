import 'dart:convert';

import 'package:hive/hive.dart';

/// Local snapshots for remotely refreshed cards. Identity, TTL, serialization
/// and meaningful data differences are owned by the caller.
class CardSnapshotStore<T> {
  const CardSnapshotStore({
    required this.boxName,
    required this.version,
    required this.maxAge,
    required this.encode,
    required this.decode,
  });

  final String boxName;
  final int version;
  final Duration maxAge;
  final Map<String, dynamic> Function(T) encode;
  final T? Function(Map<String, dynamic>) decode;

  /// Apply the same age limit to in-memory and on-disk snapshots.
  bool isRecent(DateTime savedAt, DateTime now) {
    final age = now.difference(savedAt);
    return !age.isNegative && age <= maxAge;
  }

  Future<({T value, DateTime savedAt})?> read(String key) async {
    try {
      final box = await Hive.openBox<String>(boxName);
      final raw = box.get(key);
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic> || json['version'] != version) {
        return null;
      }
      final timestamp = json['savedAt'];
      final savedAt = timestamp is String ? DateTime.tryParse(timestamp) : null;
      if (savedAt == null || !isRecent(savedAt, DateTime.now())) return null;
      final payload = json['payload'];
      if (payload is! Map<String, dynamic>) return null;
      final value = decode(payload);
      return value == null ? null : (value: value, savedAt: savedAt);
    } catch (_) {
      // Corrupt/unsupported local data is indistinguishable from a cache miss.
      return null;
    }
  }

  Future<void> write(String key, T value, DateTime savedAt) async {
    try {
      final box = await Hive.openBox<String>(boxName);
      await box.put(key, jsonEncode({
        'version': version,
        'savedAt': savedAt.toIso8601String(),
        'payload': encode(value),
      }));
    } catch (_) {
      // Local persistence must not prevent showing a fresh remote result.
    }
  }
}
