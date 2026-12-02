/// 「找空闲教室」页 —— 公共查询里那两个子功能（原网页 SB11 / SB12）。
///
/// - **按时间找教室**（SB11 分周次/节次查看空闲教室）：选教学周 + 星期 + 节次
///   → 列出这些天这些节次都空着的教室；
/// - **按教室查空闲**（SB12 分教室查看空闲周次/节次）：选一间教室
///   → 看它每一周的空闲时段，以及「整学期每周都空」的固定时段。
///
/// ⚠ 两个功能**都不打原网页那两个端点**（SB11 恒空、SB12 一次回 94 MB，实测见
/// `domain/classroom_free.dart` 文件头）：只用一个**教室课表报表**
/// （`PublicQueryKind.classroom`）拿整个校区/整栋楼的占用，其余在客户端算。
///
/// ## 界面口径（用户 2026-09-19 二/三轮）
/// - 节次 = **1-12 每节独立**（不再是 `1-2 / 3-5` 那种大节档）；
/// - 进页面时按「现在」自动选中一段：**从当前节数**（不在上课时间就**从下节课开始**）
///   到「下一个节点」（相邻两节间隔 > 1 小时）前的最后一节课 —— 见
///   `domain/classroom_free.dart` 的 [classroomAutoPeriodRange]；点「按现在时间」可重算，
///   手动勾过任一节之后不再被自动覆盖。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/classroom_alias_store.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/providers/public_query_providers.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/classroom_free.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query_defaults.dart';
import 'package:smarter_jxufe/features/ims/public_query/presentation/classroom_free_view.dart';
import 'package:smarter_jxufe/features/ims/public_query/presentation/classroom_period_liquid.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/providers/live_class_providers.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/period_time.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/design/app_card.dart';

/// 星期 / 节次胶囊之间的间距。
const double kClassroomChipGap = 6;

/// 两个子功能。
enum ClassroomFreeMode {
  byTime('按时间找教室'),
  byRoom('按教室查空闲');

  const ClassroomFreeMode(this.label);

  final String label;
}

class ClassroomFreeScreen extends ConsumerStatefulWidget {
  const ClassroomFreeScreen({
    super.key,
    this.mode = ClassroomFreeMode.byTime,
    this.roomName = '',
    this.now,
  });

  final ClassroomFreeMode mode;

  /// 从「按时间找教室」点某一行进来的那间教室（模式 B 预选）。
  final String roomName;

  /// 注入「今天」，用于「星期默认选今天」的确定性断言（生产不传 = 真实时间）。
  ///
  /// 先例：`ge_deadline_card` 与 `CompetitionAwardScreen` 的 `now` 参数同理。
  final DateTime? now;

  @override
  ConsumerState<ClassroomFreeScreen> createState() =>
      _ClassroomFreeScreenState();
}

class _ClassroomFreeScreenState extends ConsumerState<ClassroomFreeScreen> {
  late ClassroomFreeMode _mode = widget.mode;
  PublicQueryTerm? _term;
  String _campus = '';
  String _building = '';
  late int _week;

  /// 「今天」——「星期」默认就选它（用户 2026-09-19：「时间自动选到今天」）。
  ///
  /// 不是 `final`：点「按现在时间」会重新取一次（见 [_resetPeriodsToNow]）。
  late DateTime _now = widget.now ?? DateTime.now();

  /// 选中的星期（**多选**，默认只有今天那一天）。
  late final Set<int> _weekdays = {_now.weekday};

  /// 用户**手选**的节次（多选，1-12 每节独立）。
  ///
  /// 用户 2026-09-19 二轮：「节数不要 1-2、3-5 这样，而是 1-12 每个都独立」。
  /// 只有 [_periodsTouched] 为真时它才生效；否则用「按现在时间」自动算出的那一段。
  final Set<int> _periods = <int>{};

  /// 用户是否动过节次 chip：动过之后不再被自动选段覆盖。
  bool _periodsTouched = false;

  /// 拖动选择（用户 2026-09-20 八轮：「我希望支持拖动选择」）的三个临时量。
  ///
  /// - [_periodDragAnchor] = 按下那一格（拖动的固定端）；
  /// - [_periodDragBase] = 起手瞬间的选中集合（每次移动都从它重算，所以「拖回来」
  ///   等于原样撤销，不需要额外手势）；
  /// - [_periodDragSelecting] = 本次拖动是「选中」还是「取消」——**由起手那格的状态决定**：
  ///   起手格原来选着 → 整段取消，原来没选 → 整段选中（与画图工具的笔刷同一直觉）。
  int? _periodDragAnchor;
  Set<int>? _periodDragBase;
  bool _periodDragSelecting = true;

  /// 本次拖动上一次落到的节次（同一格里继续移动不必重算）。
  int? _periodDragTarget;

  /// 每一节次格的几何句柄：拖动时按「指针到哪一格的矩形最近」定位（落在 6px 缝里
  /// 也能命中，跨行拖动同样成立）。
  final Map<int, GlobalKey> _periodCellKeys = {
    for (var p = 1; p <= schedulePeriodCount; p++) p: GlobalKey(),
  };

  bool _includeWeekend = true;
  int _minPeriods = 1;

  /// 模式 B 选中的教室（来自下拉清单；可能还没在清单里出现 → 只有名字）。
  ClassroomInfo? _room;

  /// 是否已经按「我的校区」预填过（只做一次，之后尊重用户选择）。
  bool _campusDefaultApplied = false;

  /// 是否已经按设置页「默认教学楼」预填过（同上，只做一次）。
  bool _buildingDefaultApplied = false;

  @override
  void initState() {
    super.initState();
    final terms = ref.read(offlineSemesterTermsProvider);
    _week = publicQueryDefaultWeek(_now, terms);
    if (widget.roomName.isNotEmpty) {
      _room = ClassroomInfo(code: '', name: widget.roomName);
    }
  }

