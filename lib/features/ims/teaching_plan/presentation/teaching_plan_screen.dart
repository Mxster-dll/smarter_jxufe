/// 教务「教学计划」页面 —— S20109 / 教学进度计划表。
///
/// 页面只做**展示**：教务报表原样带回两层合并表头与合并单元格，宽表由
/// [TeachingPlanTable] 横纵滚动呈现。筛选只有「理论课程 / 实践环节」两项
/// （至少保留一项），修读类型固定为主修；不提供导出 / 打印。
///
/// 刷新口径（AGENTS §3）：
/// - 首次进入 / 从子页面返回 / App 回前台都走 [PageAutoRefresher]；
/// - **同一个查询**刷新时保留已有表格，旁边显示「正在更新…」；
/// - 切换筛选条件视为新查询，先显示加载态，不把上一个查询的表挂在新筛选下；
/// - 账号与筛选共同构成 provider 和正文的 key，切换时不会显示旧表。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/data/teaching_plan_providers.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/domain/teaching_plan_report.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/presentation/teaching_plan_table.dart';

class TeachingPlanScreen extends ConsumerStatefulWidget {
  const TeachingPlanScreen({super.key});

  @override
  ConsumerState<TeachingPlanScreen> createState() => _TeachingPlanScreenState();
}

class _TeachingPlanScreenState extends ConsumerState<TeachingPlanScreen> {
  bool _theory = true;
  bool _practice = true;

  late final PageAutoRefresher _autoRefresh = PageAutoRefresher(
    onRefresh: _refreshIfLoaded,
  );

