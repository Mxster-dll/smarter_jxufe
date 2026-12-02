/// 校历页「学年时间线」的数据口径 —— **一根单轴**上要放的槽位与大事点（纯函数）。
///
/// 用户 2026-10-09 裁定（在否掉两版「一行一段」的卡片之后）：「直接用 fluent-design
/// 设计一根单轴时间线」——即：**一条轴 = 一个学年**，轴上是固定 5 个槽位（3 学期 +
/// 2 假期）+ 大事点。**2026-10-11 三锤定音**：「学年初此学年的五个阶段时间就都公布了，
/// 学年时间里，先把三个学期放好，然后剩下的时间就是寒暑假」——所以：
///
/// - 轴范围 = [SchoolYear]（[schoolYearOrFallback] 兜底：拿不到校历用 09-01~08-31）；
/// - 三个学期用教务三个页面的真实起止（见 [schoolTimelineSlots]），两个假期 = 学期空档；
/// - 只有整页没公布（723 字节空壳）时才退化成「待公布」占位（虚线 + 不写日期）。
library;

import 'dart:math' as math;

import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';

/// 一个学年要问的三个学段（0 第一学期 / 1 第二学期 / 2 第二阶段）。
///
/// ⚠ 唯一定义在这里（原先在 `data/providers/school_time_providers.dart`，2026-10-09
/// 收上来到 domain —— 展示层与取数层都要用它，放 data 会让 domain 反向依赖）。
const List<int> schoolYearTermSegments = [0, 1, 2];

/// 槽位的两态：在校（学期 / 第二阶段）与放假（寒 / 暑假）。配色与单位都由它决定。
enum SchoolTimelineKind {
  /// 在校：学期与第二阶段。
  term,

  /// 放假：寒假 / 暑假。
  holiday,
}


String _md(DateTime d) =>
    '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 轴上的一个**大事点**（用户 2026-10-11：「用时间点的方式在上面显示大事」）。
///
/// 来源 = 小程序「官方安排」的逐条事件（[WxCalEvent]），**同一件事按人群重复三遍**
/// （教职员工 / 本科 / 研究生，实测 261 学期 30 条 → 去重后约 16 条），所以：
/// - [audience] 非空时**只留这一类人**的事件（+ 没有人群标注的），其余丢掉；
/// - 同一 `(起, 止, 文字)` 只留一条；
/// - [major] = 跨天的事件（`from != to`）：只有它才配文字标签，单日事件**只画一个点**
///   —— 一年尺度上 16 个标签排不下，而单日事件（报到 / 上课 / 补课）本来也不需要
///   标签，点开或看下面那张「官方安排」卡即可。
class SchoolTimelineEvent {
  const SchoolTimelineEvent({
    required this.date,
    required this.end,
    required this.text,
    required this.major,
  });

  /// 起始日。
  final DateTime date;

  /// 结束日（单日事件 = 与 [date] 同一天）。
  final DateTime end;

  final String text;

  /// 跨天 = 大事（配文字标签）；单日 = 只画点。
  final bool major;

  /// **点画在哪儿 = 事件区间的中点**（用户 2026-10-11 原话：「运动会、国庆假期这样的事件
  /// 由于时间段太短，我们取中点作为点的位置」）。单日事件的中点就是那一天。
  DateTime get mid =>
      date.add(Duration(days: end.difference(date).inDays ~/ 2));

  /// 点上的说明文字。
  String get label => text;

  @override
  String toString() =>
      'SchoolTimelineEvent(${_md(date)}${major ? '~${_md(end)}' : ''} $text)';
}

