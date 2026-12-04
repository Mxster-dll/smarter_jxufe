/// 日期选周的共同规则：GUI 周选择器与 CLI 共享日期格式、学期范围和周次匹配。
library;

/// 该周对应的日期范围文案（`09-21 ~ 09-27`；缺周一时返回 null）。
String? scheduleWeekRangeText(DateTime? monday) {
  if (monday == null) return null;
  String md(DateTime d) =>
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return '${md(monday)} ~ ${md(monday.add(const Duration(days: 6)))}';
}

/// 日期输入的解析结果：月 / 日必有，年可省（省了就在本学期里按月日匹配）。
typedef ScheduleDateInput = ({int month, int day, int? year});

/// 解析「日期」输入框里的文本；认不出返回 null（调用方据此报格式错）。
///
/// 认这些写法（分隔符 `-` `/` `.` 与 `年月日` 等价）：
/// `10-02`（省年份）、`2026-10-02`、`2026/10/2`、`2026.10.2`、`2026年10月2日`、
/// `20261002`。完整日期必须真的落在日历上（`02-30` 判错）。
///
/// **省年份是常规用法**：用户手边通常只有「10 月 2 日」这种信息，而学期会跨年
/// （261 学期第 1 周 = 09-07、第 20 周 = 次年 01-18），是哪一年由
/// [scheduleWeekOfDate] 在本学期区间里命中，不需要用户自己判断。
ScheduleDateInput? scheduleParseDateInput(String raw) {
  final normalized = raw
      .trim()
      .replaceAll('年', '-')
      .replaceAll('月', '-')
      .replaceAll('日', '')
      .replaceAll('/', '-')
      .replaceAll('.', '-')
      .replaceAll('－', '-');
  if (normalized.isEmpty) return null;

  final nums = normalized
      .split('-')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  int? year;
  int? month;
  int? day;
  if (nums.length == 1) {
    final only = nums.single;
    if (only.length != 8 || int.tryParse(only) == null) return null;
    year = int.parse(only.substring(0, 4));
    month = int.parse(only.substring(4, 6));
    day = int.parse(only.substring(6, 8));
  } else if (nums.length == 2) {
    month = int.tryParse(nums[0]);
    day = int.tryParse(nums[1]);
  } else if (nums.length == 3) {
    year = int.tryParse(nums[0]);
    month = int.tryParse(nums[1]);
    day = int.tryParse(nums[2]);
  } else {
    return null;
  }

  if (month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (year != null) {
    if (year < 1900 || year > 2999) return null;
    final d = DateTime(year, month, day);
    if (d.year != year || d.month != month || d.day != day) return null;
  }
  return (month: month, day: day, year: year);
}

/// 日期命中的教学周（1 起）；不在 `1..lastWeek` 内返回 null。
///
/// 逐周拿 [mondayOf] 给出的周一（周一到周日 7 天都比一遍），**不假设**周一的
/// 算法、也不要求 `mondayOf` 能回答 1 号以外的东西；因此跨年学期用省年份的
/// `01-20` 也能命中。同一学期里同一个「月-日」不会出现两次（学期 ≤ 40 周），
/// 所以省年份在学期区间内不存在歧义。
int? scheduleWeekOfDate(
  ScheduleDateInput parts, {
  required int lastWeek,
  required DateTime? Function(int week) mondayOf,
}) {
  for (int w = 1; w <= lastWeek; w++) {
    final monday = mondayOf(w);
    if (monday == null) continue;
    final start = DateTime(monday.year, monday.month, monday.day);
    for (int i = 0; i < 7; i++) {
      final d = start.add(Duration(days: i));
      if (d.month != parts.month || d.day != parts.day) continue;
      if (parts.year != null && parts.year != d.year) continue;
      return w;
    }
  }
  return null;
}

/// [raw] 一步解析成周（等价于先 [scheduleParseDateInput] 再 [scheduleWeekOfDate]）。
///
/// 只回周数 —— 弹窗里「格式错」与「不在本学期范围内」是两句不同的提示，
/// 那边分开调用；本函数供测试与将来别的调用点用。
int? scheduleWeekOfDateText(
  String raw, {
  required int lastWeek,
  required DateTime? Function(int week) mondayOf,
}) {
  final parts = scheduleParseDateInput(raw);
  if (parts == null) return null;
  return scheduleWeekOfDate(parts, lastWeek: lastWeek, mondayOf: mondayOf);
}

/// 本学期日期范围文案（`09-07 ~ 01-10`，用于「不在本学期范围内」的提示）。
String? scheduleTermRangeText({
  required int lastWeek,
  required DateTime? Function(int week) mondayOf,
}) {
  final first = mondayOf(1);
  final last = mondayOf(lastWeek);
  if (first == null || last == null) return null;
  String md(DateTime d) =>
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return '${md(first)} ~ ${md(last.add(const Duration(days: 6)))}';
}

const scheduleInvalidDateText = '认不出日期，如 10-02';
const scheduleTermDatesUnavailableText = '这个学期没有日期数据，只能按周数选择';

String scheduleOutsideTermText(String? range) =>
    '不在本学期范围内${range == null ? '' : '（$range）'}';
