/// 教务「选课」主页面 —— 网上选课 / 选课结果两个 Tab（入口在首页宫格）。
///
/// 2026-10-11 加：顶部**固定**毕业学分缺口卡（A 卡）—— 两个 Tab 都在，因为它讲的是
/// 「本次选完还差多少」，与在哪个页签无关。口径与毕业学分页**同一份实现**
/// （`graduation_requirements/domain/credit_gap.dart` + `credit_progress.dart`），
/// 见 `docs/agents/15-教务「选课」口径.md` §15.6。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/datasources/course_selection_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/selection_credit_gap_card.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/selection_extra_screens.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/selection_online_view.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/selection_result_view.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/providers/credit_progress_provider.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/design/app_card.dart';

class CourseSelectionScreen extends ConsumerStatefulWidget {
  const CourseSelectionScreen({super.key});

  @override
  ConsumerState<CourseSelectionScreen> createState() =>
      _CourseSelectionScreenState();
}

class _CourseSelectionScreenState extends ConsumerState<CourseSelectionScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  SelectionChannel _channel = SelectionChannel.plan;

  /// 页面数据自动刷新（§3）：缺口卡展示的是**缓存型 FutureProvider**
  /// （教务要求表 + 培养方案 + 成绩缓存 + 课表缓存），首次进入 / 从子页面返回 /
  /// App 回前台都要重取一次。
  late final PageAutoRefresher _autoRefresh = PageAutoRefresher(
    onRefresh: _refreshGapIfLoaded,
  );

  /// 缺口卡「更新于 HH:mm:ss」的时刻（刷新必须看得见，§3）。
  DateTime? _gapUpdatedAt;

  @override
  void initState() {
    super.initState();
    _autoRefresh.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _autoRefresh.subscribeRoute(context);
  }

  @override
  void dispose() {
    _autoRefresh.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _refreshGapIfLoaded() {
    if (!mounted) return;
    invalidateIfLoaded(ref, graduationCreditReportProvider);
  }

  /// 手动重试（缺口算不出来时的唯一出口）：这次要求表也一起重取。
  void _refreshGapNow() {
    ref.invalidate(graduationCreditReportProvider);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reportAsync = ref.watch(graduationCreditReportProvider);
    ref.listen(graduationCreditReportProvider, (previous, next) {
      if (!next.hasValue || identical(previous?.valueOrNull, next.valueOrNull)) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _gapUpdatedAt = DateTime.now());
      });
    });

    return Scaffold(
      // 原导航栏里的三样东西：标题（侧栏已高亮当前服务，不再重复）、「更多」菜单、
      // 两个页签。侧栏内嵌模式（面板首路由）整条导航栏不画 —— `paneAppBar` 返回
      // null，页签与「更多」一起下沉到内容首行（用户 2026-09-16 裁定，见 §19）。
      appBar: paneAppBar(
        context,
        title: const Text('选课'),
        actions: [_moreAction(context)],
        bottom: _buildTabs(context),
        settingsSections: const [SettingsSection.imsSession],
      ),
      body: Column(
        children: [
          PaneActionRow(
            actions: [_moreAction(context)],
            leading: _buildTabs(context),
            height: kTextTabBarHeight,
            padding: EdgeInsets.zero,
          ),
          // A 卡：**固定**在页签上方（两个 Tab 都在），不随页签内容滚动。
          //
          // ⚠ 固定卡必须**有界**：它不在滚动区里，卡再高也只能把 `Column` 顶出
          // 溢出条纹（桌面把窗口压矮时真的会撞上）。所以卡内自己滚动，上限 =
          // [kSelectionGapCardMaxHeightFraction] × 可用高度 —— 正常窗口根本用不到
          // 这个上限（卡的实际高度约 200~280），矮窗口则由卡内滚动兜住。
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  MediaQuery.sizeOf(context).height *
                  kSelectionGapCardMaxHeightFraction,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: _creditGapCard(reportAsync),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                SelectionOnlineView(
                  channel: _channel,
                  onChannelChanged: (value) => setState(() => _channel = value),
                ),
                const SelectionResultView(),
              ],
            ),
          ),
        ],
      ),
      backgroundColor: scheme.surface,
    );
  }

  /// 顶部缺口卡的三态：加载 / 取数失败（说明 + 重试）/ 有报告。
  ///
  /// ⚠ 数据没到（或拿不到学籍 / 培养方案）时**不许**画一张「0 学分缺口」的卡 ——
  /// 「没取到」与「没有缺口」是两件事（用户 2026-10-11 硬约束）。
  Widget _creditGapCard(AsyncValue<GraduationCreditReport> reportAsync) {
    return reportAsync.when(
      loading: () => AppCard(
        elevation: 0,
        shape: geCardShape(context),
        child: const AppLoadingState(
          message: '正在读取毕业要求、培养方案与成绩缓存…',
          compact: true,
          padding: EdgeInsets.symmetric(vertical: 18),
        ),
      ),
      error: (error, _) => AppCard(
        elevation: 0,
        shape: geCardShape(context),
        child: AppErrorState(
          error: error,
          title: '毕业学分缺口取不到',
          onRetry: _refreshGapNow,
          compact: true,
          retryKey: const Key('selectionGapLoadRetry'),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        ),
      ),
      data: (report) => SelectionCreditGapCard(
        gap: report.gap,
        loading: reportAsync.isLoading,
        updatedAt: _gapUpdatedAt,
        onRetry: _refreshGapNow,
      ),
    );
  }

  /// 两个页签（整页模式是 `AppBar.bottom`，内嵌模式下沉到内容首行）。
  TabBar _buildTabs(BuildContext context) => TabBar(
    controller: _tabs,
    indicatorColor: fp(context).cardAccent,
    labelColor: fp(context).cardAccent,
    tabs: const [
      Tab(text: '网上选课'),
      Tab(text: '选课结果'),
    ],
  );

  /// 原导航栏的「更多」菜单（查询课表 / 申请扩容 / 被取消课程）。
  Widget _moreAction(BuildContext context) => PopupMenuButton<_SelectionMore>(
    tooltip: '更多',
    icon: const Icon(Icons.more_vert),
    onSelected: (value) {
      final route = switch (value) {
        _SelectionMore.timetable => SelectionTimetableScreen(channel: _channel),
        _SelectionMore.expand => SelectionExpandScreen(channel: _channel),
        _SelectionMore.cancelled => const SelectionCancelledScreen(),
      };
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => route));
    },
    itemBuilder: (context) => const [
      PopupMenuItem(
        value: _SelectionMore.timetable,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.table_chart_outlined),
          title: Text('查询课表'),
        ),
      ),
      PopupMenuItem(
        value: _SelectionMore.expand,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.unfold_more_outlined),
          title: Text('申请扩容'),
        ),
      ),
      PopupMenuItem(
        value: _SelectionMore.cancelled,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.block_outlined),
          title: Text('被取消课程'),
        ),
      ),
    ],
  );
}

enum _SelectionMore { timetable, expand, cancelled }

/// 顶部**固定**缺口卡的高度上限（可用高度的占比）。
///
/// 为什么要有它：A 卡在 `TabBarView` **之外**（两个 Tab 都要看见），所以它不在滚动区里
/// —— 没有上限时，窗口一矮（桌面把高度压到 300 上下）卡就会把 `Column` 顶出溢出条纹。
/// 上限取 0.45 是「够放一句主句 + 一行胶囊 + 一行必修课名」与「给页签留一半」的折中；
/// 正常窗口（600 以上）卡只有 200~280 高，**碰不到这个上限**。
const double kSelectionGapCardMaxHeightFraction = 0.45;
