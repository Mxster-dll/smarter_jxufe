/// 首页仪表盘「指标卡区」零件（2026-09-20 从 `dashboard_panel.dart` 外提 · 架构审查 ⑥）。
///
/// 原 `DashboardPanel._buildMetrics` 簇（左栏 4 张指标卡 + 4 个胶囊 + 空/错误态 + `_MetricCard`）。
/// **自身 `ref.watch` 取数**（不接 AsyncValue 参数）；布局常量与 `metricsLayout` 留在
/// `dashboard_panel.dart` 的 `DashboardPanel` 上（测试有 22 处运行时引用 + 10 条源码断言钉着），
/// 故本文件 import 它（Dart 允许互相 import）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';

import 'package:smarter_jxufe/design/app_theme.dart';

import 'package:smarter_jxufe/design/card_texture.dart';

import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_controller.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_screen.dart';

import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';

import 'package:smarter_jxufe/features/comprehensive_service/presentation/volunteer_hours_screen.dart';

import 'package:smarter_jxufe/features/electricity/presentation/electricity_screen.dart';

import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';
import 'package:smarter_jxufe/features/home/data/providers/electricity_card_state.dart';

import 'package:smarter_jxufe/features/home/domain/grade_rank_badge.dart';
import 'package:smarter_jxufe/features/home/domain/dashboard_cards.dart';
import 'package:smarter_jxufe/features/home/domain/dashboard_homework_status.dart';

import 'package:smarter_jxufe/features/ims/grades/data/providers/weighted_grade_repository_provider.dart';

import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';

import 'package:smarter_jxufe/features/ims/menu/domain/ims_tab.dart';

import 'package:smarter_jxufe/features/ims/splash/presentation/ims_splash_screen.dart';

import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';

import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_card_state.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_screen.dart';

import 'package:smarter_jxufe/features/network_service/data/providers/network_usage_card_provider.dart';

import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';

import 'package:smarter_jxufe/features/splash/presentation/home_startup_provider.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_scope.dart';

import 'package:smarter_jxufe/features/home/presentation/dashboard_common.dart';
import 'package:smarter_jxufe/features/home/presentation/dashboard_panel.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';

