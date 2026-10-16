/// 学习通（超星）服务主页 —— 只读：课程 / 作业 / 签到 / 通知。
///
/// **2026-10-11 整页 Fluent**（用户 `/fluent-design` 立项，原话：「我希望重构学习通页的
/// UI，现在的这个功能太难查看各类信息了」）。
///
/// 版面（自上而下）：
/// 1. **4 张 `FluentMetricCard`**：待做作业 / 未读通知 / 签到 / 课程 —— 一屏看清
///    「现在有什么」（窄面板 2 列、宽面板 4 列，见 `Breakpoints`）；
/// 2. **`FluentSelectorBar` 分类条**：概览 / 作业 / 通知 / 签到 / 课程 → 点一下**只看那一类**。
///    改造前是 6 个区块纵向堆成一条瀑布、每块只铺 3~5 条，想找某一类得一路滚 —— 这是痛点本身；
/// 3. **概览** = 「要你动手 / 刚发生」的摘要（待做作业 + 最近完成 + 通知 + 签到），
///    **分类页** = 该类的深列表（铺得更多）+ 「查看全部」进二级页。
///
/// 边界（有意为之）：
/// - **筛选器仍只留在二级页**（作业四档 / 课程按学期 / 签到的手动补全），主页不复制一套，
///   避免同一套筛选逻辑两处实现（§3「唯一实现」纪律）；
/// - 「我的课程」只在**课程分类**里铺（概览不放：课程不是待办项，指标卡已给出总数）；
/// - 刷新仍走 chrome（AppBar 与 `PaneBody.actions` 各一颗，见 §19），
///   指标卡里**不再重复挂**刷新按钮 —— 一颗页面只留一处，测试按 tooltip 找得到。
///
/// 数据来源 = 学习通网页端（`i.chaoxing.com` + `mooc1.chaoxing.com` +
/// `mobilelearn.chaoxing.com` + `notice.chaoxing.com`），
/// **零密码**复用 App 内已登录的 CAS 票据换证，不写任何学习通数据。
/// 链路与字段口径见 `reverse_engineering/学习通接口.md`，模块约定见
/// `lib/features/chaoxing/README.md`。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_courses_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notices_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_signs_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_works_screen.dart';

/// 主页每个区块最多直接铺几条（其余走「查看全部」）。
const int kChaoxingPreviewWorks = 5;
const int kChaoxingPreviewNotices = 4;
const int kChaoxingPreviewCourses = 6;
const int kChaoxingPreviewSigns = 4;

/// 分类页每类最多直接铺几条（比概览铺得多，仍留「查看全部」进二级页）。
const int kChaoxingTabWorks = 10;
const int kChaoxingTabNotices = 10;
const int kChaoxingTabSigns = 10;
const int kChaoxingTabCourses = 12;

/// 主页「通知里的作业提醒」最多显示几条。
const int kChaoxingPreviewWorkHints = 3;

/// 页内分类（`FluentSelectorBar` 的档位）。
enum _ChaoxingTab { overview, works, notices, signs, courses }

const List<String> _kChaoxingTabLabels = ['概览', '作业', '通知', '签到', '课程'];

/// 学习通主页。
class ChaoxingScreen extends ConsumerStatefulWidget {
  const ChaoxingScreen({super.key});

  @override
  ConsumerState<ChaoxingScreen> createState() => _ChaoxingScreenState();
}

class _ChaoxingScreenState extends ConsumerState<ChaoxingScreen> {
  late final PageAutoRefresher _autoRefresh = PageAutoRefresher(
    onRefresh: _autoRefreshAll,
  );

  /// 倒计时基准时刻（每次刷新/重建取一次，避免同一帧里两次 `DateTime.now()` 打架）。
  DateTime _now = DateTime.now();

  /// 当前分类（页内分类条；默认「概览」）。
  _ChaoxingTab _tab = _ChaoxingTab.overview;

  @override
  void initState() {
    super.initState();
    _autoRefresh.start();
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    super.dispose();
  }

  /// 首次进入 / 从子页返回 / App 回前台 —— 受 1 分钟闸门约束（一次取数 ~69 个请求）。
  ///
  /// **不传 force**：自动刷新要尊重仓库的风控冷却，别在验证码窗口里反复撞墙。
  void _autoRefreshAll() {
    if (!mounted) return;
    final snapshot = ref.read(chaoxingControllerProvider).valueOrNull;
    final gate = ref.read(chaoxingRefreshGateProvider);
    if (snapshot != null && !snapshot.isEmpty && !gate.allowsAutoRefresh) {
      return;
    }
    unawaited(_refresh());
  }

