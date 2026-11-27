/// 学习通任务工作台：先展示需要处理的事项，再提供作业、通知和课程分类；签到记录归属各门课程。
///
/// 总览以本地快照排序，不额外轮询；各分类、搜索与筛选都在同一持久工作区里，
/// 只有打开具体记录或用户主动刷新才会产生对应的远端读取。作业暂存与正式提交仍分别确认。
/// 详情、提交和只读/请求配额等数据契约见模块 README 与 docs/agents/58。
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
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/web/in_app_web_screen.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/chaoxing_overview_links.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_courses_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notices_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_works_screen.dart';

/// 页内分类（`FluentSelectorBar` 的档位）。
enum _ChaoxingTab { overview, works, notices, courses }

const List<String> _kChaoxingTabLabels = ['今天', '作业', '通知', '课程'];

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

  /// 只挂载用户访问过的分类，挂载后用 IndexedStack 保留其搜索与筛选状态。
  final Set<_ChaoxingTab> _visitedTabs = {_ChaoxingTab.overview};

  /// 分类专属的一次性快捷筛选请求，避免作业指标意外重设通知筛选，反之亦然。
  int _workFilterRequest = 0;
  int _noticeFilterRequest = 0;
  final Set<String> _loadingSignKeys = {};
  bool _openingLearningSpace = false;
  ChaoxingWorkFilter? _requestedWorkFilter;
  int? _requestedNoticeFilter;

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
    if (mounted) { setState(() {}); }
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
    final learningSpaceButton = IconButton(
      key: const Key('chaoxingOpenLearningSpace'),
      tooltip: '打开学习空间',
      // Opening the independent browser session must not wait for the page's
      // structured-data refresh to finish.
      onPressed: _openingLearningSpace ? null : _openLearningSpace,
      icon: _openingLearningSpace
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.open_in_browser),
    );
    final actions = [learningSpaceButton, refreshButton];

    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('学习通'),
        centerTitle: true,
        actions: actions,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
      ),
      body: PaneBody(
        // Fluent 页自己管内边距（`FluentPageBackground` + ListView），这里交出去。
        padding: EdgeInsets.zero,
        actions: actions,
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

  Future<void> _openLearningSpace() async {
    if (_openingLearningSpace) return;
    final account = ref.read(currentAccountProvider);
    setState(() => _openingLearningSpace = true);
    try {
      final cookies = await ref.read(chaoxingBrowserSessionCookiesProvider.future);
      if (!mounted || account != ref.read(currentAccountProvider)) return;
      final request = EmbeddedWebRequest(
        title: '学习空间',
        url: ChaoxingEndpoints.spaceBase,
        cookies: cookies,
      );
      final buildWebView = ref.read(webViewScreenBuilderProvider);
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => buildWebView(request),
        ),
      ).then((_) => _autoRefreshAll());
    } catch (error) {
      if (!mounted || account != ref.read(currentAccountProvider)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyErrorText(error))),
      );
    } finally {
      if (mounted) setState(() => _openingLearningSpace = false);
    }
  }

  Widget _buildFirstLoad() {
    final progress = ref.watch(chaoxingProgressProvider);
    return FluentLoading(message: _progressText(progress) ?? '正在读取学习通数据…');
  }

  Widget _buildBody(ChaoxingSnapshot snapshot, bool busy, Object? error) {
    final overview = _tab == _ChaoxingTab.overview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(FluentSpacing.lg, FluentSpacing.md, FluentSpacing.lg, 0),
          child: FluentSelectorBar(
            items: _kChaoxingTabLabels,
            selectedIndex: _tab.index,
            onChanged: (i) => _selectTab(_ChaoxingTab.values[i]),
          ),
        ),
        if (!overview) Padding(
          padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.lg),
          child: _buildStatusLine(snapshot, busy),
        ),
        Expanded(
          child: IndexedStack(
            index: _tab.index,
            children: [
              _buildOverview(snapshot, busy, error),
              _visitedTabs.contains(_ChaoxingTab.works)
                  ? ChaoxingWorksScreen(
                      embedded: true,
                      filterRequest: _workFilterRequest,
                      requestedFilter: _requestedWorkFilter,
                    )
                  : const SizedBox.shrink(),
              _visitedTabs.contains(_ChaoxingTab.notices)
                  ? ChaoxingNoticesScreen(
                      embedded: true,
                      filterRequest: _noticeFilterRequest,
                      requestedFilter: _requestedNoticeFilter,
                    )
                  : const SizedBox.shrink(),
              _visitedTabs.contains(_ChaoxingTab.courses)
                  ? const ChaoxingCoursesScreen(embedded: true)
                  : const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
  Widget _buildOverview(ChaoxingSnapshot snapshot, bool busy, Object? error) {
    final activeSigns = snapshot.openSignsAt(_now).take(2).toList();
    final openWorks = snapshot.openWorks.take(3).toList();
    final unread = snapshot.notices.where((notice) => !notice.read).take(3).toList();
    final hints = chaoxingNoticeWorkHints(snapshot).take(2).toList();
    final p = fluent(context);
    final hasImmediateAction = activeSigns.isNotEmpty || openWorks.isNotEmpty;

    return RefreshIndicator(
      onRefresh: () => _refresh(force: true),
      child: ListView(
        key: const PageStorageKey('chaoxingTodayWorkspace'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          FluentSpacing.lg, FluentSpacing.md, FluentSpacing.lg, 48),
        children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('今天先做什么', style: FluentType.title.copyWith(color: p.textPrimary)),
              const SizedBox(height: FluentSpacing.xs),
              Text('优先处理进行中的签到和最近截止的作业。',
                style: FluentType.body.copyWith(color: p.textSecondary)),
            ])),

          ]),
          _buildStatusLine(snapshot, busy),
          if (error != null) ...[
            const SizedBox(height: FluentSpacing.sm),
            FluentInfoBar(severity: FluentInfoSeverity.error, title: '同步未完成',
              message: '${friendlyErrorText(error)} 仍显示上次保存的数据。'),
          ],
          ..._buildAnomalies(snapshot),
          const SizedBox(height: FluentSpacing.md),
          ChaoxingSectionCard(
            title: '现在要处理',
            trailing: _countChip('${snapshot.openSignsAt(_now).length + snapshot.todoCount} 项'),
            children: [
              if (!hasImmediateAction)
                ChaoxingEmptyHint(
                  text: busy ? '正在读取当前待办…' : '目前没有进行中的签到或待做作业。',
                  icon: Icons.task_alt_outlined,
                ),
              if (activeSigns.isNotEmpty) ...[
                Text('正在进行的签到', style: FluentType.bodyStrong.copyWith(color: p.textSecondary)),
                for (final sign in activeSigns) _signRow(sign),
                if (snapshot.openSignsAt(_now).length > activeSigns.length)
                  Align(alignment: Alignment.centerLeft, child: TextButton(
                    onPressed: () => _selectTab(_ChaoxingTab.courses),
                    child: Text('查看其余 ${snapshot.openSignsAt(_now).length - activeSigns.length} 场签到'),
                  )),
              ],
              if (openWorks.isNotEmpty) ...[
                if (activeSigns.isNotEmpty) const SizedBox(height: FluentSpacing.sm),
                Text('按截止时间排列的待做作业', style: FluentType.bodyStrong.copyWith(color: p.textSecondary)),
                for (final work in openWorks) _workRow(work),
                if (snapshot.todoCount > openWorks.length)
                  Align(alignment: Alignment.centerLeft, child: TextButton(
                    onPressed: () => _requestWorkFilter(ChaoxingWorkFilter.todo),
                    child: Text('查看其余 ${snapshot.todoCount - openWorks.length} 项待做'),
                  )),
              ],
            ],
          ),
          const SizedBox(height: FluentSpacing.md),
          ChaoxingOverviewLinks(snapshot: snapshot, now: _now,
            onSelected: _selectOverviewMetric),
          if (hints.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.md),
            ChaoxingSectionCard(
              title: '通知里的作业提醒',
              children: [
                Text('通知里发现作业提醒，但本地清单尚未匹配到。',
                  style: FluentType.caption.copyWith(color: p.textSecondary)),
                for (final notice in hints)
                ChaoxingNoticeRow(notice: notice, now: _now,
                  onTap: () => openChaoxingNoticeDetail(context, notice))],
            ),
          ],
          if (unread.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.md),
            ChaoxingSectionCard(
              title: '未读通知',
              trailing: _countChip('${snapshot.unreadNoticeCount} 条'),
              onSeeAll: () => _requestNoticeFilter(1),
              seeAllLabel: '查看未读',
              children: [for (final notice in unread)
                ChaoxingNoticeRow(notice: notice, now: _now,
                  onTap: () => openChaoxingNoticeDetail(context, notice))],
            ),
          ],
          if (snapshot.finishedWorks.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.md),
            ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
              title: Text('最近完成', style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
              subtitle: Text('${snapshot.finishedWorks.length} 条已完成',
                style: FluentType.caption.copyWith(color: p.textSecondary)),
              children: [for (final work in snapshot.finishedWorks.take(3)) _workRow(work)],
            ),
          ],
          const SizedBox(height: FluentSpacing.md),
          _buildCoverageSummary(snapshot),
        ],
      ),
    );
  }

  Widget _buildCoverageSummary(ChaoxingSnapshot snapshot) {
    final scannedCurrent = (snapshot.courses.length - snapshot.skippedCourseKeys.length).clamp(0, snapshot.courses.length);
    final failed = snapshot.failedCourseKeys.length;
    final pending = snapshot.pendingCourseKeys.length;
    final skipped = snapshot.skippedCourseKeys.length;
    final parts = [
      '当下学期扫描范围 $scannedCurrent 门',
      if (pending > 0) '本轮尚未扫描 $pending 门',
      if (failed > 0) '作业清单读取失败 $failed 门',
      if (skipped > 0) '往期课程未扫描 $skipped 门',
    ];
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
      title: const Text('扫描范围与数据完整性'),
      subtitle: Text(parts.join(' · ')),
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(FluentSpacing.md, 0, FluentSpacing.md, FluentSpacing.md),
          child: Text('作业数据只在本轮覆盖范围内确认；往期课程不会自动扫描。未扫描、失败和可信空结果相互区分，不会把未知覆盖说成没有作业。',
            style: FluentType.caption.copyWith(color: fluent(context).textSecondary))),
      ],
    );
  }

  void _selectTab(_ChaoxingTab tab) {
    if (!mounted) return;
    setState(() {
      _tab = tab;
      _visitedTabs.add(tab);
    });
  }

  void _selectOverviewMetric(int index) {
    switch (index) {
      case 1:
        _requestWorkFilter(ChaoxingWorkFilter.todo);
      case 2:
        _requestNoticeFilter(1);
      default:
        _selectTab(_ChaoxingTab.courses);
    }
  }

  void _requestWorkFilter(ChaoxingWorkFilter filter) {
    setState(() {
      _tab = _ChaoxingTab.works;
      _visitedTabs.add(_ChaoxingTab.works);
      _requestedWorkFilter = filter;
      _workFilterRequest++;
    });
  }

  void _requestNoticeFilter(int filter) {
    setState(() {
      _tab = _ChaoxingTab.notices;
      _visitedTabs.add(_ChaoxingTab.notices);
      _requestedNoticeFilter = filter;
      _noticeFilterRequest++;
    });
  }

  /// 一行状态：更新时刻 + 正在更新的进度（「刷新必须看得见」，§3）。
  Widget _buildStatusLine(ChaoxingSnapshot snapshot, bool busy) {
    final p = fluent(context);
    final progress = ref.watch(chaoxingProgressProvider);
    final error = ref.watch(chaoxingControllerProvider).hasError;
    final updated = snapshot.fetchedAt;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
      child: Row(
        children: [
          Icon(busy ? Icons.sync : error ? Icons.warning_amber_outlined
            : updated == null ? Icons.cloud_download_outlined : Icons.cloud_done_outlined,
            size: 20, color: busy ? p.accent : p.textSecondary),
          const SizedBox(width: FluentSpacing.sm),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(busy ? (_progressText(progress) ?? '正在更新…')
              : error ? '更新失败，保留上次数据' : updated == null ? '尚未更新数据' : '数据已更新',
              style: FluentType.caption.copyWith(color: busy ? p.accent : p.textSecondary)),
            if (updated != null) Text('更新于 ${_hmss(updated)}',
              style: FluentType.caption.copyWith(color: p.textTertiary)),
            if (busy) Padding(padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: FluentProgressBar(value: progress?.fraction ?? 0, height: 4)),
          ])),
          PopupMenuButton<String>(
            tooltip: '更多操作',
            onSelected: (value) { if (value == 'clear') unawaited(_confirmClear()); },
            itemBuilder: (_) => [PopupMenuItem(value: 'clear', enabled: !busy,
              child: const Text('清除本机数据'))],
            icon: const Icon(Icons.more_horiz),
          ),
        ],
      ),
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
      if (!snapshot.noticesAvailable) '通知这次没取到，保留上次数据',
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
    onQuery: () => _querySignStatusInline(sign),
    queryBusy: _loadingSignKeys.contains(sign.key),
  );

  /// 按需取这条签到的「我的状态」（1 个请求）—— 取完刷新本页。
  Future<void> _loadSignStatus(ChaoxingSign sign) async {
    if (!_loadingSignKeys.add(sign.key)) return;
    if (mounted) { setState(() {}); }
    try {
      await ref.read(chaoxingControllerProvider.notifier).loadSignDetail(sign);
    } finally {
      _loadingSignKeys.remove(sign.key);
      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _querySignStatusInline(ChaoxingSign sign) async {
    try {
      await _loadSignStatus(sign);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorText(error))),
        );
      }
    }
  }

  /// 区块标题行右侧的小标签（计数 / 汇总）。
  Widget _countChip(String text) => FluentTag(
    text: text,
    tone: fluent(context).textSecondary,
    background: fluent(context).neutralBg,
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
