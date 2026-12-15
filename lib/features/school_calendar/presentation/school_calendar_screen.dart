import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/platform_guid/presentation/guid_guide_screen.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/calendar_prefs_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/school_calendar_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/school_time_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_source.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time_timeline.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/calendar_day_sheet.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/widgets/calendar_month_card.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/widgets/school_year_timeline.dart';
import 'package:smarter_jxufe/shared/widgets/academic_year_picker.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/app_states.dart';

/// 校历页：按「学年 × 学段」展示教务公开校历。
///
/// 数据来自 jwxt.jxufe.edu.cn/public/SchoolCalendar.jsp（免登录），
/// 每个学段返回数月月历（周一起始 + 教学周次列）+ 备注（学期/假期起止）。
class SchoolCalendarScreen extends ConsumerStatefulWidget {
  const SchoolCalendarScreen({super.key});

  @override
  ConsumerState<SchoolCalendarScreen> createState() =>
      _SchoolCalendarScreenState();
}

class _SchoolCalendarScreenState extends ConsumerState<SchoolCalendarScreen> {
  late int _xn;
  late int _xq;

  /// 日历卡当前显示的月份在 `calendar.months` 里的下标（用户 2026-10-11：
  /// 「日历卡片换成只有一张可以切换的」→ 月份状态收在页面这一层，
  /// 换学年 / 换学段时跟着重置）。null = 还没定过 → 默认落在「今天」那个月。
  int? _monthIndex;

  @override
  void initState() {
    super.initState();
    final term = currentSchoolTerm(
      DateTime.now(),
      terms: ref.read(offlineSemesterTermsProvider),
    );
    _xn = term.xn;
    _xq = term.xq;
  }

  ({int xn, int xq}) get _term => (xn: _xn, xq: _xq);

