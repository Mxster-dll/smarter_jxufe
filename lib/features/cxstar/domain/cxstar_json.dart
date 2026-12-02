/// Parses the platform's integer fields, which alternate between numbers and
/// numeric strings across endpoints.
int cxstarNum(Object? raw) {
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? 0;
  return 0;
}
