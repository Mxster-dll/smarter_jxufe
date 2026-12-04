/// 分钟 → 「X 小时 Y 分」/「Y 分」。
String cxstarDurationText(int minutes) {
  if (minutes <= 0) return '0 分';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h <= 0) return '$m 分';
  if (m == 0) return '$h 小时';
  return '$h 小时 $m 分';
}
