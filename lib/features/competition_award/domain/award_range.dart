import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time.dart'
    show schoolYearFallback;
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';

import 'award_calc.dart';

enum AwardRangePreset {
  currentTerm('current-term', '本学期'),
  currentYear('current-year', '本学年'),
  recentYear('recent-year', '近一年'),
  all('all', '全部');

  const AwardRangePreset(this.id, this.label);

  final String id;
  final String label;
}

/// 预设 → 手选区间；`null` = 不设区间（全部计入）。
///
/// - 「本学期」优先取校历快照里的**真实起止**（与课表 / 校历同源，见
///   `school_term.dart` 的「当下学期」唯一口径），快照取不到才按学段推：
///   第一学期 `[xn]-09-01 ~ [xn+1]-01-31`、第二学期 `[xn+1]-02-01 ~ [xn+1]-08-31`；
/// - 「本学年」= `[xn]-09-01 ~ [xn+1]-08-31`（走 `schoolYearFallback`，学年窗口
///   算术的唯一出处在 `school_calendar/domain/school_time.dart`）；
/// - 「近一年」= 今天往前 365 天；
/// - 「全部」= null（回到「不筛日期」的默认口径）。
AwardDateRange? awardRangeOfPreset(
  AwardRangePreset preset, {
  required DateTime now,
  List<WxSemesterArrangement> terms = const [],
}) {
  if (preset == AwardRangePreset.all) return null;
  if (preset == AwardRangePreset.recentYear) {
    return AwardDateRange(now.subtract(const Duration(days: 365)), now);
  }
  final term = currentSchoolTerm(now, terms: terms);
  if (preset == AwardRangePreset.currentYear) {
    // 学年窗口的算术唯一出处在 `school_calendar/domain/school_time.dart`
    // （本函数是同步纯函数、拿不到校历时间表 → 用固定口径兜底）。
    final year = schoolYearFallback(term.xn);
    return AwardDateRange(year.firstDay!, year.lastDay!);
  }
  for (final t in terms) {
    if (t.matches(xn: term.xn, xq: term.xq)) {
      return AwardDateRange(t.start, t.end);
    }
  }
  return term.xq == 0
      ? AwardDateRange(DateTime(term.xn, 9, 1), DateTime(term.xn + 1, 1, 31))
      : AwardDateRange(
          DateTime(term.xn + 1, 2, 1),
          DateTime(term.xn + 1, 8, 31),
        );
}