  TeachingPlanQuery get _query =>
      TeachingPlanQuery(theory: _theory, practice: _practice);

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
    super.dispose();
  }

  /// 自动刷新：同查询已有数据才失效，首帧尚未完成的请求不重发。
  void _refreshIfLoaded() {
    if (!mounted) return;
    invalidateIfLoaded(ref, teachingPlanReportProvider(_currentRequest));
  }

  TeachingPlanRequest get _currentRequest => (
    account: ref.read(currentAccountProvider),
    query: _query,
  );

  /// 手动刷新 / 错误重试：只重取当前筛选，保留同一查询的旧表直到新结果回来。
  void _refreshNow() {
    ref.invalidate(teachingPlanReportProvider(_currentRequest));
  }

  void _setCourseType({bool? theory, bool? practice}) {
    final nextTheory = theory ?? _theory;
    final nextPractice = practice ?? _practice;
    if (!nextTheory && !nextPractice) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('理论课程与实践环节至少要保留一项。')),
        );
      return;
    }
    setState(() {
      _theory = nextTheory;
      _practice = nextPractice;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final request = (account: ref.watch(currentAccountProvider), query: _query);

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: paneAppBar(
        context,
        toolbarHeight: 64,
        title: const _TeachingPlanTitle(),
        actions: [
          IconButton(
            tooltip: '刷新教学计划',
            icon: const Icon(Icons.refresh),
            onPressed: _refreshNow,
          ),
        ],
        settingsSections: const [SettingsSection.imsSession],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final pagePadding = constraints.maxWidth >= Breakpoints.narrow
              ? 24.0
              : 16.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(pagePadding, 12, pagePadding, 0),
                child: _filterCard(context),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    pagePadding,
                    0,
                    pagePadding,
                    16,
                  ),
                  child: _TeachingPlanBody(
                    key: ValueKey(request),
                    request: request,
                    onRefresh: _refreshNow,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _filterCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            appSectionTitle(
              context,
              text: '计划筛选',
              trailing: const _MainMajorBadge(),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _courseTypeChip(
                  context,
                  label: '理论课程',
                  icon: Icons.menu_book_outlined,
                  selected: _theory,
                  onSelected: (value) => _setCourseType(theory: value),
                ),
                _courseTypeChip(
                  context,
                  label: '实践环节',
                  icon: Icons.handyman_outlined,
                  selected: _practice,
                  onSelected: (value) => _setCourseType(practice: value),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '当前只查询主修教学计划；理论课程与实践环节至少保留一项。',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _courseTypeChip(
    BuildContext context, {
    required String label,
    required IconData icon,
    required bool selected,
    required ValueChanged<bool> onSelected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return FilterChip(
      label: Text(label),
      avatar: Icon(
        icon,
        size: 18,
        color: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
      selected: selected,
      showCheckmark: false,
      onSelected: onSelected,
      selectedColor: scheme.primary.withValues(alpha: 0.12),
      side: BorderSide(
        color: selected
            ? scheme.primary.withValues(alpha: 0.45)
            : scheme.outlineVariant,
      ),
      labelStyle: TextStyle(
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
    );
  }
}

class _TeachingPlanTitle extends StatelessWidget {
  const _TeachingPlanTitle();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('教学计划'),
        Text(
          '教学进度计划表',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

class _MainMajorBadge extends StatelessWidget {
  const _MainMajorBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: '修读类型固定为主修',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '主修',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }
}

class _TeachingPlanBody extends ConsumerStatefulWidget {
  const _TeachingPlanBody({
    super.key,
    required this.request,
    required this.onRefresh,
  });

  final TeachingPlanRequest request;
  final VoidCallback onRefresh;

  @override
  ConsumerState<_TeachingPlanBody> createState() => _TeachingPlanBodyState();
}

class _TeachingPlanBodyState extends ConsumerState<_TeachingPlanBody> {
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(teachingPlanReportProvider(widget.request));
    if (initial.hasValue) _updatedAt = DateTime.now();
  }

  @override
  Widget build(BuildContext context) {
    final provider = teachingPlanReportProvider(widget.request);
    final async = ref.watch(provider);
    ref.listen<AsyncValue<TeachingPlanReport>>(
      provider,
      (previous, next) {
        if (!next.hasValue || next.isLoading || next.hasError) return;
        final at = DateTime.now();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _updatedAt = at;
          });
        });
      },
    );

    final report = async.valueOrNull;
    if (report == null) {
      if (async.hasError && !async.isLoading) {
        return _stateCard(
          context,
          AppErrorState(
            error: async.error ?? '未知错误',
            title: '教学计划取不到',
            onRetry: widget.onRefresh,
            retryKey: const Key('teachingPlanRetry'),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
          ),
        );
      }
      return _stateCard(
        context,
        const AppLoadingState(
          message: '正在读取教学进度计划表…',
          padding: EdgeInsets.fromLTRB(20, 22, 20, 22),
        ),
      );
    }

    if (report.rows == 0 || report.columns == 0 || report.isEmpty) {
      return _stateCard(
        context,
        AppEmptyState(
          icon: Icons.table_chart_outlined,
          message:
              '教务这张表里没有课程内容 —— 可能是本学年还没有下发教学计划，'
              '或当前筛选下没有匹配的理论 / 实践课程。',
          action: FilledButton.tonalIcon(
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('重新获取'),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        ),
      );
    }

    return _dataCard(context, async, report);
  }

  Widget _stateCard(BuildContext context, Widget child) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: AppCard(margin: EdgeInsets.zero, elevation: 0, child: child),
      ),
    );
  }

  Widget _dataCard(
    BuildContext context,
    AsyncValue<TeachingPlanReport> async,
    TeachingPlanReport report,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final mutedStyle = TextStyle(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
    );

    return AppCard(
      margin: EdgeInsets.zero,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: appSectionTitle(
                        context,
                        text: '教学进度计划表',
                      ),
                    ),
                    IconButton(
                      tooltip: '刷新教学计划',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.refresh, size: 20),
                      onPressed: widget.onRefresh,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '共 ${report.rows} 行 · ${report.columns} 列',
                      style: mutedStyle,
                    ),
                    Text('左右滑动查看全部列 · 表头固定在顶部', style: mutedStyle),
                    if (async.isLoading)
                      const AppRefreshIndicator(message: '正在更新…'),
                    if (_updatedAt != null)
                      Text(
                        '更新于 ${_hhmmss(_updatedAt!)}',
                        style: mutedStyle,
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (async.hasError)
            _RefreshFailureBar(error: async.error ?? '未知错误'),
          const Divider(height: 1),
          Expanded(child: TeachingPlanTable(report: report)),
        ],
      ),
    );
  }
}

class _RefreshFailureBar extends StatelessWidget {
  const _RefreshFailureBar({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '更新失败，当前显示上次获取的内容：${friendlyErrorText(error)}',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _hhmmss(DateTime at) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
}