  /// [force] = true 时忽略风控冷却（**手动下拉 / 点刷新**才有这个权力）。
  Future<void> _refresh({bool force = false}) async {
    setState(() => _now = DateTime.now());
    await ref.read(chaoxingControllerProvider.notifier).refresh(force: force);
    if (mounted) setState(() => _now = DateTime.now());
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: const Text('清除本机学习通数据'),
        content: const Text(
          '只会删掉本机缓存的课程 / 作业 / 通知与当前会话，'
          '不会影响学习通上的任何内容。下次进入会重新取数。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(chaoxingControllerProvider.notifier).clear();
    if (mounted) setState(() {});
  }

  /// 子页面入口 —— 返回后刷新一次（**本页唯一**的「返回即刷新」路径）。
  ///
  /// ⚠ 本页**刻意不挂 `subscribeRoute`**（约定见 AGENTS.md §3「能 `await push` 就
  /// `await push`，并撤掉 `subscribeRoute`」，2026-09-20 收敛）：
  /// - 两条路径并存 → 同一次返回会触发两次自动刷新，而学习通一次取数是 ~70 个请求，
  ///   这正是历史上「刷新会刷新没」（并发双扫撞风控）的成因之一；
  /// - **弹窗也是路由** —— 挂 `subscribeRoute` 时，关掉任意一个通知 / 作业详情
  ///   弹窗都会让本页收到 `didPopNext` 白刷一次。
  void _openChild(Widget screen) {
    unawaited(
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen))
          .then((_) => _autoRefreshAll()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(chaoxingControllerProvider);
    final snapshot = async.valueOrNull ?? ChaoxingSnapshot.empty;
    final busy = async.isLoading;
    final error = async.hasError ? async.error : null;

    final refreshButton = IconButton(
      tooltip: '刷新',
      icon: const Icon(Icons.refresh),
      onPressed: busy ? null : () => _refresh(force: true),
    );

    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('学习通'),
        centerTitle: true,
        actions: [refreshButton],
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
      ),
      body: PaneBody(
        // Fluent 页自己管内边距（`FluentPageBackground` + ListView），这里交出去。
        padding: EdgeInsets.zero,
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: busy ? null : () => _refresh(force: true),
          ),
        ],
        child: FluentPageBackground(
          // 毕业学分页默认 880（内容实际只有 832）是**那一页**的口径；这页要放 4 列指标卡
          // + 分类条，取 1000（与培养方案页同档）。
          maxContentWidth: 1000,
          child: snapshot.isEmpty && busy
              ? _buildFirstLoad()
              : _buildBody(snapshot, busy, error),
        ),
      ),
    );
  }

  Widget _buildFirstLoad() {
    final progress = ref.watch(chaoxingProgressProvider);
    return FluentLoading(message: _progressText(progress) ?? '正在读取学习通数据…');
  }

  Widget _buildBody(ChaoxingSnapshot snapshot, bool busy, Object? error) {
    return RefreshIndicator(
      onRefresh: () => _refresh(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          FluentSpacing.lg,
          FluentSpacing.md,
          FluentSpacing.lg,
          48,
        ),
        children: [
          if (error != null) ...[
            FluentInfoBar(
              severity: FluentInfoSeverity.error,
              title: '取数失败',
              message: '$error\n下面显示的可能是上一次的数据。',
            ),
            const SizedBox(height: FluentSpacing.md),
          ],
          _buildMetrics(snapshot, busy),
          const SizedBox(height: FluentSpacing.sm),
          _buildStatusLine(snapshot, busy),
          ..._buildAnomalies(snapshot),
          const SizedBox(height: FluentSpacing.md),
          FluentSelectorBar(
            items: _kChaoxingTabLabels,
            selectedIndex: _tab.index,
            onChanged: (i) => setState(() => _tab = _ChaoxingTab.values[i]),
          ),
          const SizedBox(height: FluentSpacing.md),
          ..._buildTabContent(snapshot, busy),
        ],
      ),
    );
  }

  /// 四张指标卡：很宽 4 列（≥`extraWide`）、常规 2 列、很窄 1 列。
  ///
  /// ⚠ 门槛取 `extraWide`(1000) 而不是 `wide`(720)：4 列时（800 逻辑宽）单卡可用宽度
  /// 只有 ~180，`FluentMetricCard` 的 40/600 大数字加标签会挤成一团 —— 2 列更好读。
  Widget _buildMetrics(ChaoxingSnapshot snapshot, bool busy) {
    final p = fluent(context);
    final openSigns = snapshot.openSignsAt(_now).length;
    final scanned = snapshot.courses.length - snapshot.skippedCourseKeys.length;
    final cards = <Widget>[
      FluentMetricCard(
        key: const Key('chaoxingTodoCount'),
        label: '待做作业',
        value: '${snapshot.todoCount}',
        description: '共 ${snapshot.works.length} 条作业记录',
      ),
      FluentMetricCard(
        key: const Key('chaoxingUnreadCount'),
        label: '未读通知',
        value: snapshot.noticesAvailable ? '${snapshot.unreadNoticeCount}' : '—',
        description: snapshot.noticesAvailable ? null : '通知这次没取到',
      ),
      FluentMetricCard(
        key: const Key('chaoxingSignCount'),
        // ⚠ 标签叫「签到次数」而不是「签到」：分类条里已有「签到」，
        // 两者同名会让 `find.text('签到')` 命中两个（守卫实测）。
        label: '签到次数',
        value: '${snapshot.signs.length}',
        // 两个分解数各占一个 Key（守卫按 Key 找；文案与改造前一致）。
        // ⚠ 用 `Wrap` 而不是 `Row`：4 列布局下卡片可用宽度只有 ~180，两段文字
        // 横排会 `RenderFlex overflowed`（实测 800 宽视口溢出 22px）。
        footer: Wrap(
          spacing: FluentSpacing.md,
          children: [
            Text(
              '进行中 $openSigns',
              key: const Key('chaoxingOpenSignCount'),
              style: FluentType.caption.copyWith(color: p.textSecondary),
            ),
            Text(
              '已确认未签 ${snapshot.absentSignCount}',
              key: const Key('chaoxingAbsentSignCount'),
              style: FluentType.caption.copyWith(color: p.textSecondary),
            ),
          ],
        ),
      ),
      FluentMetricCard(
        key: const Key('chaoxingCourseCount'),
        // ⚠ 标签带「数」：分类条里已有「课程」，同名会让 `find.text('课程')` 命中两个。
        label: '课程数',
        value: '${snapshot.courses.length}',
        description: snapshot.courses.isEmpty
            ? null
            : '只扫当下学期（$scanned/${snapshot.courses.length} 门）',
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final perRow = width >= Breakpoints.extraWide
            ? 4
            : (width >= Breakpoints.tight ? 2 : 1);
        final cardWidth =
            (width - (perRow - 1) * FluentSpacing.md) / perRow;
        return Wrap(
          spacing: FluentSpacing.md,
          runSpacing: FluentSpacing.md,
          children: [
            for (final card in cards) SizedBox(width: cardWidth, child: card),
          ],
        );
      },
    );
  }

  /// 一行状态：更新时刻 + 正在更新的进度（「刷新必须看得见」，§3）。
  Widget _buildStatusLine(ChaoxingSnapshot snapshot, bool busy) {
    final p = fluent(context);
    final progress = ref.watch(chaoxingProgressProvider);
    final updated = snapshot.fetchedAt;
    return Row(
      children: [
        Expanded(
          child: Text(
            busy ? (_progressText(progress) ?? '正在更新…') : '数据已更新',
            style: FluentType.caption.copyWith(
              fontWeight: busy ? FontWeight.w600 : null,
              color: busy ? p.accent : p.textSecondary,
            ),
          ),
        ),
        if (busy) ...[
          SizedBox(
            width: 96,
            child: FluentProgressBar(value: progress?.fraction ?? 0, height: 4),
          ),
          const SizedBox(width: FluentSpacing.md),
        ] else if (updated != null) ...[
          Text(
            '更新于 ${_hmss(updated)}',
            style: FluentType.caption.copyWith(color: p.textTertiary),
          ),
          const SizedBox(width: FluentSpacing.md),
        ],
        FluentButton(
          label: '清除本机数据',
          dense: true,
          onPressed: _confirmClear,
        ),
      ],
    );
  }

  /// 「本轮没扫全」这类异常：压缩成一条 InfoBar，别埋在一行 12px 灰字里。
  List<Widget> _buildAnomalies(ChaoxingSnapshot snapshot) {
    final parts = <String>[
      if (snapshot.throttled) '学习通限流，本轮沿用上次数据',
      if (snapshot.failedCourseKeys.isNotEmpty)
        '${snapshot.failedCourseKeys.length} 门课的作业没取到',
      if (snapshot.failedSignCourseKeys.isNotEmpty)
        '${snapshot.failedSignCourseKeys.length} 门课的签到没取到',
      if (snapshot.pendingCourseKeys.isNotEmpty)
        '另有 ${snapshot.pendingCourseKeys.length} 门课本轮还没跑到',
      if (!snapshot.noticesAvailable) '通知这次没取到（会话里没有收件箱 token）',
    ];
    if (parts.isEmpty) return const [];
    return [
      const SizedBox(height: FluentSpacing.sm),
      FluentInfoBar(
        severity: FluentInfoSeverity.warning,
        message: '${parts.join(' · ')}。可能因此有遗漏。',
      ),
    ];
  }

  List<Widget> _buildTabContent(ChaoxingSnapshot snapshot, bool busy) {
    switch (_tab) {
      case _ChaoxingTab.overview:
        return [
          ..._workSections(
            snapshot,
            busy,
            preview: kChaoxingPreviewWorks,
            withHints: true,
          ),
          const SizedBox(height: FluentSpacing.md),
          _noticeSection(snapshot, busy, preview: kChaoxingPreviewNotices),
          const SizedBox(height: FluentSpacing.md),
          _signSection(snapshot, busy, preview: kChaoxingPreviewSigns),
        ];
      case _ChaoxingTab.works:
        return _workSections(
          snapshot,
          busy,
          preview: kChaoxingTabWorks,
          withHints: false,
        );
      case _ChaoxingTab.notices:
        return [_noticeSection(snapshot, busy, preview: kChaoxingTabNotices)];
      case _ChaoxingTab.signs:
        return [_signSection(snapshot, busy, preview: kChaoxingTabSigns)];
      case _ChaoxingTab.courses:
        return [_courseSection(snapshot, busy, preview: kChaoxingTabCourses)];
    }
  }

  List<Widget> _workSections(
    ChaoxingSnapshot snapshot,
    bool busy, {
    required int preview,
    required bool withHints,
  }) {
    final open = snapshot.openWorks;
    final finished = snapshot.finishedWorks;
    final previewWorks = open.take(preview).toList();
    final hints = withHints ? chaoxingNoticeWorkHints(snapshot) : const [];
    return [
      ChaoxingSectionCard(
        title: '待做作业',
        trailing: _countChip('${open.length} 条'),
        onSeeAll: open.isEmpty ? null : () => _openChild(const ChaoxingWorksScreen()),
        seeAllLabel: '查看全部作业',
        children: [
          if (previewWorks.isEmpty)
            ChaoxingEmptyHint(
              // ⚠ 未扫到的课**不能**算进「没有待做作业」：它们显示的是上次数据，
              // 里面可能正藏着一条没交的作业（用户 2026-09-20 报的就是这个场景）。
              text: snapshot.unscannedCourseCount > 0
                  ? '暂时没有待做作业'
                        '（另有 ${snapshot.unscannedCourseCount} 门课本轮未扫到，可能有遗漏）'
                  : '暂时没有待做作业',
              icon: Icons.check_circle_outline,
            )
          else
            for (final work in previewWorks) _workRow(work),
          if (open.length > previewWorks.length) _moreLine('还有 ${open.length - previewWorks.length} 条未显示'),
        ],
      ),
      // 「通知里的作业提醒」（用户 2026-09-20 选定的 B 方案）：作业是学习通里唯一
      // 没有统一接口的数据，只能逐课扫；扫不到时（往期课不扫 / 撞风控收手）用**统一
      // 接口的通知**兜底 —— 老师发布作业时平台会自动发一条 `作业:《课程名》标题`。
      // 已经扫到的那些在 `chaoxingNoticeWorkHints` 里按标题包含关系去重，不会重复。
      if (hints.isNotEmpty) ...[
        const SizedBox(height: FluentSpacing.md),
        ChaoxingSectionCard(
          title: '通知里的作业提醒',
          trailing: _countChip('${hints.length} 条'),
          children: [
            for (final notice in hints.take(kChaoxingPreviewWorkHints))
              ChaoxingNoticeRow(
                notice: notice,
                now: _now,
                onTap: () => openChaoxingNoticeDetail(context, notice),
              ),
            Padding(
              padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: Text(
                '这些作业在通知里，但作业列表还没扫到 —— 可能属于往期课程，或这一轮没跑到。',
                style: FluentType.caption.copyWith(
                  color: fluent(context).textTertiary,
                ),
              ),
            ),
          ],
        ),
      ],
      if (finished.isNotEmpty) ...[
        const SizedBox(height: FluentSpacing.md),
        ChaoxingSectionCard(
          title: '最近完成',
          trailing: _countChip('${finished.length} 条'),
          children: [
            for (final work in finished.take(3)) _workRow(work),
          ],
        ),
      ],
      if (busy && snapshot.works.isEmpty) ...[
        const SizedBox(height: FluentSpacing.md),
        const ChaoxingSectionCard(
          title: '作业',
          children: [ChaoxingEmptyHint(text: '正在扫描各门课程的作业…')],
        ),
      ],
    ];
  }

  Widget _noticeSection(
    ChaoxingSnapshot snapshot,
    bool busy, {
    required int preview,
  }) {
    final notices = snapshot.notices;
    return ChaoxingSectionCard(
      title: '通知消息',
      trailing: notices.isEmpty ? null : _countChip('${notices.length} 条'),
      onSeeAll: notices.isEmpty ? null : () => _openChild(const ChaoxingNoticesScreen()),
      seeAllLabel: '查看全部通知',
      children: [
        if (notices.isEmpty)
          ChaoxingEmptyHint(
            text: snapshot.noticesAvailable
                ? (busy ? '正在读取通知…' : '暂时没有通知')
                : '通知暂不可用（本次会话没取到收件箱 token）',
            icon: Icons.notifications_none,
          )
        else
          for (final notice in notices.take(preview))
            ChaoxingNoticeRow(
              notice: notice,
              now: _now,
              // 主页区块里的行**直接可点看详情**（此前只有「全部通知」页能点，
              // 用户 2026-09-19：「我希望消息可以点击看详情」）。
              // 2026-10-11 起详情是**独立页**（不再是弹窗）：`openChaoxingNoticeDetail`。
              onTap: () => openChaoxingNoticeDetail(context, notice),
            ),
        if (notices.length > preview)
          _moreLine('还有 ${notices.length - preview} 条未显示'),
      ],
    );
  }

  /// 「签到记录」区块（用户 2026-10-09：「我希望还能接入学习通里的签到记录」）。
  ///
  /// 口径：
  /// - 进行中的签到排最前（那才是「现在要不要签」），其余按时间倒序；
  /// - **状态是「点开才查」的**（清单接口不给我的状态），所以这里显示「状态未知」
  ///   而不是「未签」；点开某条 → 弹窗里一键查（1 个请求）；
  /// - 区块底部给「查看全部签到」入口 → 那一页有**手动全量更新**（清单 + 状态）。
  Widget _signSection(
    ChaoxingSnapshot snapshot,
    bool busy, {
    required int preview,
  }) {
    final now = _now;
    final open = snapshot.openSignsAt(now);
    final openIds = {for (final s in open) s.key};
    final rest = [
      for (final s in snapshot.signs)
        if (!openIds.contains(s.key)) s,
    ];
    final previewSigns = [...open, ...rest].take(preview).toList();
    final failedSignCourses = snapshot.failedSignCourseKeys.length;
    return ChaoxingSectionCard(
      title: '签到记录',
      trailing: _countChip(chaoxingSignSummary(snapshot, now)),
      onSeeAll: snapshot.signs.isEmpty && !busy
          ? null
          : () => _openChild(const ChaoxingSignsScreen()),
      seeAllLabel: '查看全部签到',
      children: [
        if (previewSigns.isEmpty)
          ChaoxingEmptyHint(
            // ⚠ 「本轮没取到」与「这门课没有签到」必须分开说。
            text: busy
                ? '正在读取各门课程的签到…'
                : (failedSignCourses > 0
                      ? '暂时没有签到记录（另有 $failedSignCourses 门课的签到没取到，可能有遗漏）'
                      : '暂时没有签到记录'),
            icon: Icons.how_to_reg_outlined,
          )
        else
          for (final sign in previewSigns) _signRow(sign),
        if (snapshot.signs.length > previewSigns.length)
          _moreLine('还有 ${snapshot.signs.length - previewSigns.length} 条未显示'),
      ],
    );
  }

  Widget _courseSection(
    ChaoxingSnapshot snapshot,
    bool busy, {
    required int preview,
  }) {
    final courses = snapshot.courses;
    final byCourse = chaoxingWorksByCourse(snapshot);
    return ChaoxingSectionCard(
      title: '我的课程',
      trailing: courses.isEmpty ? null : _countChip('${courses.length} 门'),
      onSeeAll: courses.isEmpty ? null : () => _openChild(const ChaoxingCoursesScreen()),
      seeAllLabel: '查看全部课程',
      children: [
        if (courses.isEmpty)
          ChaoxingEmptyHint(
            text: busy ? '正在读取课程…' : '没有读到课程（学习通侧可能没有本学期课程）',
            icon: Icons.school_outlined,
          )
        else
          for (final course in courses.take(preview))
            ChaoxingCourseRow(
              course: course,
              workCount: byCourse[course.key]?.length ?? 0,
              todoCount:
                  byCourse[course.key]?.where((w) => w.status.isOpen).length ?? 0,
              note: chaoxingCourseScanNote(snapshot, course.key),
            ),
        if (courses.length > preview)
          _moreLine('还有 ${courses.length - preview} 门未显示'),
      ],
    );
  }

  /// 一条作业行 + **点开作业详情页**（`openChaoxingWorkDetail` 是全模块唯一入口）。
  ///
  /// ⚠ 详情是**独立页**，但从它返回**不**触发本页自动刷新：详情只读已取到的快照，
  /// 没有新数据可刷，而一次取数是 ~70 个请求 —— 与「弹窗也是路由」时的口径一致
  /// （§3「能 `await push` 就 `await push`」针对的是**会改数据**的子页，如作业页的筛选）。
  Widget _workRow(ChaoxingWork work) => ChaoxingWorkRow(
    work: work,
    now: _now,
    onTap: () => openChaoxingWorkDetail(context, work, now: _now),
  );

  /// 一条签到行 + **点开详情**（状态未知时弹窗里会给「查询我的状态」按钮）。
  Widget _signRow(ChaoxingSign sign) => ChaoxingSignRow(
    sign: sign,
    now: _now,
    onTap: () => showChaoxingSignDetail(
      context,
      sign,
      now: _now,
      onRefresh: () => _loadSignStatus(sign),
    ),
  );

  /// 按需取这条签到的「我的状态」（1 个请求）—— 取完刷新本页。
  Future<void> _loadSignStatus(ChaoxingSign sign) async {
    await ref.read(chaoxingControllerProvider.notifier).loadSignDetail(sign);
    if (mounted) setState(() {});
  }

  /// 区块标题行右侧的小标签（计数 / 汇总）。
  Widget _countChip(String text) => FluentTag(
    text: text,
    tone: fluent(context).textSecondary,
    background: fluent(context).neutralBg,
  );

  /// 「还有 N 条未显示」这类收敛提示。
  Widget _moreLine(String text) => Padding(
    padding: const EdgeInsets.only(top: FluentSpacing.xs),
    child: Text(
      text,
      style: FluentType.caption.copyWith(color: fluent(context).textTertiary),
    ),
  );

  String? _progressText(ChaoxingProgress? progress) {
    if (progress == null) return null;
    return switch (progress.phase) {
      ChaoxingPhase.session => '正在用统一认证换取学习通会话…',
      ChaoxingPhase.courses => '正在读取课程列表…',
      ChaoxingPhase.works => '正在扫描作业 ${progress.done}/${progress.total} 门课',
      ChaoxingPhase.signs => '正在更新签到 ${progress.done}/${progress.total} 步',
      ChaoxingPhase.notices => '正在读取通知…',
      ChaoxingPhase.done => '正在整理数据…',
    };
  }

  String _hmss(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}';
}