  @override
  Widget build(BuildContext context) {
    final calendarAsync = ref.watch(schoolCalendarProvider(_term));
    // 小程序源学期安排（实时优先 / 内置兜底）。
    final wxArrangements = ref.watch(wxArrangementsProvider);
    final guid = ref.watch(platformGuidProvider).valueOrNull;
    // 「假/班」角标：显示偏好 + 由官方安排构建的判定索引。
    final prefs = ref.watch(calendarPrefsStoreProvider).prefs;
    final markIndex = ref.watch(calendarMarkIndexProvider);

    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('校历'),
        // 显示偏好统一收拢在全局设置页「校历」节（约定：不再做 feature-local 设置
        // 弹层），所以这里的设置按钮只显示那一节（按钮由 paneAppBar 自动追加）。
        settingsSections: const [SettingsSection.calendar],
      ),
      body: Column(
        children: [
          _buildTermSwitcher(context),
          if (calendarAsync.isRefreshing || wxArrangements.isRefreshing)
            const AppRefreshIndicator()
          else if ((calendarAsync.hasError && calendarAsync.hasValue) ||
              (wxArrangements.hasError && wxArrangements.hasValue))
            const AppRefreshIndicator(
              message: '刷新失败，仍显示已加载校历',
              active: false,
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                final term = _term;
                ref.invalidate(schoolCalendarProvider(term));
                try {
                  await ref.read(schoolCalendarProvider(term).future);
                } catch (_) {
                  return;
                }
                ref.invalidate(wxArrangementsProvider);
                try {
                  await ref.read(wxArrangementsProvider.future);
                } catch (_) {}
              },
              child: calendarAsync.when(
                loading: () => const AppLoadingState(),
                error: (error, _) => calendarAsync.hasValue
                    ? _buildCalendar(
                        context,
                        calendarAsync.value!,
                        wxArrangements,
                        guid,
                        markIndex,
                        prefs.badgeStyle,
                      )
                    : AppErrorState(
                        title: '校历加载失败',
                        error: error,
                        onRetry: () async {
                          final term = _term;
                          ref.invalidate(schoolCalendarProvider(term));
                          try {
                            await ref.read(schoolCalendarProvider(term).future);
                          } catch (_) {}
                        },
                      ),
                data: (calendar) => _buildCalendar(
                  context,
                  calendar,
                  wxArrangements,
                  guid,
                  markIndex,
                  prefs.badgeStyle,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- 学年 / 学段切换 ----------

  /// 顶部切换条：**学年 = 通用 `AcademicYearPicker`**（用户 2026-10-11：「校历页顶部使用
  /// 我们的通用学年选择器」），学段用通用分段控件。
  ///
  /// ⚠ 别再自己拼「◀ 2026-2027学年 ▶」那对 `IconButton`（收敛前就是那样，源码守卫盯着）：
  /// 通用件自带横向拖动 / 滚轮切换 / hover 展开邻年 / 触摸可用，且年份范围只有一份
  /// （`kAcademicYearMin` / `kAcademicYearMax`，口径见 §33.1 与 AGENTS.md §3）。
  Widget _buildTermSwitcher(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.card(context),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AcademicYearPicker(
                  // 窄屏（手机）用紧凑档：字号与高度一并收紧。
                  compact: constraints.maxWidth < Breakpoints.narrow,
                  initialYear: _xn,
                  onChanged: (year) => setState(() {
                _xn = year;
                _monthIndex = null; // 月份表换了 → 回到「今天」那个月
              }),
                ),
              ],
            ),
          ),
          AppSegmentedControl<int>(
            segments: [
              for (final xq in const [0, 1, 2])
                ButtonSegment(
                  value: xq,
                  label: Text(xqShortName(xq)),
                ),
            ],
            selected: {_xq},
            onSelectionChanged: (selection) =>
                setState(() => _xq = selection.single),
          ),
        ],
      ),
    );
  }

  // ---------- 校历主体 ----------

  Widget _buildCalendar(
    BuildContext context,
    SchoolCalendar calendar,
    AsyncValue<WxArrangementSnapshot> wxArrangements,
    String? guid,
    CalendarMarkIndex markIndex,
    CalendarBadgeStyle badgeStyle,
  ) {
    final now = DateTime.now();
    // 月份状态：第一次画 = 「今天」那个月（真实日历软件都这样），否则保持用户翻到的那个月；
    // 换学年 / 换学段后月份表变了 → `_monthIndex` 由 `_resetMonthTo` 重置。
    final months = calendar.months;
    if (months.isEmpty) return const SizedBox.shrink();
    var index = _monthIndex ?? _todayMonthIndex(months, now);
    if (index < 0 || index >= months.length) index = 0;
    final subtitle = _calendarCardSubtitle(now);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        // 顺序 = 时间线 → **日历视图** → 官方安排（文本）—— 用户 2026-10-11：
        // 「把校历页的日历视图放到时间线下方，把文本的『官方安排』卡片放到日历视图下方」。
        _buildSchoolYearCard(context, calendar, wxArrangements),
        const SizedBox(height: 10),
        // 日历视图 = **一张可切换的月历卡**（同日要求；形态与带位见 calendar_month_card.dart）。
        _WhiteCard(
          child: CalendarMonthCard(
            months: months,
            index: index,
            now: now,
            marks: markIndex,
            style: badgeStyle,
            subtitle: subtitle,
            onIndexChanged: (i) => setState(() => _monthIndex = i),
            onTapDay: (mark) => showCalendarDaySheet(
              context,
              mark: mark,
              termTitle: calendar.title,
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildOfficialCard(context, wxArrangements, guid),
        const SizedBox(height: 10),
        if (calendar.notes.isNotEmpty) _buildNotesCard(context, calendar.notes),
        if (badgeStyle != CalendarBadgeStyle.cornerTag)
          const SizedBox(height: 4),
        _buildBadgeLegend(context),
      ],
    );
  }

  /// 「今天」在哪个月（找不到 → 0）。
  int _todayMonthIndex(List<CalendarMonth> months, DateTime now) {
    final i = months.indexWhere(
      (m) => m.year == now.year && m.month == now.month,
    );
    return i < 0 ? 0 : i;
  }

  /// 日历卡头部右侧的上下文：教学周 + 学段名（拿不到就不写）。
  String? _calendarCardSubtitle(DateTime now) {
    final parts = <String>[];
    final tw = resolveTeachingWeek(
      now,
      terms: ref.read(offlineSemesterTermsProvider),
    );
    if (tw != null && tw.term.matches(xn: _xn, xq: _xq)) {
      parts.add('第 ${tw.week} 教学周');
    }
    final xqName = xqDisplayName(_xq);
    if (xqName.isNotEmpty) parts.add(xqName);
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// 角标图例（假 / 班 / 其它事件）。
  Widget _buildBadgeLegend(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget item(CalendarMarkKind kind, String badge, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
          decoration: BoxDecoration(
            color: AppColors.tint(
              context,
              calendarMarkColor(context, kind),
              0.12,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            badge,
            style: TextStyle(
              fontSize: 9,
              height: 1.05,
              fontWeight: FontWeight.w600,
              color: calendarMarkColor(context, kind),
            ),
          ),
        ),
        const SizedBox(width: 5),
        Text(text, style: textTheme.bodySmall?.copyWith(fontSize: 11.5)),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: [
          item(CalendarMarkKind.holiday, '假', '官方放假'),
          item(CalendarMarkKind.makeup, '班', '补课 / 调休'),
          item(CalendarMarkKind.event, '运', '其它官方事件'),
        ],
      ),
    );
  }

  /// 学年时间线卡（2026-09-27 立 · 2026-10-09 改一根单轴 · 2026-10-10 并入「关键日期」
  /// · **2026-10-11 简化：5 段 + 大事点**）。
  ///
  /// 用户 2026-10-11 原话：「现在的时间线太复杂，我希望一个就显示 5 段，三个学期和两个
  /// 假期，然后用时间点的方式在上面显示大事」。于是轴上只剩两层：
  /// - **段**（`SchoolTimelineSegment`）：3 学期（第一学期 / 第二学期 / 第二阶段）+
  ///   2 假期（寒假 / 暑假）里**已公布**的那些 —— 长度 ∝ 真实天数；教务编的占位值不画
  ///   （含「占位链」：前一段假期不可信则后面整条链不画，见 `domain/school_time_timeline.dart`）；
  /// - **大事点**（`SchoolTimelineEvent`）：小程序「官方安排」的条目，画成轴下小圆点，
  ///   **跨天的大事才配文字**（单日事件只画点，详情看下面那张「官方安排」卡）。
  ///   事件在数据里按人群重复三遍（教职工 / 本科 / 研究生）→ `schoolTimelineEvents`
  ///   按看客的培养层次过滤 + 去重。
  ///
  /// 删掉的东西（都是上一版被嫌复杂的部件）：月份刻度带、关键日期刻度带（含折线引线）、
  /// 「今天」胶囊（周次改由本卡的标题行交代）、待公布段的淡出。
  ///
  /// 轴 = `SchoolYear`（学年 = `[xn] 第一学期第一天 ~ [xn+1] 第一学期第一天 − 1 天`，
  /// 下学年未公布时退回固定窗口 09-01~08-31，只在轴上体现，**不猜结束时写进文案**）。
  /// 取不到数据（离线 / 该学年未收录）时整卡不画。
  Widget _buildSchoolYearCard(
    BuildContext context,
    SchoolCalendar calendar,
    AsyncValue<WxArrangementSnapshot> wxArrangements,
  ) {
    final xn = calendar.xn;
    final table = ref.watch(schoolTimeTableProvider(xn)).valueOrNull;
    if (table == null) return const SizedBox.shrink();
    final year = table.yearOf(xn);
    // 轴 + **固定 5 个槽位**（3 学期 + 2 假期）：已公布的写真实起止，未公布的画虚线 +
    // 只标「待公布」（位置示意）—— 用户 2026-10-11 二轮「怎么只有两段」。
    final axis = schoolTimelineAxis(table, xn);
    final slots = schoolTimelineSlots(table: table, xn: xn, axis: axis);
    if (!year.isKnown && slots.isEmpty) return const SizedBox.shrink();

    // 大事：当前学段的小程序官方安排（同一份数据也渲染在下面的「官方安排」卡里），
    // 按看客的培养层次过滤（本科 / 研究生 / 未知 → 不过滤）+ 去重。
    final term = WxcalRepository.findByTerm(
      wxArrangements.valueOrNull?.terms ?? const [],
      xn: xn,
      xq: _xq,
    );
    final events = schoolTimelineEvents(
      term?.events ?? const [],
      audience: ref.watch(calendarViewerProvider).valueOrNull?.trainLevel,
    );

    // 今天：只在「看的就是当下这个学年」时给周次说明（历史 / 未来学年没有意义）。
    final now = DateTime.now();
    final tw = resolveTeachingWeek(
      now,
      terms: ref.watch(offlineSemesterTermsProvider),
    );
    final todayNote = tw != null && tw.term.matches(xn: xn, xq: _xq)
        ? ' · 今天第 ${tw.week} 教学周'
        : '';

    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _WhiteCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionTitle(icon: Icons.school_outlined, title: '学年时间'),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '${year.label} · ${year.rangeText}$todayNote',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted(context),
                ),
              ),
            ),
            const SizedBox(height: 4),
            SchoolYearTimeline(
              axis: axis,
              slots: slots,
              events: events,
              today: year.contains(now) ? now : null,
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 小程序源「官方安排」卡 ----------
  /// 所选 (xn, xq) 对应学期的小程序校历官方安排（放假/补课/考试/军训等）。
  ///
  /// 数据源：小程序校历接口需平台 GUID（仅微信授权可得）；配置了 GUID 走实时，
  /// 否则用内置离线快照（抓取于 2026-09，新学年数据请更新快照）。
  Widget _buildOfficialCard(
    BuildContext context,
    AsyncValue<WxArrangementSnapshot> wxArrangements,
    String? guid,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final source = wxArrangements.valueOrNull?.sourceReason;

    return _WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: _SectionTitle(
                  icon: Icons.event_note_outlined,
                  title: '官方安排',
                ),
              ),
              if (source != null) Tooltip(
                message: source.description,
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _showSourceDialog(context, guid, source),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          source.isLive
                              ? Icons.cloud_done_outlined
                              : Icons.archive_outlined,
                          size: 15,
                          color: scheme.primary.withValues(alpha: 0.8),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          source.label,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.primary.withValues(alpha: 0.9),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.settings_outlined, size: 18),
                tooltip: '数据源设置',
                visualDensity: VisualDensity.compact,
                onPressed: () => _showSourceDialog(context, guid, source),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ..._officialBody(context, wxArrangements),
        ],
      ),
    );
  }

  List<Widget> _officialBody(
    BuildContext context,
    AsyncValue<WxArrangementSnapshot> wxArrangements,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return wxArrangements.when(
      loading: () => [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text('加载学期安排…', style: textTheme.bodySmall),
            ],
          ),
        ),
      ],
      error: (e, _) => wxArrangements.hasValue
          ? _officialBody(
              context,
              AsyncData(wxArrangements.value!),
            )
          : [Text(friendlyErrorText(e), style: textTheme.bodySmall)],
      data: (snapshot) {
        final arrangement = WxcalRepository.findByTerm(
          snapshot.terms, xn: _xn, xq: _xq,
        );
        final emptyReason = WxArrangementEmptyReason.forTerm(arrangement, xq: _xq);
        if (emptyReason != null) {
          return [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(emptyReason.message, style: textTheme.bodySmall),
            ),
          ];
        }
        if (arrangement == null) return const [];
        if (arrangement.style == WxArrangementStyle.paragraph) {
          return _paragraphBody(context, arrangement);
        }
        return [for (final e in arrangement.eventsByDate) _buildEventRow(context, e)];
      },
    );
  }

  /// 文字版（paragraph）学期：原文段落折叠展示，点击弹出全文。
  List<Widget> _paragraphBody(BuildContext context, WxSemesterArrangement a) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text(
          '该学年校历以文字通知发布',
          style: textTheme.bodySmall?.copyWith(color: AppColors.textMuted(context)),
        ),
      ),
      for (final para in a.notes)
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => _showParagraphDialog(context, a, para),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(
              para,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(height: 1.55),
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () => _showParagraphDialog(context, a, a.notes.join('\n')),
          icon: const Icon(Icons.open_in_full, size: 15),
          label: const Text('查看全文'),
          style: TextButton.styleFrom(
            foregroundColor: scheme.primary,
            visualDensity: VisualDensity.compact,
            textStyle: textTheme.bodySmall,
          ),
        ),
      ),
    ];
  }

  void _showParagraphDialog(
    BuildContext context,
    WxSemesterArrangement a,
    String para,
  ) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          '${xnDisplayName(a.xn)}${xqDisplayName(a.xq)}官方安排',
          style: const TextStyle(fontSize: 16),
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Text(
              para,
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(height: 1.7),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  /// 数据源说明 / 设置弹窗（填平台 GUID 后走实时）。
  void _showSourceDialog(
    BuildContext context,
    String? current,
    WxArrangementSourceReason? source,
  ) {
    final field = GlobalKey<FormFieldState<String>>();
    var value = current ?? '';
    String? error;
    var saving = false;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(wxCalendarSourceGuide.title),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  wxCalendarSourceGuide.description,
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    height: 1.6,
                    color: AppColors.textBase(context),
                  ),
                ),
                if (source != null) ...[
                  const SizedBox(height: 6),
                  Text(source.message, style: Theme.of(ctx).textTheme.bodySmall),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  key: field,
                  initialValue: value,
                  validator: (_) => error,
                  onChanged: (input) {
                    value = input;
                    if (error != null) {
                      error = null;
                      field.currentState?.validate();
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: '智慧江财平台 GUID',
                    hintText: '如 00000000-0000-4000-8000-000000000000',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '留空并保存可清除标识。${wxCalendarSourceGuide.privacyNotice}',
                  style: Theme.of(
                    ctx,
                  ).textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted(context),
                  ),
                ),
                const SizedBox(height: 2),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const GuidGuideScreen(),
                        ),
                      );
                    },
                    child: const Text('不知道 GUID？查看获取方法'),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              if (saving || !mounted) return;
              saving = true;
              final input = value.trim();
              try {
                final box = await ref.read(platformGuidBoxProvider.future);
                if (!mounted || !ctx.mounted) return;
                final saved = await savePlatformGuid(box, input);
                if (saved && mounted) {
                  ref.invalidate(platformGuidProvider);
                  if (ctx.mounted) {
                    Navigator.of(ctx).pop();
                    _toast(input.isEmpty ? '已使用内置快照' : '已保存平台标识，正在刷新校历');
                  }
                  return;
                }
                if (input == value.trim()) error = platformGuidInvalidText;
              } catch (e) {
                error = friendlyErrorText(e);
              } finally {
                saving = false;
              }
              if (ctx.mounted) field.currentState?.validate();
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  /// 单条官方安排行：icon + 日期区间 + 说明（+ 分节类别徽标）。
  Widget _buildEventRow(BuildContext context, WxCalEvent e) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final cat = e.category;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.tint(context, scheme.primary, 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(_eventIcon(e.text), size: 17, color: scheme.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.rangeText,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        e.text,
                        style: textTheme.bodyMedium?.copyWith(height: 1.4),
                      ),
                    ),
                  ],
                ),
                if (cat != null && cat.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 0.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.35),
                          width: 0.6,
                        ),
                      ),
                      child: Text(
                        cat,
                        style: textTheme.bodySmall?.copyWith(
                          fontSize: 10,
                          color: scheme.primary.withValues(alpha: 0.9),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 事件图标：按文字关键词选 icon（遵循界面图标优先偏好）。
  IconData _eventIcon(String text) {
    if (text.contains('放假') ||
        text.contains('假期') ||
        text.contains('寒假') ||
        text.contains('暑假') ||
        text.contains('元旦') ||
        text.contains('春节')) {
      return Icons.beach_access_outlined;
    }
    if (text.contains('考试') ||
        text.contains('复习') ||
        text.contains('校考') ||
        text.contains('补考')) {
      return Icons.assignment_outlined;
    }
    if (text.contains('军训')) return Icons.military_tech_outlined;
    if (text.contains('运动会')) return Icons.emoji_events_outlined;
    if (text.contains('报到') || text.contains('注册')) {
      return Icons.how_to_reg_outlined;
    }
    if (text.contains('上课') ||
        text.contains('开课') ||
        text.contains('课程结束') ||
        text.contains('补课') ||
        text.contains('上班')) {
      return Icons.school_outlined;
    }
    return Icons.event_outlined;
  }

  Widget _buildNotesCard(BuildContext context, List<String> notes) {
    final textTheme = Theme.of(context).textTheme;
    return _WhiteCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle(icon: Icons.notes_outlined, title: '备注'),
          const SizedBox(height: 6),
          for (final line in notes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                line,
                style: textTheme.bodySmall?.copyWith(
                  height: 1.6,
                  color: AppColors.textBase(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 区块标题：左侧 3px 主色竖条 + 小图标 + 标题文字。
class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;

  const _SectionTitle({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: 3,
          height: 14,
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 7),
        Icon(icon, size: 16, color: scheme.primary),
        const SizedBox(width: 5),
        Text(
          title,
          style: textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ],
    );
  }
}

/// 通用白卡：白色圆角 8 + 细描边。
class _WhiteCard extends StatelessWidget {
  final Widget child;

  const _WhiteCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant, width: 1),
      ),
      child: child,
    );
  }
}