  /// 教务实时作息表 —— 拿不到就退回只读缓存，再退回内置兜底表。
  ///
  /// 与课表页同口径（`schedule_screen.dart` 的 `periods`）：节次自动选段只依赖它。
  PeriodTable _periodTable() =>
      ref.watch(currentPeriodTableProvider).valueOrNull ??
      ref.watch(cachedPeriodTableProvider).valueOrNull ??
      PeriodTable.builtin;

  /// 生效中的节次：用户没动过 chip 时用「按现在时间」自动算出的那一段。
  Set<int> _effectivePeriods(({int start, int end})? auto) {
    if (_periodsTouched || auto == null) return _periods;
    return <int>{for (var p = auto.start; p <= auto.end; p++) p};
  }

  /// 生效中的节次 → 领域层的 `periodBlocks`（连续节次合并成一段，恒升序）。
  List<(int, int)> _periodBlocks(Set<int> periods) =>
      classroomPeriodRanges(periods);

  /// 点「按现在时间」：回到自动选段（注入 `now` 的测试保持确定性，不刷新时钟）。
  void _resetPeriodsToNow() {
    setState(() {
      _periodsTouched = false;
      if (widget.now == null) _now = DateTime.now();
    });
  }

  String _clockText(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  /// 自动选段的说明（用户要看得见「为什么是这几节」）。
  String _autoPeriodHint(({int start, int end}) auto) {
    final table = _periodTable();
    final startAt = table.periodOf(auto.start)?.start;
    (int, int)? next;
    for (final segment in classroomPeriodSegments(table)) {
      if (segment.$1 > auto.end) {
        next = segment;
        break;
      }
    }
    final nextAt = next == null ? null : table.periodOf(next.$1)?.start;
    final buffer = StringBuffer(
      '已按现在时间（${_clockText(_now)}）自动选中 '
      '${classroomPeriodBlocksLabel([(auto.start, auto.end)])}',
    );
    if (startAt != null) buffer.write('，第 ${auto.start} 节 $startAt 开始');
    buffer.write('；这一段到第 ${auto.end} 节为止');
    if (next != null && nextAt != null) {
      buffer.write('，下一段从第 ${next.$1} 节（$nextAt）开始');
    }
    buffer.write('。点「按现在时间」可重算。');
    return buffer.toString();
  }

  // ---------------- 请求 ----------------

  PublicQueryTerm? _effectiveTerm(List<PublicQueryTerm> terms) {
    if (_term != null) return _term;
    final resolve = currentSchoolTerm(
      _now,
      terms: ref.read(offlineSemesterTermsProvider),
    );
    return selectPublicQueryTerm(terms, year: resolve.xn, semester: resolve.xq);
  }

  /// 模式 A：整校区 / 整栋楼的教室课表（一次请求覆盖全部教室）。
  PublicQueryRequest? _timeRequest(PublicQueryTerm? term) {
    if (term == null || _campus.isEmpty) return null;
    return PublicQueryRequest(
      kind: PublicQueryKind.classroom,
      term: term,
      campusCode: _campus,
      buildingCode: _building,
    );
  }

  /// 别名表（用户登记过的「同一间教室的不同名字」）。
  ///
  /// store 是异步载入的（`ensureLoaded`）；**首帧还没读完时回落空表** ——
  /// 于是行为退回到「只有两级回落」，与加别名表之前逐字一致，不会因为载入慢而少认一间。
  ClassroomAliasTable get _aliases =>
      ref.read(classroomAliasStoreProvider).table;

  /// 模式 B：单间教室（按教室查，响应很小）。
  ///
  /// ⚠ **教室码要能兜底**：从「按时间找教室」点某一行跳过来时，那间教室来自**报表**，
  /// 报表只有名字没有教室码（`ClassroomOccupancy.code` 为空）→ 先按名字在教室清单里
  /// 找一次 `code`（`classroomInfoNamed`，与预填同口径）；实在找不到就返回 null，
  /// 页面给出「换一间」的提示，而不是发一个空码请求。
  ///
  /// 别名表（[_aliases]）交给 `classroomInfoNamed` 当**第一级**：用户登记过一次的
  /// 对照优先于任何名字猜测（口径见 `classroom_aliases.dart` 文件头）。
  ({PublicQueryRequest request, ClassroomInfo room})? _roomQuery(
    PublicQueryTerm? term,
    List<ClassroomInfo> infos,
  ) {
    final picked = _room;
    if (term == null || _campus.isEmpty || picked == null) return null;
    final room = picked.code.isEmpty
        ? classroomInfoNamed(infos, picked.name, aliases: _aliases)
        : infos.where((info) => info.code == picked.code).firstOrNull ?? picked;
    if (room == null || room.code.isEmpty) return null;
    return (
      request: PublicQueryRequest(
        kind: PublicQueryKind.classroom,
        term: term,
        campusCode: _campus,
        roomCode: room.code,
      ),
      room: room,
    );
  }

  /// 教室清单（下拉接口的 `lf_m` 实测不生效，给的是**整个校区**的教室）。
  List<ClassroomInfo> _classroomInfos() {
    if (_campus.isEmpty) return const [];
    final async = ref.watch(publicQueryClassroomsProvider('$_campus|'));
    final options = async.valueOrNull ?? const <PublicQueryOption>[];
    return parseClassroomInfos(options, deduplicateNames: false);
  }

  /// 按「我的校区」预填一次（设置页里的偏好；匹配不到就留空，绝不猜）。
  ///
  /// 匹配用 [matchPublicQueryOption]（精确 > 前缀 > 包含，已在 defaults 里单测过）。
  ///
  /// ⚠ 两条都是踩过的坑：
  /// 1. **必须 `ref.watch(myCampusStoreProvider)`**（在 `build` 里），不能 `read` ——
  ///    偏好 store 是异步加载的，`read` 不订阅，加载完成时本页不会重建，预填永远落不上；
  /// 2. **拿到值才落闸**：首帧 store 还是 null 时不能置 `_campusDefaultApplied`。
  void _applyCampusDefault(
    List<PublicQueryOption> campuses,
    String? myCampusLabel,
  ) {
    if (_campusDefaultApplied || _campus.isNotEmpty || campuses.isEmpty) return;
    if (myCampusLabel == null || myCampusLabel.isEmpty) return;
    _campusDefaultApplied = true;
    final matched = matchPublicQueryOption(campuses, myCampusLabel);
    if (matched != null) _campus = matched.code;
  }

  /// 按设置页「默认教学楼」预填一次（用户 2026-09-19：「教学楼默认选哪个是可以设置的」）。
  ///
  /// 三条口径：
  /// 1. **必须 `ref.watch(publicQueryPrefsStoreProvider)`**（在 `build` 里）—— store 异步
  ///    加载，`read` 不订阅，加载完成时本页不会重建，预填永远落不上（与「我的校区」同一个坑）；
  /// 2. **只有当前校区的楼房列表里真的有这栋楼才预选**：楼房码按校区编，跨校区不通用，
  ///    找不到就留空（绝不拿别的校区的同号码去顶）；
  /// 3. 已经预填过、或用户自己选过楼 → 不再覆盖（`_buildingDefaultApplied` / `_building` 非空）。
  void _applyBuildingDefault(
    List<PublicQueryOption> buildings,
    PublicQueryBuilding? wanted,
  ) {
    if (_buildingDefaultApplied || wanted == null || _building.isNotEmpty) {
      return;
    }
    if (_campus.isEmpty || buildings.isEmpty) return;
    _buildingDefaultApplied = true;
    _building = wanted.codeInCampus(_campus, buildings.map((b) => b.code)) ?? '';
  }

  void _refreshAll() {
    ref.invalidate(publicQueryTermsProvider);
    ref.invalidate(publicQueryCampusesProvider);
    if (_campus.isNotEmpty) {
      ref.invalidate(publicQueryClassroomsProvider('$_campus|'));
    }
  }

  // ---------------- 界面 ----------------

  @override
  Widget build(BuildContext context) {
    final termsAsync = ref.watch(publicQueryTermsProvider);
    final campusesAsync = ref.watch(publicQueryCampusesProvider);
    final terms = termsAsync.valueOrNull ?? const <PublicQueryTerm>[];
    final campuses = campusesAsync.valueOrNull ?? const <PublicQueryOption>[];
    // watch（不是 read）→「我的校区」异步加载完成时本页会重建，预填才落得上。
    final myCampusLabel = ref.watch(myCampusStoreProvider).campus?.label;
    _applyCampusDefault(campuses, myCampusLabel);
    // 同理：设置页的「默认教学楼」也是异步加载的。
    final buildings = _campus.isEmpty
        ? const <PublicQueryOption>[]
        : ref.watch(publicQueryBuildingsProvider(_campus)).valueOrNull ??
              const <PublicQueryOption>[];
    _applyBuildingDefault(
      buildings,
      ref.watch(publicQueryPrefsStoreProvider).defaultBuilding,
    );
    final term = _effectiveTerm(terms);
    // 作息表（教务实时 → 只读缓存 → 内置兜底）+「按现在时间」自动选出的那一段。
    final periodTable = _periodTable();
    final autoPeriods = classroomAutoPeriodRange(table: periodTable, now: _now);
    final periods = _effectivePeriods(autoPeriods);
    final infos = _classroomInfos();

    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('空闲教室'),
        actions: _headerActions(),
        settingsSections: const [
          SettingsSection.imsSession,
          SettingsSection.publicQuery,
        ],
      ),
      body: PaneBody(
        actions: _headerActions(),
        padding: EdgeInsets.zero,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 64),
          children: [
            _modeCard(context),
            const SizedBox(height: 12),
            ..._scopeCards(context, term, terms),
            const SizedBox(height: 12),
            if (_mode == ClassroomFreeMode.byTime)
              ..._byTimeBody(
                context,
                term,
                infos,
                periods: periods,
                auto: autoPeriods,
              )
            else
              ..._byRoomBody(context, term, infos),
          ],
        ),
      ),
    );
  }

  List<Widget> _headerActions() => [
    IconButton(
      tooltip: '刷新学期 / 教室列表',
      icon: const Icon(Icons.refresh),
      onPressed: _refreshAll,
    ),
  ];

  Widget _modeCard(BuildContext context) {
    return AppCard(
      elevation: 0,
      shape: geCardShape(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            geCardTitle(
              context,
              text: '空闲教室',
              accent: fp(context).publicQuery,
            ),
            const SizedBox(height: 10),
            AppSegmentedControl<ClassroomFreeMode>(
              segments: [
                for (final m in ClassroomFreeMode.values)
                  ButtonSegment(
                    value: m,
                    label: Text(m.label),
                    icon: Icon(
                      m == ClassroomFreeMode.byTime
                          ? Icons.schedule_outlined
                          : Icons.meeting_room_outlined,
                      size: 16,
                    ),
                  ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: 8),
            Text(
              _mode == ClassroomFreeMode.byTime
                  ? '选教学周 + 星期 + 节次，列出这些时段都空着的教室。'
                  : '选一间教室，看它每一周的空闲时段，以及整学期每周都空的固定时段。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textMuted(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 学期 + 校区 + 楼房（楼房对两个模式都生效；模式 A 的响应大小由它决定）。
  List<Widget> _scopeCards(
    BuildContext context,
    PublicQueryTerm? term,
    List<PublicQueryTerm> terms,
  ) {
    final campusesAsync = ref.watch(publicQueryCampusesProvider);
    final buildingsAsync = _campus.isEmpty
        ? null
        : ref.watch(publicQueryBuildingsProvider(_campus));
    return [
      AppCard(
        elevation: 0,
        shape: geCardShape(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              geCardTitle(
                context,
                text: '查询范围',
                accent: fp(context).publicQuery,
              ),
              const SizedBox(height: 6),
              _row(
                context,
                icon: Icons.event_note_outlined,
                label: '学年学期',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<PublicQueryTerm>(
                    key: const Key('classroomFreeTerm'),
                    isExpanded: true,
                    value: term,
                    items: [
                      for (final t in terms)
                        DropdownMenuItem(value: t, child: Text(t.name)),
                    ],
                    onChanged: (v) => setState(() => _term = v),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _row(
                context,
                icon: Icons.location_city_outlined,
                label: '校区',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('classroomFreeCampus'),
                    isExpanded: true,
                    value: _campus.isEmpty ? '' : _campus,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('请选择校区')),
                      for (final c in campusesAsync.valueOrNull ??
                          const <PublicQueryOption>[])
                        DropdownMenuItem(
                          value: c.code,
                          child: Text(c.displayName),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _campus = v ?? '';
                      _building = '';
                      _room = null;
                    }),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _row(
                context,
                icon: Icons.apartment_outlined,
                label: '楼房',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('classroomFreeBuilding'),
                    isExpanded: true,
                    value: _building,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('不限（整个校区）')),
                      for (final b in buildingsAsync?.valueOrNull ??
                          const <PublicQueryOption>[])
                        DropdownMenuItem(
                          value: b.code,
                          child: Text(b.displayName),
                        ),
                    ],
                    onChanged: (v) => setState(() => _building = v ?? ''),
                  ),
                ),
              ),
              if (_building.isEmpty && _campus.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '不选楼房 = 拉整个校区的教室课表，第一次会慢一些（几十秒）；'
                  '选定教学楼会快很多。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: AppColors.textMuted(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  /// 星期与节次共用的胶囊。不显示对勾，避免选中时改变宽度。
  Widget _classroomChoiceChip(
    BuildContext context, {
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    BorderSide? side,
    Color? selectedLabel,
    Color? selectedFill,
    Color? labelColor,
    FontWeight? labelWeight,
  }) {
    final accent = fp(context).publicQuery;
    return FilterChip(
      key: key,
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      elevation: 0,
      pressElevation: 0,
      backgroundColor: selected ? selectedFill : Colors.transparent,
      selectedColor: selectedFill,
      disabledColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      side: side ?? BorderSide(color: AppColors.stroke(context)),
      // 圆角交给外层那一块红（`_chipFill` 的 8 圆角）；胶囊自己几乎不画底，形状只影响
      // 水波纹，不再影响观感。
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight:
            labelWeight ?? (selected ? FontWeight.w600 : FontWeight.w400),
        color: labelColor ??
            (selected
                ? (selectedLabel ?? accent)
                : AppColors.textMuted(context)),
      ),
    );
  }

  /// 星期格（周一到周日）：选中 = 与节次同一档的**红实心件**。
  ///
  /// 用户 2026-09-20 四轮：「我希望按钮选中后也要显示 c62828，而不是黑色」——
  /// 从前星期格选中只有「紫色文字 + 淡描边」，在深色卡片上等于没有选中感；
  /// 现在与节次选择器共用 `AppColors.errorFill / onErrorFill`。
  Widget _weekdayChip(BuildContext context, int d) {
    final selected = _weekdays.contains(d);
    final chip = _classroomChoiceChip(
      context,
      key: Key('classroomFreeWeekday-$d'),
      label: weekdayLabel(d),
      selected: selected,
      // 与节次格同一口径：选中 = 红实心件 + **无描边**（用户 2026-09-20 六轮）；
      // 红底由下面那张 `_chipFill` 出（胶囊自己透明，连同它的 `canvasColor` 一起变红）。
      side: selected ? const BorderSide(color: Colors.transparent) : null,
      selectedLabel: selected ? AppColors.onErrorFill(context) : null,
      selectedFill: Colors.transparent,
      onTap: () => setState(() {
        if (selected) {
          _weekdays.remove(d);
        } else {
          _weekdays.add(d);
        }
      }),
    );
    if (!selected) return chip;
    return _chipFill(
      context,
      color: AppColors.errorFill(context),
      key: Key('classroomFreeWeekdayFill-$d'),
      child: chip,
    );
  }

  /// 排版、触摸和语义永远以独立格子为单位；只有下面的液体轮廓会合并。
  Widget _periodSelector(BuildContext context, Set<int> periods) => Theme(
    // 让 FilterChip 内的 Material 也透明，避免把背后的连续红底盖成一格格。
    // 节次的点击反馈由液态轮廓提供，独立水波纹会在连续红底中留下一个格子的印子。
    data: Theme.of(context).copyWith(
      canvasColor: Colors.transparent,
      chipTheme: Theme.of(context).chipTheme.copyWith(
        color: const WidgetStatePropertyAll(Colors.transparent),
      ),
      splashFactory: NoSplash.splashFactory,
      focusColor: Colors.transparent,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
    ),
    child: ClassroomPeriodLiquid(
      periods: periods,
      cellKeys: _periodCellKeys,
      spacing: kClassroomChipGap,
      color: AppColors.errorFill(context),
      outlineColor: AppColors.stroke(context),
      cellBuilder: (context, p, amount) =>
          _periodCell(context, p, periods, amount),
    ),
  );

  Widget _periodCell(
    BuildContext context,
    int p,
    Set<int> periods,
    double amount,
  ) {
    final muted = AppColors.textMuted(context);
    final onFill = AppColors.onErrorFill(context);
    // White text follows the surface only after it has grown under the glyph.
    final ink = ((amount - 0.32) / 0.46).clamp(0.0, 1.0);
    final label = Color.lerp(muted, onFill, ink)!;
    return _periodDragCell(
      p,
      periods,
      _classroomChoiceChip(
        context,
        key: Key('classroomFreePeriod-$p'),
        label: '$p',
        selected: periods.contains(p),
        selectedFill: Colors.transparent,
        labelColor: label,
        // Fixed weight keeps even proportional digits stable across the animation.
        labelWeight: FontWeight.w500,
        side: BorderSide.none,
        onTap: () => _togglePeriod(p, periods),
      ),
    );
  }

  /// 节次格的**拖动选择**包（用户 2026-09-20 八轮：「我希望支持拖动选择」）。
  ///
  /// - 只注册**横向**拖动：竖向手势仍归页面滚动，不受影响（AGENTS §3：拖拽一律用
  ///   真实指针事件驱动，不靠 hover）；
  /// - 起手那格原来是选中 → 本次拖动 = 取消整段，原来未选中 → 选中整段（笔刷口径），
  ///   于是「拖回来」就等于原样撤销；
  /// - 指针落到哪一格由 `_periodAt` 按矩形最近者判定（缝里、跨行都能命中）；
  /// - 不干扰点按：手势竞技场里横向拖动要先越过 touch slop 才会赢，轻点仍走 chip 的
  ///   `onSelected` → [_togglePeriod]。
  Widget _periodDragCell(int period, Set<int> periods, Widget child) =>
      GestureDetector(
        key: _periodCellKeys[period],
        onHorizontalDragStart: (_) => _beginPeriodDrag(period, periods),
        onHorizontalDragUpdate: (d) => _dragPeriodTo(d.globalPosition),
        onHorizontalDragEnd: (_) => _endPeriodDrag(),
        onHorizontalDragCancel: _endPeriodDrag,
        child: child,
      );

  /// 选中星期的圆角实心底。
  ///
  /// ⚠ 必须顺手把 **`canvasColor` 也染成同一块红**：`FilterChip` 的底色是 `Ink` 画在
  /// **`Material` 之上**的，而那个 Material 没有显式 `color`
  /// （`chip.dart`：`Material(elevation: …, shape: …, child: InkWell(child: Ink(decoration: …)))`
  /// —— 整句里没有 `color:`），于是它取主题的 `canvasColor`（本应用浅色 = 纯白
  /// #FFFFFF、深色 = 卡片黑）。后果实测：胶囊自己那块底色的**抗锯齿边缘会跟这层白/黑
  /// 混出一列 1px 的异色像素** —— 连续选中时每一格边上都留一条「细线」，正是用户
  /// 2026-09-20 八轮说的那条线。
  ///
  /// 把这一小块子树里的 `canvasColor` 也换成同一块红之后，红下面压着的还是红：格子的
  /// 边缘、格子之间的 6px 缝、整段两端，屏幕上全是同一个颜色，细线在物理上不可能出现。
  Widget _chipFill(
    BuildContext context, {
    required Color color,
    required Widget child,
    Key? key,
  }) => Container(
    key: key,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Theme(
      data: Theme.of(context).copyWith(canvasColor: color),
      child: child,
    ),
  );

  /// 点某一节：先接管「自动选出来的那一段」，再改这一节，之后不再被自动覆盖。
  void _togglePeriod(int p, Set<int> periods) {
    final next = <int>{...periods};
    if (next.contains(p)) {
      next.remove(p);
    } else {
      next.add(p);
    }
    setState(() {
      _periodsTouched = true;
      _periods
        ..clear()
        ..addAll(next);
    });
  }

  /// 拖动选择开始：记锚点、起手快照、本次是选还是取消。
  void _beginPeriodDrag(int period, Set<int> effective) {
    _periodDragAnchor = period;
    _periodDragBase = <int>{...effective};
    _periodDragSelecting = !effective.contains(period);
    _periodDragTarget = period;
  }

  /// 指针移到别的一格才重算（同一格内继续移动是空操作）。
  void _dragPeriodTo(Offset globalPosition) {
    final period = _periodAt(globalPosition);
    if (period == null || period == _periodDragTarget) return;
    _periodDragTarget = period;
    final anchor = _periodDragAnchor;
    final base = _periodDragBase;
    if (anchor == null || base == null) return;
    final lo = anchor <= period ? anchor : period;
    final hi = anchor <= period ? period : anchor;
    final next = <int>{...base};
    for (var p = lo; p <= hi; p++) {
      if (_periodDragSelecting) {
        next.add(p);
      } else {
        next.remove(p);
      }
    }
    setState(() {
      _periodsTouched = true;
      _periods
        ..clear()
        ..addAll(next);
    });
  }

  void _endPeriodDrag() {
    _periodDragAnchor = null;
    _periodDragBase = null;
    _periodDragTarget = null;
  }

  /// 指针现在压在哪一格：取**矩形距离最近**的那一格。
  ///
  /// 用「点到格子的矩形距离」而不是直接判包含，是为了让落在格子之间 6px 缝里、乃至
  /// 拖出节次区（屏幕上更靠外）的指针也有确定归属 —— 拖到最右端外面就是第 12 节，
  /// 拖到下一行越界也会落到那一行最近的格子。
  int? _periodAt(Offset globalPosition) {
    int? best;
    var bestDistance = double.infinity;
    for (final entry in _periodCellKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final dx = globalPosition.dx < rect.left
          ? rect.left - globalPosition.dx
          : (globalPosition.dx > rect.right
                ? globalPosition.dx - rect.right
                : 0.0);
      final dy = globalPosition.dy < rect.top
          ? rect.top - globalPosition.dy
          : (globalPosition.dy > rect.bottom
                ? globalPosition.dy - rect.bottom
                : 0.0);
      final distance = dx * dx + dy * dy;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = entry.key;
      }
    }
    return best;
  }
  // ---------------- 模式 A：按时间找教室 ----------------

  List<Widget> _byTimeBody(
    BuildContext context,
    PublicQueryTerm? term,
    List<ClassroomInfo> infos, {
    required Set<int> periods,
    required ({int start, int end})? auto,
  }) {
    final request = _timeRequest(term);
    return [
      _whenCard(context, periods: periods, auto: auto),
      const SizedBox(height: 12),
      if (request == null)
        _noticeCard(
          context,
          Icons.touch_app_outlined,
          '先选一个校区',
          '教室是按校区排的 —— 选好校区（可选再选一栋楼）再挑周次和节次。',
        )
      else
        ..._timeResult(context, request, infos, periods: periods),
    ];
  }

  Widget _whenCard(
    BuildContext context, {
    required Set<int> periods,
    required ({int start, int end})? auto,
  }) {
    return AppCard(
      elevation: 0,
      shape: geCardShape(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            geCardTitle(
              context,
              text: '时间条件',
              accent: fp(context).publicQuery,
            ),
            const SizedBox(height: 6),
            _row(
              context,
              icon: Icons.calendar_view_week_outlined,
              label: '教学周',
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  key: const Key('classroomFreeWeek'),
                  isExpanded: true,
                  value: _week,
                  items: [
                    for (var w = 1; w <= kClassroomFreeWeeks; w++)
                      DropdownMenuItem(value: w, child: Text('第 $w 周')),
                  ],
                  onChanged: (v) => setState(() => _week = v ?? 1),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '星期（可多选，默认今天；选几个就要求这几天都空）',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textMuted(context),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: kClassroomChipGap,
              runSpacing: 4,
              children: [
                for (var d = 1; d <= 7; d++) _weekdayChip(context, d),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    '节次（1-12 每节独立，可多选 —— 勾中的节次都空才列出）',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted(context),
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('classroomFreePeriodAuto'),
                  onPressed: _resetPeriodsToNow,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 26),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('按现在时间'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _periodSelector(context, periods),
            if (auto != null && !_periodsTouched) ...[
              const SizedBox(height: 6),
              Text(
                _autoPeriodHint(auto),
                key: const Key('classroomFreePeriodAutoHint'),
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: AppColors.textMuted(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 报表失败时的文案。
  ///
  /// ⚠ 教务在**整个校区**那种超大报表上会翻车：实测同一会话打
  /// `dykb.GS1.jsp?kblx=jsikb`（不选楼房 = 整校区，1.7 MB）时服务端有时直接回
  /// 那张 `凭证已失效` 的 alert 页（「凭证已失效，请重新登录！」）——**登录并没有过期**
  /// （同一时刻 klass / course 报表都正常，选一栋楼房的教室课表也正常）。
  /// 所以这里必须把话说清楚，并直接给「先选楼房」这条可执行的路。
  String _reportErrorMessage(Object? error) {
    final text = '$error';
    if (_building.isEmpty && text.contains('凭证')) {
      return '教务这一趟没返回数据：整个校区的教室课表太大，服务端直接回了'
          '「凭证已失效」页（不是你的登录过期 —— 同一个会话查班级/课程课表都正常）。\n'
          '先在上面「楼房」里选一栋教学楼再查，或者点「重试」。';
    }
    return '教室课表加载失败：$text';
  }

  List<Widget> _timeResult(
    BuildContext context,
    PublicQueryRequest request,
    List<ClassroomInfo> infos, {
    required Set<int> periods,
  }) {
    final async = ref.watch(publicQueryReportProvider(request));
    final result = async.valueOrNull;
    if (result == null) {
      return [
        if (async.hasError)
          _errorNotice(context, _reportErrorMessage(async.error))
        else
          _noticeCard(
            context,
            Icons.hourglass_empty,
            '正在拉取教室课表…',
            _building.isEmpty && _campus.isNotEmpty
                ? '整个校区的教室课表比较大，第一次可能要几十秒；期间可以在上面换条件。'
                : '稍等一下。',
          ),
      ];
    }
    if (!result.canInferClassroomAvailability) {
      return [_errorNotice(context, PublicQueryResult.classroomAvailabilityUnknown)];
    }
    // 楼房模式允许清单补编号，但结果范围只由楼房报表决定。
    final occupancies = classroomOccupanciesOf(
      timetables: result.timetables,
      rooms: infos,
      includeDirectoryOnly: _building.isEmpty,
    );
    final blocks = _periodBlocks(periods);
    final hits = freeClassroomsAt(
      rooms: occupancies,
      week: _week,
      weekdays: _weekdays,
      startPeriod: blocks.isEmpty ? 1 : blocks.first.$1,
      endPeriod: blocks.isEmpty ? 1 : blocks.last.$2,
      periodBlocks: blocks,
    );
    return [
      if (_weekdays.isEmpty)
        _noticeCard(
          context,
          Icons.error_outline,
          '至少选一个星期',
          '没有选星期就没有可查的时段。',
        )
      else if (blocks.isEmpty)
        _noticeCard(
          context,
          Icons.error_outline,
          '至少选一个节次',
          '节次可以多选（勾中的时段都空的教室才会列出）；一个都没勾就没法算。',
        )
      else
        ClassroomFreeListView(
          hits: hits,
          totalRooms: occupancies.length,
          week: _week,
          weekdays: _weekdays.toList()..sort(),
          periodLabel: classroomPeriodBlocksLabel(blocks),
          onPick: (room) => setState(() {
            _room = ClassroomInfo(
              code: room.code,
              name: room.name,
              capacity: room.capacity,
              kind: room.kind,
            );
            _mode = ClassroomFreeMode.byRoom;
          }),
        ),
      const SizedBox(height: 10),
      Text(
        _building.isEmpty
            ? '范围：${_scopeLabel()}（整个校区）。没有排课记录的教室按「整学期空闲」计入。'
            : '范围：${_scopeLabel()}。选了楼房时只列**该楼有排课记录**的教室'
                  '（从没排过课的教室不在教务报表里）。',
        style: TextStyle(
          fontSize: 11.5,
          height: 1.5,
          color: AppColors.textMuted(context),
        ),
      ),
    ];
  }

  String _scopeLabel() {
    final campus = ref
        .read(publicQueryCampusesProvider)
        .valueOrNull
        ?.where((c) => c.code == _campus)
        .map((c) => c.displayName)
        .firstOrNull;
    final buildings = ref
        .read(publicQueryBuildingsProvider(_campus))
        .valueOrNull;
    final building = buildings
        ?.where((b) => b.code == _building)
        .map((b) => b.displayName)
        .firstOrNull;
    return [
      if (campus != null && campus.isNotEmpty) campus,
      if (building != null && building.isNotEmpty) building,
    ].join(' · ');
  }

  // ---------------- 模式 B：按教室查空闲 ----------------

  List<Widget> _byRoomBody(
    BuildContext context,
    PublicQueryTerm? term,
    List<ClassroomInfo> infos,
  ) {
    final room = _room;
    final query = _roomQuery(term, infos);
    return [
      AppCard(
        elevation: 0,
        shape: geCardShape(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              geCardTitle(
                context,
                text: '选教室',
                accent: fp(context).publicQuery,
                trailing: TextButton.icon(
                  key: const Key('classroomFreePickRoom'),
                  onPressed: _campus.isEmpty
                      ? null
                      : () => _pickRoom(context, infos),
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('选择教室'),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                room == null
                    ? '还没选教室 —— 点右上「选择教室」（可以按名称搜）。'
                    : [room.name, if (room.kind.isNotEmpty) room.kind]
                          .join(' · '),
                key: const Key('classroomFreeRoomLabel'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: room == null
                      ? AppColors.textMuted(context)
                      : AppColors.textBase(context),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _includeWeekend,
                onChanged: (v) => setState(() => _includeWeekend = v),
                title: const Text('把周末也算进来'),
              ),
              _row(
                context,
                icon: Icons.timelapse_outlined,
                label: '最短连续',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    key: const Key('classroomFreeMinPeriods'),
                    isExpanded: true,
                    value: _minPeriods,
                    items: [
                      for (var n = 1; n <= 4; n++)
                        DropdownMenuItem(value: n, child: Text('$n 节')),
                    ],
                    onChanged: (v) => setState(() => _minPeriods = v ?? 1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (query == null)
        // ⚠ 三档文案必须分得清（§3「空态文案要说清是『没有』还是『没取到』」）：
        //   ① 还没选 → 没有输入；② 没选校区 → 前置条件缺失（教室是按校区取数的）；
        //   ③ 选了但认不出编号 → **数据里没取到**，不是「这间教室不存在」，
        //      所以给的是「它就在清单里，你指给我看」这个动作。
        room == null
            ? _noticeCard(
                context,
                Icons.touch_app_outlined,
                '先选一间教室',
                '教室是按校区取数的：先选校区，再点「选择教室」。',
              )
            : _campus.isEmpty
            ? _noticeCard(
                context,
                Icons.touch_app_outlined,
                '先选校区',
                '教室是按校区取数的：先选校区，再点「选择教室」。',
              )
            : _noticeCard(
                context,
                Icons.help_outline,
                '认不出「${room.name}」是哪一间',
                infos.isEmpty
                    ? '教室清单还没取到 —— 先点「选择教室」把清单拉下来。'
                    : '教务清单里没有同名的教室（可能是改过名 / 停用的教室）。'
                          '它若就在下面，点一下告诉我 —— 之后就一直认得。',
                action: infos.isEmpty
                    ? null
                    : FilledButton.tonal(
                        key: const Key('classroomFreeRegisterAlias'),
                        onPressed: () => _pickRoom(
                          context,
                          infos,
                          registerAs: room.name,
                        ),
                        child: const Text('它就在清单里，我来指认'),
                      ),
              )
      else
        ..._roomResult(context, query.request, query.room),
    ];
  }

  List<Widget> _roomResult(
    BuildContext context,
    PublicQueryRequest request,
    ClassroomInfo info,
  ) {
    final async = ref.watch(publicQueryReportProvider(request));
    final result = async.valueOrNull;
    if (result == null) {
      return [
        if (async.hasError)
          _errorNotice(context, _reportErrorMessage(async.error))
        else
          _noticeCard(
            context,
            Icons.hourglass_empty,
            '正在拉取这间教室的课表…',
            '稍等一下。',
          ),
      ];
    }
    if (!result.canInferClassroomAvailability) {
      return [_errorNotice(context, PublicQueryResult.classroomAvailabilityUnknown)];
    }
    final room = classroomOccupancyForRoom(
      timetables: result.timetables,
      room: info,
      aliases: _aliases,
    );
    if (room == null) {
      return [
        _noticeCard(
          context,
          Icons.help_outline,
          '无法核对这间教室的课表',
          '教务报表中的名称与所选教室无法对应，不能确认空闲时段。',
        ),
      ];
    }
    final common = roomCommonFreeWindows(
      room: room,
      weeks: [for (var w = 1; w <= kClassroomFreeWeeks; w++) w],
      includeWeekend: _includeWeekend,
      minPeriods: _minPeriods,
    );
    return [
      ClassroomRoomFreeView(
        room: room,
        week: _week,
        lastWeek: kClassroomFreeWeeks,
        commonWindows: common,
        includeWeekend: _includeWeekend,
        minPeriods: _minPeriods,
        onWeekChanged: (w) => setState(() => _week = w),
      ),
    ];
  }

  /// 打开教室选择面板。
  ///
  /// [registerAs] 给了就是**登记模式**（用户从「认不出的那张卡」进来，明确表示
  /// 「[registerAs] 这个课表里的名字，就是我要选的这一间」）：选完写别名表、
  /// 重解析、就地刷新，并给一条**可撤销**的提示。
  /// 不给 = 原来的「换一间」（**只换不登记**）—— 这两件事刻意分开：
  /// 用户只是想换一间时，App 不该把他顺手选的那间记成「原来那间的更正」。
  Future<void> _pickRoom(
    BuildContext context,
    List<ClassroomInfo> infos, {
    String? registerAs,
  }) async {
    final async = ref.read(publicQueryClassroomsProvider('$_campus|'));
    if (async.isLoading && infos.isEmpty) {
      _toast('教室列表还在加载，稍等一下');
    }
    final picked = await showModalBottomSheet<ClassroomInfo>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _RoomPickerSheet(
        rooms: infos,
        selectedCode: _room?.code ?? '',
      ),
    );
    if (picked == null) return;
    if (registerAs == null || registerAs.trim().isEmpty) {
      setState(() => _room = picked);
      return;
    }
    await _registerAlias(registerAs, picked);
  }

  /// 记住「[alias] 就是 [room]」，然后**就地重算** —— 用户当场看到生效，
  /// 不用再点一次才知道有没有用。
  ///
  /// 提示带「撤销」：登记是**用户数据**，记错一次就该有后悔药
  /// （撤销后那张卡会因为仍然认不出而重新出现，用户可以再登记一次）。
  Future<void> _registerAlias(String alias, ClassroomInfo room) async {
    final store = ref.read(classroomAliasStoreProvider);
    final undo = await store.register(
      room: room,
      alias: alias,
      source: classroomAliasUserSource,
    );
    if (!mounted) return;
    // 重解析：别名表已生效，`_room` 仍是那个「只有名字」的对象 →
    // 把它的名字挂到选中的那间上，让后续所有取值都走同一个实体。
    setState(() => _room = ClassroomInfo(
      code: room.code,
      name: alias.trim().isEmpty ? room.name : alias,
      capacity: room.capacity,
      kind: room.kind,
    ));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已记住「$alias」就是这间教室'),
          duration: const Duration(seconds: 4),
          // ⚠ 带 action 的 SnackBar **默认 persist = true**（`snack_bar.dart:303`：
          // `persist = persist ?? action != null`），而自动消失计时器的回调第一句是
          // `if (snackBar.persist) return;` → 不显式写 false，上面那个 duration 形同虚设
          //（用户 2026-09-21 报的「合并后，底部的提示信息不消失」就是这个默认值）。
          persist: false,
          action: undo == null ? null : SnackBarAction(
            label: '撤销',
            onPressed: () async {
              final restored = await store.undoRegistration(undo);
              if (restored || !mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('相关别名已更改，未撤销这次登记。')),
              );
            },
          ),
        ),
      );
  }

  // ---------------- 小件 ----------------

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Widget child,
  }) => Row(
    children: [
      Icon(icon, size: 17, color: AppColors.textMuted(context)),
      const SizedBox(width: 8),
      SizedBox(
        width: 64,
        child: Text(
          label,
          style: TextStyle(fontSize: 12.5, color: AppColors.textMuted(context)),
        ),
      ),
      Expanded(child: child),
    ],
  );

  Widget _noticeCard(
    BuildContext context,
    IconData icon,
    String title,
    String body, {
    Widget? action,
  }) => AppCard(
    elevation: 0,
    shape: geCardShape(context),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.textMuted(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AppColors.textMuted(context),
                  ),
                ),
                if (action != null) ...[const SizedBox(height: 10), action],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _errorNotice(BuildContext context, String message) => AppCard(
    elevation: 0,
    shape: geCardShape(context),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            key: const Key('classroomFreeError'),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            key: const Key('classroomFreeRetry'),
            onPressed: _refreshAll,
            child: const Text('重试'),
          ),
        ],
      ),
    ),
  );

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }
}

/// 教室选择面板（按名称 / 类型 / 楼房搜）。
class _RoomPickerSheet extends StatefulWidget {
  const _RoomPickerSheet({required this.rooms, this.selectedCode = ''});

  final List<ClassroomInfo> rooms;
  final String selectedCode;

  @override
  State<_RoomPickerSheet> createState() => _RoomPickerSheetState();
}

class _RoomPickerSheetState extends State<_RoomPickerSheet> {
  final _controller = TextEditingController();
  String _keyword = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 把教室按「楼房 + 楼层」摊平成「组标题 + 教室行」的一条惰性列表。
  ///
  /// 用户 2026-09-19：「查找空教室功能，教室应该分楼层显示」——
  /// 分组口径与结果清单同一个（`domain/classroom_free.dart` 的 `groupClassroomsByFloor`）。
  List<Object> _roomRows(List<ClassroomInfo> rooms) {
    final rows = <Object>[];
    for (final group in groupClassroomsByFloor(rooms)) {
      rows.add(group);
      rows.addAll(group.items);
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final rooms = filterClassroomDirectory(widget.rooms, _keyword);
    final roomRows = _roomRows(rooms);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '选择教室',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('classroomFreeRoomSearch'),
              controller: _controller,
              autofocus: false,
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search, size: 18),
                hintText: '搜教室名 / 类型，如 三教3101、机房',
              ),
              onChanged: (v) => setState(() => _keyword = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.5,
              child: rooms.isEmpty
                  ? Center(
                      child: Text(
                        widget.rooms.isEmpty
                            ? '这个校区还没取到教室列表'
                            : '没有匹配的教室',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted(context),
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const Key('classroomFreeRoomList'),
                      itemCount: roomRows.length,
                      itemBuilder: (context, i) {
                        final row = roomRows[i];
                        // 组标题（楼房 + 楼层）与教室行同列在一条惰性列表里。
                        if (row is ClassroomFloorGroup<ClassroomInfo>) {
                          return classroomFloorHeader(
                            context,
                            label: row.label,
                            count: row.count,
                          );
                        }
                        final room = row as ClassroomInfo;
                        return ListTile(
                          key: Key('classroomFreeRoomOption-${room.code}'),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            room.name,
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          subtitle: Text(
                            room.label,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textMuted(context),
                            ),
                          ),
                          trailing: room.code == widget.selectedCode
                              ? Icon(
                                  Icons.check,
                                  size: 18,
                                  color: fp(context).publicQuery,
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(room),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
