/// 网络服务的纯格式化工具（无 Flutter 依赖，便于单测）。
///
/// 服务端各字段单位不统一（时长有分钟与秒、流量有 MB 与字节、时间有毫秒与文本），
/// 展示层一律走这里，避免各页面各写一套换算。
library;

/// 流量（MB）→ 可读文本：≥1024 MB 用 GB。
String networkFormatFlow(double mb) {
  if (mb <= 0) return '0 MB';
  if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(2)} GB';
  return '${_trimNum(mb)} MB';
}

/// Shared by the home traffic tooltip and the CLI, including partial snapshots.
String networkUsageMessage({
  String planName = '',
  int useTime = 0,
  String? feedback,
  DateTime? fetchedAt,
}) {
  final time = fetchedAt?.toLocal();
  final clock = time == null ? null : [time.hour, time.minute, time.second]
      .map((part) => part.toString().padLeft(2, '0'))
      .join(':');
  return [
    '本计费周期已用流量',
    if (planName.isNotEmpty) '套餐 $planName',
    if (useTime > 0) '已用 ${networkFormatMinutes(useTime)}',
    ?feedback,
    if (clock != null) '更新于 $clock',
  ].join(' · ');
}

/// 时长（分钟）→ 「X 天 Y 小时 Z 分」（服务端用量口径为分钟）。
String networkFormatMinutes(int minutes) {
  if (minutes <= 0) return '0 分钟';
  final days = minutes ~/ (60 * 24);
  final hours = (minutes % (60 * 24)) ~/ 60;
  final mins = minutes % 60;
  final parts = <String>[
    if (days > 0) '$days 天',
    if (hours > 0) '$hours 小时',
    if (mins > 0 && days == 0) '$mins 分',
  ];
  return parts.isEmpty ? '0 分钟' : parts.join(' ');
}

/// 时长（秒，在线会话口径）→ 可读文本。
String networkFormatSeconds(int seconds) => networkFormatMinutes(seconds ~/ 60);

/// 字节 → MB / GB（在线会话的上/下行流量是字节字符串）。
String networkFormatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  return networkFormatFlow(bytes / (1024 * 1024));
}

String _trimNum(double value) {
  final fixed = value.toStringAsFixed(2);
  return fixed
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// `yyyy-MM-dd`（null → 空串）。
String networkFormatDate(DateTime? date) {
  if (date == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

/// 计费周期这个字段的**唯一叫法**（2026-10-11 · ⑦ 的 7.2）。
///
/// 学校 `/dashboard` 页面上的标签就是「计费周期：」（小程序同页照抄）；本仓从前用过
/// 另一个名字（「失」字开头那个），用户在两处找不到同一个东西 —— ⑦ 已拍板**统一**，
/// 旧名一个字符都不许再出现在 `lib/` 里（守卫盯着）。
///
/// ⚠ 住在本模块（而不是预警模块）是**依赖方向**的要求：预警要显示它，但
/// 网络服务不许反过来 import 预警（那会造出一条 feature 双向依赖环，
/// `test/core_conventions_test.dart` 的棘轮钉着）。
const String kNetFeeCycleLabel = '计费周期';

/// 计费周期文案：**起 ~ 止**（`2026-09-13 ~ 2027-02-27`）。
///
/// 缺一头就写一头（「自 X 起」/「至 Y」），两头都缺给空串 —— 由调用方写原因，
/// **不许留白也不许猜**。所有套餐都是 30 个日历日 → 到期日逐月漂移，
/// 所以任何「每月 X 号」的说法都是错的（⑦ 的硬约束）。
String netFeeCycleText({DateTime? startAt, DateTime? expireAt}) {
  final start = networkFormatDate(startAt);
  final end = networkFormatDate(expireAt);
  if (start.isEmpty && end.isEmpty) return '';
  if (start.isEmpty) return '至 $end';
  if (end.isEmpty) return '自 $start 起';
  return '$start ~ $end';
}

/// `yyyy-MM-dd HH:mm`。
String networkFormatDateTime(DateTime? date) {
  if (date == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${networkFormatDate(date)} ${two(date.hour)}:${two(date.minute)}';
}

/// `yyyy-MM-dd HH:mm:ss`（明细用）。
String networkFormatDateTimeFull(DateTime? date) {
  if (date == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${networkFormatDateTime(date)}:${two(date.second)}';
}

/// 密码掩码（与「我的邮箱」同款：等长星号）。
String networkMaskPassword(String password) =>
    password.isEmpty ? '' : '*' * password.length;

/// 证件号仅展示前三位和后四位；较短的值全部遮盖。
String networkMaskIdNumber(String idNumber) {
  if (idNumber.length <= 8) return '*' * idNumber.length;
  return '${idNumber.substring(0, 3)}****${idNumber.substring(idNumber.length - 4)}';
}

/// MAC 加连字符（`66778899AABB` → `66-77-88-99-AA-BB`）；已带分隔符则原样返回。
String networkFormatMac(String mac) {
  final raw = mac.trim();
  if (raw.isEmpty || raw.contains('-') || raw.contains(':')) return raw;
  if (raw.length != 12) return raw;
  final buffer = StringBuffer();
  for (var i = 0; i < raw.length; i += 2) {
    if (i > 0) buffer.write('-');
    buffer.write(raw.substring(i, i + 2));
  }
  return buffer.toString();
}