/// 官方安排 → 轴上的大事点（去重 + 按人群过滤 + 按时间排序）。
///
/// [audience] = 看客的培养层次（`本科生` / `研究生`）；取不到就不过滤（全留）。
/// ⚠ 人群标注在数据里是**带空格的**（`本 科 生`）→ 比较前先去掉空白。
List<SchoolTimelineEvent> schoolTimelineEvents(
  Iterable<WxCalEvent> events, {
  String? audience,
}) {
  String squash(String s) => s.replaceAll(RegExp(r'\s+'), '');
  final who = audience == null ? null : squash(audience);

  final seen = <String>{};
  final out = <SchoolTimelineEvent>[];
  for (final e in events) {
    final cat = squash(e.category ?? '');
    if (who != null && who.isNotEmpty && cat.isNotEmpty && !cat.contains(who)) {
      continue;
    }
    if (!seen.add('${e.from}|${e.to}|${e.text}')) continue;
    out.add(
      SchoolTimelineEvent(
        date: DateTime(e.from.year, e.from.month, e.from.day),
        end: DateTime(e.to.year, e.to.month, e.to.day),
        text: e.text,
        major: e.from != e.to,
      ),
    );
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

/// 学年的**固定 5 个槽位**（3 学期 + 2 假期）里的一个 —— 用户 2026-10-11 二轮：
/// 「现在的时间线里怎么只有两段」（他前一轮要的是「一个就显示 5 段，三个学期和两个假期」）。
///
/// 与 [SchoolTimelineSegment] 的分工：segment = **有真实起止**的那几段（教务已公布，
/// 含占位链的取舍）；slot = 学年的骨架里**每一个**位置，未公布的也要占位 ——
///
/// - [certain] = 起止都来自教务 → 实心条、写日期；
/// - `certain == false` → **虚线条 + 只写「待公布」**：起点已知的（如 2026 学年寒假
///   `01-16 起`）写「01-16 起 · 待公布」，完全没公布的**不写任何日期**；
/// - 未公布的槽位**位置是示意的**（在「未知窗口」里按学段顺序等分），所以**绝不写日期**
///   —— 这是「永远显示 5 段」与「不编造日期」之间的折中：形状交代结构，日期一个字不猜。
class SchoolTimelineSlot {
  const SchoolTimelineSlot({
    required this.name,
    required this.kind,
    required this.start,
    required this.end,
    required this.certain,
    required this.hasKnownStart,
    DateTime? knownEnd,
  }) : _knownEnd = knownEnd;

  /// 槽位名：`第一学期` / `寒假` / `第二学期` / `第二阶段` / `暑假`。
  final String name;

  final SchoolTimelineKind kind;

  /// 画条用的起止（未公布时是**示意位置**）。
  final DateTime start;
  final DateTime end;

  /// 起止是否都来自教务（true = 实心 + 写日期；false = 虚线 + 「待公布」）。
  final bool certain;

  /// 教务是否给了起点（false = 完全未公布，一个日期都不许写）。
  final bool hasKnownStart;

  DateTime? get knownStart => hasKnownStart ? start : null;

  final DateTime? _knownEnd;

  /// The available end date, never the drawing fallback.
  DateTime? get knownEnd => _knownEnd ?? (certain ? end : null);

  /// 含首含尾的天数（与教务文案同口径：`01-16 ~ 03-01` = 45 天）。
  int get days => end.difference(start).inDays + 1;

  /// 标签第二行：已公布写起止，只有起点就写「… 起 · 待公布」，其余只写「待公布」。
  String get rangeText {
    if (certain) return '${_md(start)} ~ ${_md(end)}';
    return hasKnownStart ? '${_md(start)} 起 · 待公布' : '待公布';
  }

  @override
  String toString() =>
      'SchoolTimelineSlot($name: $rangeText${certain ? '' : '（未公布，位置示意）'})';
}


/// **学年的 5 个槽位**（3 学期 + 2 假期，固定顺序）—— 口径由用户 2026-10-11 四轮定稿：
///
/// > 「『关键日期』里有各个学期、假期的时间段，只不过要你**访问每一个学期的关键日期后
/// > 汇总**」。
///
/// 即：每个学段页的备注（`学期开始/结束日期` + `假期开始/结束日期`）就是**该学段 + 紧跟
/// 它的那段假期**，逐页取来汇总 —— xq0 = 第一学期 + 寒假、xq1 = 第二学期、xq2 =
/// 第二阶段 + 暑假（实测 2026：09-07~01-15 / 01-16~01-19 / 01-20~07-05 / 07-06~07-31 /
/// 08-01~09-30）。派生只在页面没给时兜底（学期空档 / 学年末）。
///
/// 只有**整页没公布**（723 字节空壳，如 2027 学年三页）时才退化：槽位照占位、在「未知
/// 窗口」里等分，标 `certain == false`（虚线 + 只写「待公布」，一个日期都不写）。
List<SchoolTimelineSlot> schoolTimelineSlots({
  required SchoolTimeTable table,
  required int xn,
  required SchoolTimelineAxis axis,
}) {
  DateTime plus1(DateTime? d) => d!.add(const Duration(days: 1));
  DateTime minus1(DateTime? d) => d!.subtract(const Duration(days: 1));

  final terms = [
    for (final xq in schoolYearTermSegments) table.termAt(xn, xq),
  ];
  DateTime? termStart(int i) => terms[i]?.termStart;
  DateTime? termEnd(int i) => terms[i]?.termEnd;

  // 骨架 + 每个位置的「已知起止」（null = 教务没给）：
  //
  // ⚠ 用户 2026-10-11 四轮定音：「**『关键日期』里有各个学期、假期的时间段，只不过要你
  // 访问每一个学期的关键日期后汇总**」——即每个学段页备注里的 `学期开始/结束日期` +
  // `假期开始/结束日期` 就是该学段与紧跟它的那段假期，逐页取来**汇总**即可：
  //   · xq0 页 = 第一学期 + 寒假（2026 实测：09-07~01-15 + 01-16~01-19）
  //   · xq1 页 = 第二学期（该页没有假期行 —— 它的假期是暑假，记在 xq2 页上）
  //   · xq2 页 = 第二阶段 + 暑假（实测：07-06~07-31 + 08-01~09-30）
  // 派生（学期空档 / 学年末）**只当兜底**，页面给了就用页面的。
  final plan = <(String, SchoolTimelineKind, DateTime?, DateTime?)>[
    (xqDisplayName(0), SchoolTimelineKind.term, termStart(0), termEnd(0)),
    (
      schoolBreakName(SchoolBreakKind.winter),
      SchoolTimelineKind.holiday,
      terms[0]?.breakStart ?? (termEnd(0) == null ? null : plus1(termEnd(0))),
      terms[0]?.breakEnd ??
          (termStart(1) == null ? null : minus1(termStart(1))),
    ),
    (xqDisplayName(1), SchoolTimelineKind.term, termStart(1), termEnd(1)),
    (xqDisplayName(2), SchoolTimelineKind.term, termStart(2), termEnd(2)),
    (
      schoolBreakName(SchoolBreakKind.summer),
      SchoolTimelineKind.holiday,
      terms[2]?.breakStart ?? (termEnd(2) == null ? null : plus1(termEnd(2))),
      // xq2 页的「假期结束日期」就是暑假的结束（2026 实测 09-30）；页面没给才退到学年末。
      terms[2]?.breakEnd ?? table.yearOf(xn).lastDay,
    ),
  ];

  // 完全没公布的槽位（起点都没有）→ 在「未知窗口」里等分，位置只作示意。
  var lastKnown = axis.start;
  for (final (_, _, start, end) in plan) {
    for (final d in [start, end]) {
      if (d != null && d.isAfter(lastKnown) && !d.isAfter(axis.end)) {
        lastKnown = d;
      }
    }
  }
  final pending = <int>[
    for (var i = 0; i < plan.length; i++)
      if (plan[i].$3 == null) i,
  ];
  final share = pending.isEmpty
      ? 0
      : math.max(0, axis.end.difference(lastKnown).inDays) ~/ pending.length;

  final out = <SchoolTimelineSlot>[];
  for (var i = 0; i < plan.length; i++) {
    final (name, kind, start, end) = plan[i];
    final order = pending.indexOf(i);
    final fallbackStart = order < 0
        ? lastKnown
        : lastKnown.add(Duration(days: share * order));
    final fallbackEnd = order < 0 || order == pending.length - 1
        ? axis.end
        : lastKnown.add(Duration(days: share * (order + 1)));
    final s = start ?? fallbackStart;
    final e = end ?? fallbackEnd;
    out.add(
      SchoolTimelineSlot(
        name: name,
        kind: kind,
        start: s,
        end: e.isAfter(s) ? e : s,
        // 起止都来自教务才算「已公布」；靠等分补出来的一律标 false（虚线 + 待公布）。
        certain: start != null && end != null,
        hasKnownStart: start != null,
        knownEnd: end,
      ),
    );
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

/// 轴的投影：把「日期 → 0..1 的轴位置」这件事收在一处（展示层只做像素换算）。
///
/// [start] / [end] 是轴的两端（含）；轴外的日期夹到端头。
class SchoolTimelineAxis {
  const SchoolTimelineAxis({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  int get totalDays => end.difference(start).inDays;

  /// [day] 在轴上的位置（0 = 轴首，1 = 轴尾）；越界夹取。
  double fractionOf(DateTime day) {
    final total = totalDays;
    if (total <= 0) return 0;
    final f = day.difference(start).inDays / total;
    return f.clamp(0.0, 1.0);
  }

  /// 槽位的 `(起, 止)` 位置（未公布的槽位用的是**示意位置**，见 [SchoolTimelineSlot]）。
  (double, double) spanOfSlot(SchoolTimelineSlot slot) =>
      (fractionOf(slot.start), fractionOf(slot.end));

  @override
  String toString() => 'SchoolTimelineAxis($start ~ $end, $totalDays 天)';
}

/// 学年的轴：**用真实年月**（[SchoolYear.firstDay] ~ [SchoolYear.lastDay]），
/// 结束日未公布时退回固定窗口 —— 轴必须两端都有日期才画得出来。
SchoolTimelineAxis schoolTimelineAxis(SchoolTimeTable? table, int xn) {
  final year = schoolYearOrFallback(table, xn);
  return SchoolTimelineAxis(
    start: year.firstDay ?? DateTime(xn, 9, 1),
    end: year.lastDay ?? DateTime(xn + 1, 8, 31),
  );
}
