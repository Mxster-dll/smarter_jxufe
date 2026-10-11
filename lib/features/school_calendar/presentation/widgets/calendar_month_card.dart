/// 校历页的**唯一一张日历卡**（2026-10-11 用户要求 + `/fluent-design`）。
///
/// 用户原话：「我希望把校历页的日历卡片换成**只有一张可以切换的**，而不是显示每一个月
/// 各一张卡片，并且我希望**增强这个日历卡片的显示，就像是一个真正的日历软件一样**，
/// 我希望优化 UI」。
///
/// 于是这一张卡同时承担「月历视图 + 月份切换」两件事：
///
/// ```
///  ‹   2026年10月   ›                [今天]      第一学期 · 第 5 教学周
///  周    一    二    三    四    五    六    日
///  第5周  28   29   30   1     2     3     4        ← 上下月补位数字（淡）
///  第6周   5    6    7    8    9   10    11
/// ```
///
/// Fluent 语法（§13 采用点收窄口径，与「学年时间线」同一档）：只取
/// `lib/design/fluent/` 的 `fluent(context)` 调色板 + `FluentType` 字号档 +
/// 4px 栅格 / 4px 圆角 / 无阴影 / 只许 semantic 色（源文件里没有任何字面色值）；
/// 卡片外壳仍是校历页的 `_WhiteCard`，**不引入 `FluentCard`** —— 免得校历页里出现
/// 两种卡片语汇。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/calendar_day_sheet.dart';

class CalendarMonthCard extends StatefulWidget {
  const CalendarMonthCard({
    super.key,
    required this.months,
    required this.index,
    required this.now,
    required this.marks,
    required this.style,
    required this.onIndexChanged,
    required this.onTapDay,
    this.subtitle,
  });

  /// 校历里的所有月份（按时间排序）。
  final List<CalendarMonth> months;

  /// 当前显示第几个月。
  final int index;

  /// 「今天」。
  final DateTime now;

  /// 「假 / 班」判定索引。
  final CalendarMarkIndex marks;

  /// 角标风格（设置页「校历」节里切换）。
  final CalendarBadgeStyle style;

  /// 切换月份（‹ › 按钮与左右滑动都会调它）。
  final ValueChanged<int> onIndexChanged;

  /// 点某一天 → 弹当日安排详情。
  final void Function(CalendarDayMark mark) onTapDay;

  /// 头部右侧的上下文（学段 / 教学周），可空。
  final String? subtitle;

  /// 日期格边长（正方形：Fluent 的日历格是方的，圆角 4）。
  static const double cellSize = 36;

  /// 月历本体 + 头部的高度（PageView 要有确定高度）。
  static double heightFor(CalendarBadgeStyle style) =>
      _headerHeight + _weekdayHeight + 8 + _rowsShown * (style.isTall ? 44 : 36);

  static const double _headerHeight = 40;
  static const double _weekdayHeight = 28;

  /// 一屏固定 6 行 —— 真实日历软件不会因为月份长短而跳高度。
  static const int _rowsShown = 6;

  /// 月历本体的最大宽度（桌面端卡片很宽 → 格子收住、居中；窄屏自然铺满）。
  static const double _gridMaxWidth = 520;

  @override
  State<CalendarMonthCard> createState() => _CalendarMonthCardState();
}

class _CalendarMonthCardState extends State<CalendarMonthCard> {
  late final PageController _pages = PageController(initialPage: widget.index);