Widget dashboardMetrics(
  BuildContext context,
  WidgetRef ref, {
  HomeStartupState? startup,
}) {
  final scheme = Theme.of(context).colorScheme;
  final f = fp(context);
  final electricityCard = startup == null
      ? ref.watch(electricityCardStateProvider) : null;
  final volunteerAsync = startup == null
      ? ref.watch(dashboardVolunteerHoursProvider) : null;
  final gradeAsync = startup == null
      ? ref.watch(weightedGradeRankingProvider(1)) : null;
  final netFee = startup == null ? ref.watch(netFeeCardStateProvider) : null;
  final network = startup == null ? ref.watch(networkUsageCardStateProvider) : null;
  final volunteer = dashboardCardValue(volunteerAsync);
  final grade = dashboardCardValue(gradeAsync);
  final netBalance = netFee?.summary?.balance;
  final startupContent = startup == null ? null : dashboardStartupContent(
    scheme, startup, guestMessage: '登录后查看',
  );
  final homework = dashboardHomework(context, ref);

    return LayoutBuilder(
      key: const Key('dashMetrics'),
      builder: (context, constraints) {
        // 列数公式与 [metricsLayout] 同一套（今日课程卡要用它算等高）。
        const gap = DashboardPanel.dashboardMetricGap;
        final cols = DashboardPanel.metricsLayout(constraints.maxWidth).cols;
        final width = (constraints.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            SizedBox(
              width: width,
              height: DashboardPanel.dashboardMetricCardHeight,
              child: _MetricCard(
                key: const Key('dashElectricityCard'),
                texture: cardTextureAt(0),
                icon: Icons.electrical_services,
                color: f.electricity,
                label: DashboardCard.electricity.label,
                refreshing: electricityCard?.loading == true &&
                    electricityCard?.balance != null,
                onTap: () => dashboardPush(context, const ElectricityScreen()),
                child: startupContent ?? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _valueArea(
                      scheme,
                      loading: electricityCard!.loading,
                      error: electricityCard.error,
                      value: electricityCard.balance,
                      unit: electricityCard.unit,
                      emptyText: '未绑定宿舍',
                      valueKey: const Key('dash_electricity'),
                    ),
                    _electricityStatus(context, electricityCard),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: width,
              height: DashboardPanel.dashboardMetricCardHeight,
              child: _MetricCard(
                key: const Key('dashNetFeeCard'),
                texture: cardTextureAt(1),
                icon: Icons.wifi_outlined,
                color: f.netFee,
                label: DashboardCard.network.label,
                refreshing: (netBalance != null && netFee!.loading) ||
                    (network?.useFlow != null && network!.loading),
                onTap: () => dashboardPush(context, const NetFeeScreen()),
                // 本周期已用流量塞右上角胶囊（用户 2026-09-19：「首页校园网卡片
                // 右上角显示当前使用流量数」），与排名 / 本学年胶囊同位置。
                trailing: network == null ? null : _networkTrafficCapsule(context, network),
                child: startupContent ?? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _valueArea(
                      scheme,
                      loading: netFee!.loading,
                      error: netFee.error,
                      value: netBalance == null ? null : fmtYuan(netBalance),
                      unit: '元',
                      emptyText: '暂无网费余额',
                      valueKey: const Key('dash_netfee'),
                    ),
                    _netFeeStatus(context, netFee),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: width,
              height: DashboardPanel.dashboardMetricCardHeight,
              child: _MetricCard(
                key: const Key('dashGradeCard'),
                texture: cardTextureAt(2),
                icon: Icons.auto_graph_outlined,
                color: f.grade,
                label: DashboardCard.weighted.label,
                refreshing: grade != null && gradeAsync!.isLoading,
                onTap: () => dashboardPush(
                  context,
                  ImsSplashScreen(initialTab: ImsTab.grade),
                ),
                // 排名不占卡片高度：塞右上角一枚胶囊（班级/专业/年级）。
                trailing: grade == null ? null : _gradeRankCapsule(context, grade),
                child: startupContent ?? _valueArea(
                  scheme,
                  loading: gradeAsync?.isLoading ?? false,
                  error: gradeAsync?.error,
                  value: grade?.grade,
                  unit: '分',
                  emptyText: '暂无成绩',
                  valueKey: const Key('dash_grade'),
                ),
              ),
            ),
            SizedBox(
              width: width,
              height: DashboardPanel.dashboardMetricCardHeight,
              child: _MetricCard(
                key: const Key('dashVolunteerCard'),
                texture: cardTextureAt(3),
                icon: Icons.volunteer_activism,
                color: f.volunteer,
                label: DashboardCard.volunteer.label,
                refreshing: volunteer != null && volunteerAsync!.isLoading,
                onTap: () => dashboardPush(context, const VolunteerHoursScreen()),
                // 本学年时长塞右上角胶囊（与排名胶囊同位置，不占卡片高度）。
                trailing: volunteer == null ? null : _volunteerYearCapsule(context, volunteer),
                child: startupContent ?? _valueArea(
                  scheme,
                  loading: volunteerAsync?.isLoading ?? false,
                  error: volunteerAsync?.error,
                  value: volunteer == null ? null : _trimHours(volunteer.total),
                  unit: 'h',
                  emptyText: '暂无志愿时长',
                  valueKey: const Key('dash_volunteer'),
                ),
              ),
            ),
            SizedBox(
              width: width,
              height: DashboardPanel.dashboardMetricCardHeight,
              child: homework,
            ),
          ],
        );
      },
    );
}

/// 优先展示共享缓存；无缓存的账号在首帧后仅自动同步一次。
Widget dashboardHomework(BuildContext context, WidgetRef ref) {
  final account = ref.watch(currentAccountProvider);
  final deadlinePrefs = ref.watch(homeworkDeadlinePrefsProvider).value;
  final now = DateTime.now();
  final startup = HomeStartupScope.isActive(context)
      ? ref.watch(homeStartupProvider)
      : null;
  final phase = startup?.account == account ? startup?.phase : null;
  final scheme = Theme.of(context).colorScheme;
  Widget empty(String message) => AppEmptyState(
    message: message, compact: true, padding: EdgeInsets.zero,
  );
  String errorMessage(Object error) => error is AppException
      ? friendlyErrorText(error)
      : '暂未取到作业，进入学习通重试';
  Widget failure(Object error) => Tooltip(
    message: errorMessage(error),
    child: dashboardInlineStatus(scheme, Icons.error_outline, errorMessage(error)),
  );
  Widget card(Widget child, {bool canOpen = false, bool refreshing = false}) =>
      _MetricCard(
        key: const Key('dash_homework'),
        icon: Icons.assignment_outlined,
        texture: cardTextureAt(4),
        color: fp(context).chaoxing,
        label: DashboardCard.homework.label,
        showHeader: false,
        refreshing: refreshing,
        onTap: canOpen
            ? () => dashboardPush(context, const ChaoxingScreen())
            : null,
        child: Flexible(child: child),
      );

  if (phase == HomeStartupPhase.restoring) {
    return card(const AppLoadingPulse(key: Key('dashHomeworkAccountLoading')));
  }
  if (phase == HomeStartupPhase.failed && startup?.error != null) {
    return card(failure(startup!.error!));
  }
  if (account.isEmpty || phase == HomeStartupPhase.guest) {
    return card(empty('登录后查看作业'));
  }

  final async = ref.watch(chaoxingControllerProvider);
  final controller = ref.read(chaoxingControllerProvider.notifier);
  final snapshot = controller.snapshotForAccount(account);
  final initialSync = !async.isLoading && !async.hasError &&
      controller.needsInitialHomeSync(account);
  if (initialSync) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && ref.read(currentAccountProvider) == account) {
        unawaited(controller.syncHomeIfUncached(account));
      }
    });
  }
  final works = snapshot?.openWorks ?? const <ChaoxingWork>[];
  final error = async.error;
  final warning = DashboardHomeworkStatus.fromSnapshot(snapshot);
  final status = error != null ? errorMessage(error) : warning?.text;
  if (works.isEmpty) {
    final Widget content;
    if (async.isLoading || initialSync) {
      content = const AppLoadingPulse(key: Key('dashHomeworkLoading'));
    } else if (error != null) {
      content = failure(error);
    } else {
      content = empty(DashboardHomeworkStatus.emptyMessage(warning));
    }
    return card(content, canOpen: true);
  }
  return card(
    Tooltip(
      message: [
        ?status,
        if (snapshot?.fetchedAt case final updated?) '更新于 ${chaoxingMomentText(updated)}',
      ].join(' · '),
      child: Column(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = math.min(
                  works.length,
                  homeworkPreviewCount(
                    constraints.maxHeight,
                    hasStatus: status != null,
                  ),
                ).toInt();
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final work in works.take(count))
                      SizedBox(
                        height: _homeworkPreviewHeight,
                        child: _homeworkPreview(context, work, deadlinePrefs, now),
                      ),
                    if (status != null)
                      SizedBox(
                        height: _homeworkStatusHeight,
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            height: 1.2,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    canOpen: true,
    refreshing: async.isLoading,
  );
}

const double _homeworkPreviewHeight = 32;
const double _homeworkStatusHeight = 14;

/// 根据卡片内容区实际高度计算可展示的作业条数。
int homeworkPreviewCount(double availableHeight, {bool hasStatus = false}) {
  if (!availableHeight.isFinite) return 0;
  final contentHeight = math.max(
    0.0,
    availableHeight - (hasStatus ? _homeworkStatusHeight : 0),
  );
  return (contentHeight / _homeworkPreviewHeight).floor();
}

Widget _homeworkPreview(
  BuildContext context,
  ChaoxingWork work,
  HomeworkDeadlinePrefs deadlinePrefs,
  DateTime now,
) {
  final scheme = Theme.of(context).colorScheme;
  final deadline = deadlinePrefs.remainingText(work.dueAt, now);
  final metadata = TextStyle(fontSize: 10, height: 1.2, color: scheme.onSurfaceVariant);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              work.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                height: 1.25,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              deadline,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
          ),
        ],
        ),
      Row(
        children: [
          Expanded(
            child: Text(
              work.courseName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: metadata,
            ),
          ),
          const SizedBox(width: 4),
          Flexible(child: FittedBox(fit: BoxFit.scaleDown,
            child: Text('截止 ${chaoxingMomentText(work.dueAt)}',
              maxLines: 1, style: metadata))),
        ],
      ),
    ],
  );
}

  Widget _gradeRankCapsule(BuildContext context, WeightedGrade grade) {
    final accent = appCardAccent(context);
    return Tooltip(
      message: gradeRankTooltip(
        classRank: grade.classRank,
        majorRank: grade.majorRank,
        gradeRank: grade.gradeRank,
      ),
      child: Container(
        key: const Key('dash_grade_rank'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: appCardAccentSoft(context),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          gradeRankBadge(
            classRank: grade.classRank,
            majorRank: grade.majorRank,
            gradeRank: grade.gradeRank,
          ),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: accent,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
}

  Widget _volunteerYearCapsule(
    BuildContext context,
    VolunteerHoursStats stats,
  ) {
    final f = fp(context);
    final text = stats.yearKnown
        ? '本学年 ${_trimHours(stats.currentYear)}h'
        : '本学年 —';
    final message = stats.yearKnown
        ? '${stats.yearLabel}志愿时长 ${_trimHours(stats.currentYear)} 小时'
              '${stats.previousYear > 0 ? ' · 上一学年 ${_trimHours(stats.previousYear)} 小时' : ''}'
        : '活动日期获取失败，无法判定本学年志愿时长';
    return Tooltip(
      message: message,
      child: Container(
        key: const Key('dash_volunteer_year'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.tint(context, f.volunteer, 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: f.volunteer,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
}

  Widget? _networkTrafficCapsule(
    BuildContext context,
    NetworkUsageCardState state,
  ) {
    final f = fp(context);
    final flow = state.useFlow;
    if (flow == null && state.loading) {
      return const Tooltip(
        message: '正在读取本计费周期流量…',
        child: AppLoadingPulse(size: 18),
      );
    }
    if (flow == null && !state.failed) return null;
    final change = state.change;
    final feedback = state.failed
        ? (flow == null ? '流量更新失败' : '流量更新失败，当前显示缓存')
        : change?.text;
    final marker = state.failed
        ? Icons.error_outline
        : switch (change?.kind) {
            NetworkUsageChangeKind.increased => Icons.arrow_upward,
            NetworkUsageChangeKind.decreased => Icons.arrow_downward,
            NetworkUsageChangeKind.updated => Icons.update,
            null => null,
          };
    final time = state.fetchedAt?.toLocal();
    final clock = time == null ? null : [time.hour, time.minute, time.second]
        .map((part) => part.toString().padLeft(2, '0'))
        .join(':');
    final message = [
      '本计费周期已用流量',
      if (state.planName.isNotEmpty) '套餐 ${state.planName}',
      if (state.useTime > 0) '已用 ${networkFormatMinutes(state.useTime)}',
      ?feedback,
      if (clock != null) '更新于 $clock',
    ].join(' · ');
    return Tooltip(
      message: message,
      excludeFromSemantics: true,
      child: Container(
        key: const Key('dash_netflow'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.tint(context, f.netFee, 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Semantics(
          label: flow == null ? message : '${networkFormatFlow(flow)} · $message',
          excludeSemantics: true,
          liveRegion: feedback != null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (marker != null) Icon(marker, size: 12, color: f.netFee),
              if (marker != null && flow != null) const SizedBox(width: 2),
              if (flow != null)
                Text(
                  networkFormatFlow(flow),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: f.netFee,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
}

Widget _netFeeStatus(BuildContext context, NetFeeCardState state) {
  final change = state.balanceChangeText;
  final failure = state.failureText;
  final updatedAt = state.updatedAtText;
  final message = failure ?? change ?? updatedAt;
  if (message == null) return const SizedBox.shrink();
  final theme = Theme.of(context);
  final text = Semantics(
    liveRegion: failure != null || change != null,
    child: Text(message, maxLines: 1, style: theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      height: 1.2,
      color: change != null ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
    )),
  );
  return FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: updatedAt != null && updatedAt != message
        ? Tooltip(message: updatedAt, child: text)
        : text,
  );
}

Widget _electricityStatus(BuildContext context, ElectricityCardState state) {
  final message = state.statusText;
  if (message == null) return const SizedBox.shrink();
  final theme = Theme.of(context);
  final attention = state.failed || state.balanceChangeText != null;
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Semantics(
      liveRegion: attention,
      label: message,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.failed) ...[
            Icon(Icons.cloud_off_outlined, size: 12, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 10.5,
                height: 1.15,
                color: attention ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _valueArea(
  ColorScheme scheme, {
  required bool loading,
  required Object? error,
  required String? value,
  required String unit,
  required String emptyText,
  required Key valueKey,
}) {
  if (value == null) {
    if (loading) return const AppLoadingPulse();
    if (error != null) {
      return dashboardInlineStatus(
        scheme, Icons.error_outline,
        error is AppException ? friendlyErrorText(error) : '获取失败，下拉重试',
      );
    }
    return dashboardInlineStatus(scheme, Icons.link_off, emptyText);
  }
    return FittedBox(
      key: valueKey,
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 4),
          Text(
            unit,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
}

  String _trimHours(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool refreshing;
  final bool showHeader;
  final Widget child;

  /// 右上角角标纹理（§54）。首页这四张指标卡是**一排并列**的统计卡，
  /// 按 index 轮换 —— 参考图那种「一排四张四种纹理」。
  final CardTextureKind texture;

  const _MetricCard({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    this.onTap,
    this.trailing,
    this.refreshing = false,
    this.showHeader = true,
    this.texture = kCardTextureDefaultKind,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Theme.of(context).cardTheme.color,
      borderOnForeground: false,
      shape: appCardShape(context, texture: texture),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: color.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showHeader) ...[
                Row(
                  children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.tint(context, color, 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(icon, size: 18, color: color),
                        if (refreshing)
                          Positioned(
                            bottom: 0,
                            child: Tooltip(
                              message: '正在更新…',
                              child: Semantics(
                                label: '正在更新…',
                                child: AppLoadingPulse(size: 18),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 6),
                    trailing!,
                  ],
                  ],
                ),
                const SizedBox(height: 14),
              ],
              child,
            ],
          ),
        ),
      ),
    );
  }
}
