/// Flutter-free on-disk contract for shared AI settings.
library;

import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';

const String aiSettingsBoxName = 'aiSettings';
const String aiSettingsStorageKey = 'settings';

String newAiConfigId() => const Uuid().v4();

String encodeAiSettings(AiSettings settings) => jsonEncode(settings.toJson());

AiSettings decodeAiSettings(String? raw) {
  if (raw == null || raw.trim().isEmpty) return AiSettings.empty;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return AiSettings.fromJson(Map<String, dynamic>.from(decoded));
    }
  } catch (_) {
    // Bad local settings fall back to the domain's safe empty configuration.
  }
  return AiSettings.empty;
}