  @override
  void didUpdateWidget(covariant CalendarMonthCard old) {
    super.didUpdateWidget(old);
    // 外部换月（‹ › /「今天」/ 换学年）→ 页面跟着动，但别和手势打架。
    if (widget.index != old.index && _pages.hasClients) {
      final current = _pages.page?.round();
      if (current != widget.index) {
        _pages.animateToPage(
          widget.index,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Header(
          months: widget.months,
          index: widget.index,
          now: widget.now,
          subtitle: widget.subtitle,
          onIndexChanged: widget.onIndexChanged,
        ),
        const SizedBox(height: 4),
        // 桌面端卡片很宽 → 月历本体收在 520 内并居中（真实日历软件不会把格子拉成
        // 120px 宽；窄屏时它自然铺满）。
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: CalendarMonthCard._gridMaxWidth,
            ),
            child: Column(
              children: [
                _WeekdayRow(style: widget.style),
                const SizedBox(height: 4),
                SizedBox(
                  height: CalendarMonthCard._rowsShown *
                      (widget.style.isTall ? 44 : 36),
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: widget.months.length,
                    onPageChanged: widget.onIndexChanged,
                    itemBuilder: (context, i) => _MonthGrid(
                      key: ValueKey(widget.months[i].label),
                      month: widget.months[i],
                      now: widget.now,
                      marks: widget.marks,
                      style: widget.style,
                      onTapDay: widget.onTapDay,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        // 底部一条极细的「当前月份进度」：第 3 / 5 张（真实日历软件的月份指示）。
        _MonthDots(
          count: widget.months.length,
          index: widget.index,
          onPick: widget.onIndexChanged,
          accent: f.accent,
        ),
      ],
    );
  }
}

/// 头部：`‹ 2026年10月 ›` + 「今天」+ 右侧上下文。
class _Header extends StatelessWidget {
  const _Header({
    required this.months,
    required this.index,
    required this.now,
    required this.onIndexChanged,
    this.subtitle,
  });

  final List<CalendarMonth> months;
  final int index;
  final DateTime now;
  final ValueChanged<int> onIndexChanged;
  final String? subtitle;

  /// 窄于这个宽度就不画右侧上下文（避免出现「第 5 教…」这种半截文字）。
  static const double _subtitleMinWidth = 560;

  int? get _todayIndex {
    final i = months.indexWhere(
      (m) => m.year == now.year && m.month == now.month,
    );
    return i < 0 ? null : i;
  }

  @override
  Widget build(BuildContext context) {
    final f = fluent(context);
    final month = months[index];
    final todayIndex = _todayIndex;
    // 窄卡上右侧上下文会被截成「第 5 教…」→ 干脆不画（标题 + 箭头 + 今天才是必留的）。
    final wide = MediaQuery.sizeOf(context).width >= _subtitleMinWidth;
    return SizedBox(
      height: CalendarMonthCard._headerHeight,
      child: Row(
        children: [
          _NavButton(
            icon: Icons.chevron_left,
            tooltip: '上一个月',
            enabled: index > 0,
            onTap: () => onIndexChanged(index - 1),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 120,
            child: Text(
              '${month.year}年${month.month}月',
              textAlign: TextAlign.center,
              style: FluentType.subtitle.copyWith(color: f.textPrimary),
            ),
          ),
          const SizedBox(width: 4),
          _NavButton(
            icon: Icons.chevron_right,
            tooltip: '下一个月',
            enabled: index < months.length - 1,
            onTap: () => onIndexChanged(index + 1),
          ),
          if (todayIndex != null && todayIndex != index) ...[
            const SizedBox(width: 12),
            TextButton(
              onPressed: () => onIndexChanged(todayIndex),
              style: TextButton.styleFrom(
                foregroundColor: f.accent,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: FluentType.caption.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('今天'),
            ),
          ],
          const Spacer(),
          if (subtitle != null && wide)
            Flexible(
              child: Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: FluentType.caption.copyWith(color: f.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// 月份切换箭头（Fluent 的 subtle 图标按钮：无边框、hover 才出底）。
class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final f = fluent(context);
    return IconButton(
      onPressed: enabled ? onTap : null,
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        foregroundColor: f.textSecondary,
        disabledForegroundColor: f.textTertiary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
    );
  }
}

/// 周一到周日的表头（周六周日淡一档 —— 与日期格同一条规则）。
class _WeekdayRow extends StatelessWidget {
  const _WeekdayRow({required this.style});

  final CalendarBadgeStyle style;

  @override
  Widget build(BuildContext context) {
    final f = fluent(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return SizedBox(
      height: CalendarMonthCard._weekdayHeight,
      child: Row(
        children: [
          SizedBox(
            width: _MonthGrid.weekColumnWidth,
            child: Text(
              '周',
              textAlign: TextAlign.center,
              style: FluentType.caption.copyWith(color: f.textTertiary),
            ),
          ),
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Center(
                child: Text(
                  const ['一', '二', '三', '四', '五', '六', '日'][i],
                  style: FluentType.caption.copyWith(
                    color: i >= 5 ? f.textTertiary : f.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          // 保持与网格同宽（网格右侧没有额外留白，这里也不留）。
          SizedBox(width: 1 / dpr),
        ],
      ),
    );
  }
}

/// 一个月的网格：固定 6 行 × 7 列，**含上下月补位**（真实日历软件的样子）。
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    super.key,
    required this.month,
    required this.now,
    required this.marks,
    required this.style,
    required this.onTapDay,
  });

  final CalendarMonth month;
  final DateTime now;
  final CalendarMarkIndex marks;
  final CalendarBadgeStyle style;
  final void Function(CalendarDayMark mark) onTapDay;

  static const double weekColumnWidth = 40;
  static const int _rows = 6;

  /// 该月 1 号是周几（1 = 周一）。
  int get _firstWeekday => DateTime(month.year, month.month, 1).weekday;

  int get _daysInMonth => DateTime(month.year, month.month + 1, 0).day;

  /// 教务给的「教学周次 + 标注」索引：`(day) -> 行`。
  Map<int, ({String? weekNo, CalendarDayKind? kind})> get _byDay {
    final out = <int, ({String? weekNo, CalendarDayKind? kind})>{};
    for (final row in month.rows) {
      for (var i = 0; i < row.days.length; i++) {
        final d = row.days[i];
        if (d == null) continue;
        out[d] = (weekNo: row.weekNo, kind: row.kindAt(i));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final byDay = _byDay;
    final rows = <Widget>[];
    final lead = _firstWeekday - 1; // 周一格为 0

    for (var r = 0; r < _rows; r++) {
      // 这一行的教学周次 = 该行里第一个「本月日期」的周次（补位格里没有周次）。
      String? weekNo;
      for (var c = 0; c < 7; c++) {
        final cellDay = r * 7 + c - lead + 1;
        if (cellDay >= 1 && cellDay <= _daysInMonth) {
          weekNo = byDay[cellDay]?.weekNo;
          if (weekNo != null && weekNo.trim().isNotEmpty) break;
        }
      }
      // 「本周」= 这一行含今天（只有本月含今天时才高亮）。
      final isCurrentWeek = month.year == now.year &&
          month.month == now.month &&
          now.day >= r * 7 + 1 - lead &&
          now.day <= r * 7 + 7 - lead;
      rows.add(
        SizedBox(
          height: style.isTall ? 44 : 36,
          child: Row(
            children: [
              SizedBox(
                width: weekColumnWidth,
                child: _WeekChip(weekNo: weekNo, isCurrent: isCurrentWeek),
              ),
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: _buildCell(context, r * 7 + c - lead + 1, c, byDay),
                ),
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _buildCell(
    BuildContext context,
    int cellDay,
    int column,
    Map<int, ({String? weekNo, CalendarDayKind? kind})> byDay,
  ) {
    final inMonth = cellDay >= 1 && cellDay <= _daysInMonth;
    if (!inMonth) {
      // 上下月补位：画数字但淡到第三档（真实日历软件都这么干）。
      final d = _adjacentDay(cellDay);
      return _DayCell(
        text: '${d.day}',
        style: style,
        isWeekend: column >= 5,
        isAdjacent: true,
      );
    }
    final date = DateTime(month.year, month.month, cellDay);
    final mark = marks.markOf(date, calendarKind: byDay[cellDay]?.kind);
    return _DayCell(
      text: '$cellDay',
      style: style,
      mark: mark,
      isWeekend: column >= 5,
      isToday:
          month.year == now.year &&
          month.month == now.month &&
          cellDay == now.day,
      // 真实日历：点哪一天都能看当天详情（没有「假/班」角标的日子也有安排可看）。
      onTap: () => onTapDay(mark),
    );
  }

  /// 补位格对应的真实日期（上个月末 / 下个月初）。
  DateTime _adjacentDay(int cellDay) => cellDay < 1
      ? DateTime(month.year, month.month, cellDay)
      : DateTime(month.year, month.month + 1, cellDay - _daysInMonth);
}

/// 一行行首的教学周胶囊（`第5周`）。
///
/// ⚠ 默认是**次级文字、不加底色**：一列 5 个红胶囊会把视线全抢走（实测截图里整列是红的、
/// 日期反而看不见）。只有「本周」那一行才用主色 —— 真实的日历软件也只高亮当前这一行。
class _WeekChip extends StatelessWidget {
  const _WeekChip({required this.weekNo, this.isCurrent = false});

  final String? weekNo;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final f = fluent(context);
    final text = weekNo?.trim() ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: isCurrent ? f.accent.withValues(alpha: .10) : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          '第$text周',
          style: FluentType.caption.copyWith(
            fontSize: 10.5,
            fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
            color: isCurrent ? f.accent : f.textTertiary,
          ),
        ),
      ),
    );
  }
}

/// 一天的格子：正方形、圆角 4（Fluent 控件圆角）、hover/按下有反馈。
class _DayCell extends StatefulWidget {
  const _DayCell({
    required this.text,
    required this.style,
    this.mark,
    this.isWeekend = false,
    this.isToday = false,
    this.isAdjacent = false,
    this.onTap,
  });

  final String text;
  final CalendarBadgeStyle style;
  final CalendarDayMark? mark;
  final bool isWeekend;
  final bool isToday;
  final bool isAdjacent;
  final VoidCallback? onTap;

  @override
  State<_DayCell> createState() => _DayCellState();
}

class _DayCellState extends State<_DayCell> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final f = fluent(context);
    final hasMark = widget.mark != null && widget.mark!.hasBadge;
    final numberColor = widget.isAdjacent
        ? f.textTertiary
        : widget.isWeekend
            ? f.textSecondary
            : f.textPrimary;

    Widget number = Text(
      widget.text,
      style: FluentType.caption.copyWith(
        fontSize: 13,
        color: widget.isToday ? f.textOnAccentPrimary : numberColor,
        fontWeight: (widget.isToday || hasMark)
            ? FontWeight.w600
            : FontWeight.w400,
      ),
    );
    if (widget.isToday) {
      number = Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: f.accent, shape: BoxShape.circle),
        child: number,
      );
    }

    final badge = hasMark
        ? calendarBadge(context, widget.mark!, widget.style)
        : null;

    Widget content;
    if (badge == null) {
      content = Center(child: number);
    } else if (widget.style == CalendarBadgeStyle.cornerTag) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          Center(child: number),
          Positioned(top: 2, right: 4, child: badge),
        ],
      );
    } else {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [number, const SizedBox(height: 2), badge],
        ),
      );
    }

    // 整格淡色底：假期淡红 / 补课淡绿 / 其它淡蓝灰（设置里的第三档风格）。
    final fill = (widget.style == CalendarBadgeStyle.filledCell && hasMark)
        ? calendarMarkColor(context, widget.mark!.kind).withValues(alpha: .10)
        : null;

    // Fluent 的指针反馈：hover = 极淡的一层；按下 = 再深一档。
    final hoverFill = f.subtleSecondary;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: fill ?? (_hover && !widget.isAdjacent ? hoverFill : null),
            borderRadius: BorderRadius.circular(4),
          ),
          child: content,
        ),
      ),
    );
  }
}

/// 月份指示：一条细线上一排小点（点一下直接跳到那个月）。
class _MonthDots extends StatelessWidget {
  const _MonthDots({
    required this.count,
    required this.index,
    required this.onPick,
    required this.accent,
  });

  final int count;
  final int index;
  final ValueChanged<int> onPick;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final f = fluent(context);
    return SizedBox(
      height: 16,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            GestureDetector(
              onTap: () => onPick(i),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: i == index ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == index ? accent : f.textTertiary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
