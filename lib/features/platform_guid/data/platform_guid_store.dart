import 'package:hive/hive.dart';

final _platformGuidPattern = RegExp(
  r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
);

/// Extract the platform GUID from a pasted URL, log line, or raw GUID.
String? extractPlatformGuid(String raw) =>
    _platformGuidPattern.firstMatch(raw.trim())?.group(0);

/// Whether [value] is exactly the UUID-shaped identifier accepted by the GUI.
bool isValidPlatformGuid(String value) =>
    value.trim().length == 36 && _platformGuidPattern.hasMatch(value.trim());

Future<Box<String>> openPlatformGuidBox() => Hive.openBox<String>('wxPlatform');

String? normalizePlatformGuid(String? guid) {
  final value = guid?.trim();
  return (value == null || value.isEmpty) ? null : value;
}

String? readPlatformGuid(Box<String> box) => normalizePlatformGuid(box.get('guid'));

Future<void> writePlatformGuid(Box<String> box, String? guid) {
  final value = normalizePlatformGuid(guid);
  return value == null ? box.delete('guid') : box.put('guid', value);
}
