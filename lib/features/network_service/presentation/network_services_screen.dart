import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/network_service/data/datasources/network_service_remote_datasource.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_account_services.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_reopen_date_window.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_status_options.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_actions.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_common.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 账号服务分页：账号服务 / 资费介绍 / 办理记录。
enum NetworkServicesTab { services, plans, logs }

/// 账号服务（自助服务系统「服务」页）：账号报停 / 账号复通 / 预约套餐 /
/// 我的设备（跳设备页）/ 资费介绍 / 绑定运营商账号。
///
/// 写操作一律「二次确认 → 提交 → 写后对账刷新」；与小程序一致地给出
/// 「立即」与「预约」两种口径。
class NetworkServicesScreen extends ConsumerStatefulWidget {
  const NetworkServicesScreen({
    super.key,
    this.initialTab = NetworkServicesTab.services,
  });

  final NetworkServicesTab initialTab;

  @override
  ConsumerState<NetworkServicesScreen> createState() =>
      _NetworkServicesScreenState();
}

class _NetworkServicesScreenState extends ConsumerState<NetworkServicesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: NetworkServicesTab.values.length,
    vsync: this,
    initialIndex: widget.initialTab.index,
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _refreshAll() {
    ref.invalidate(networkAccountProvider);
    ref.invalidate(networkPlansProvider);
    ref.invalidate(networkStopLogsProvider);
    ref.invalidate(networkReopenLogsProvider);
    ref.invalidate(networkPackageLogsProvider);
    ref.invalidate(networkPackageOptionsProvider);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('账号服务'),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _refreshAll,
            icon: const Icon(Icons.refresh_outlined, size: 20),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: '账号服务'),
            Tab(text: '资费介绍'),
            Tab(text: '办理记录'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [_servicesTab(), _plansTab(), _logsTab()],
      ),
    );
  }

  // ---------- 账号服务 ----------

  Widget _servicesTab() {
    final accountAsync = ref.watch(networkAccountProvider);
    return RefreshIndicator(
      onRefresh: () async {
        _refreshAll();
        await ref.read(networkAccountProvider.future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          accountAsync.when(
            loading: () => networkLoadingCard(context),
            error: (error, _) => networkErrorCard(
              context,
              error,
              onRetry: () => ref.invalidate(networkAccountProvider),
            ),
            data: (account) {
              final cycle = account.serviceBillingCycle;
              final statusColor = account.active
                  ? fp(context).networkServiceOk
                  : fp(context).networkServiceStop;
              return networkCard(
                context,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '账号状态',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        networkBadge(context, account.statusLabel, statusColor),
                        const Spacer(),
                        Text(
                          '余额 ${account.leftMoney.toStringAsFixed(2)} 元',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: networkAccent(context),
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    networkInfoRow(
                      context,
                      label: '当前套餐',
                      value: account.planName,
                    ),
                    networkInfoRow(
                      context,
                      label: '计费方式',
                      value: account.payStyleLabel,
                    ),
                    if (cycle != null)
                      networkInfoRow(
                        context,
                        // ⚠ 术语与小程序 / 学校 `/dashboard` 对齐：「计费周期」，
                        // 并且**起 ~ 止一起显示**（用户 2026-10-11 拍板，见 ⑦ 的 7.2）。
                        // 唯一出处 = `kNetFeeCycleLabel`。
                        label: kNetFeeCycleLabel,
                        value: cycle,
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          networkCard(
            context,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                networkRecordTile(
                  context,
                  icon: Icons.pause_circle_outline,
                  title: NetworkAccountServiceEntry.stop.title,
                  subtitle: NetworkAccountServiceEntry.stop.description,
                  trailing: '办理',
                  onTap: () => _statusDialog(NetworkStatusOptions.stop),
                ),
                Divider(
                  height: 1,
                  indent: 60,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                networkRecordTile(
                  context,
                  icon: Icons.play_circle_outline,
                  title: NetworkAccountServiceEntry.reopen.title,
                  subtitle: NetworkAccountServiceEntry.reopen.description,
                  trailing: '办理',
                  onTap: () => _statusDialog(NetworkStatusOptions.reopen),
                ),
                Divider(
                  height: 1,
                  indent: 60,
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                networkRecordTile(
                  context,
                  icon: Icons.swap_horiz_outlined,
                  title: NetworkAccountServiceEntry.reservePackage.title,
                  subtitle: NetworkAccountServiceEntry.reservePackage.description,
                  trailing: '办理',
                  onTap: () => _packageDialog(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          networkCard(
            context,
            padding: EdgeInsets.zero,
            child: networkRecordTile(
              context,
              icon: Icons.hub_outlined,
              title: NetworkAccountServiceEntry.bindOperator.title,
              subtitle: NetworkAccountServiceEntry.bindOperator.description,
              accent: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // ---------- 资费介绍 ----------

  Widget _plansTab() {
    final async = ref.watch(networkPlansProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(networkPlansProvider);
        await ref.read(networkPlansProvider.future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          async.when(
            loading: () => networkLoadingCard(context, text: '正在读取资费…'),
            error: (error, _) => networkErrorCard(
              context,
              error,
              onRetry: () => ref.invalidate(networkPlansProvider),
            ),
            data: (plans) {
              if (plans.isEmpty) {
                return networkEmptyCard(
                  context,
                  icon: Icons.price_change_outlined,
                  text: '暂无可选资费。',
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  networkCard(
                    context,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < plans.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 60,
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                          networkRecordTile(
                            context,
                            icon: Icons.local_offer_outlined,
                            title: plans[i].name,
                            subtitle: plans[i].description,
                            trailing: plans[i].id.isEmpty
                                ? null
                                : '资费 ${plans[i].id}',
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '资费由学校统一配置；更换套餐用上面的「预约套餐」。',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ---------- 办理记录 ----------

  Widget _logsTab() {
    final stops = ref.watch(networkStopLogsProvider);
    final reopens = ref.watch(networkReopenLogsProvider);
    final packages = ref.watch(networkPackageLogsProvider);
    final scheme = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(networkStopLogsProvider);
        ref.invalidate(networkReopenLogsProvider);
        ref.invalidate(networkPackageLogsProvider);
        await ref.read(networkStopLogsProvider.future);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          networkSectionTitle(context, '报停记录'),
          const SizedBox(height: 8),
          stops.when(
            loading: () => networkLoadingCard(context, text: '正在读取报停记录…'),
            error: (error, _) => networkErrorCard(
              context,
              error,
              onRetry: () => ref.invalidate(networkStopLogsProvider),
            ),
            data: (logs) => logs.isEmpty
                ? networkEmptyCard(context, text: networkNoStopLogsText)
                : networkCard(
                    context,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < logs.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 60,
                              color: scheme.outlineVariant,
                            ),
                          networkRecordTile(
                            context,
                            icon: Icons.pause_circle_outline,
                            title: networkFormatDateTime(logs[i].operatedAt),
                            subtitle: logs[i].memo,
                            accent: fp(context).networkServiceStop,
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 22),
          networkSectionTitle(context, '复通记录'),
          const SizedBox(height: 8),
          reopens.when(
            loading: () => networkLoadingCard(context, text: '正在读取复通记录…'),
            error: (error, _) => networkErrorCard(
              context,
              error,
              onRetry: () => ref.invalidate(networkReopenLogsProvider),
            ),
            data: (logs) => logs.isEmpty
                ? networkEmptyCard(context, text: networkNoReopenLogsText)
                : networkCard(
                    context,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < logs.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 60,
                              color: scheme.outlineVariant,
                            ),
                          networkRecordTile(
                            context,
                            icon: Icons.play_circle_outline,
                            title: networkFormatDateTime(logs[i].operatedAt),
                            subtitle: logs[i].description,
                            accent: fp(context).networkServiceOk,
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 22),
          networkSectionTitle(context, '套餐变更记录'),
          const SizedBox(height: 8),
          packages.when(
            loading: () => networkLoadingCard(context, text: '正在读取套餐记录…'),
            error: (error, _) => networkErrorCard(
              context,
              error,
              onRetry: () => ref.invalidate(networkPackageLogsProvider),
            ),
            data: (logs) => logs.isEmpty
                ? networkEmptyCard(context, text: networkNoPackageLogsText)
                : networkCard(
                    context,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < logs.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 60,
                              color: scheme.outlineVariant,
                            ),
                          networkRecordTile(
                            context,
                            icon: Icons.swap_horiz_outlined,
                            title: '${logs[i].fromPlan} → ${logs[i].toPlan}',
                            subtitle: [
                              if (logs[i].changedAt != null)
                                '操作 ${networkFormatDateTime(logs[i].changedAt)}',
                              if (logs[i].effectiveAt != null)
                                '生效 ${networkFormatDateTime(logs[i].effectiveAt)}',
                              if (logs[i].state.isNotEmpty) logs[i].state,
                              if (logs[i].memo.isNotEmpty) logs[i].memo,
                            ].join(' · '),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ---------- 写操作 ----------

  Future<void> _statusDialog(NetworkStatusOptions options) async {
    final account = ref.read(currentAccountProvider);
    final stopping = options == NetworkStatusOptions.stop;
    const now = NetworkStatusTiming.now;
    const scheduled = NetworkStatusTiming.scheduled;
    final choice = await showDialog<NetworkStatusTiming>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: stopping
            ? const Icon(Icons.pause_circle_outline)
            : const Icon(Icons.play_circle_outline),
        title: Text(options.title),
        content: Text(
          '${options.effect}\n\n'
          '· ${options.labelFor(now)}：${options.effectFor(now)}；\n'
          '· ${options.labelFor(scheduled)}：${options.effectFor(scheduled)}。',
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(scheduled),
            child: Text(options.labelFor(scheduled)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(now),
            style: stopping
                ? FilledButton.styleFrom(
                    backgroundColor: AppColors.errorFill(context),
                    foregroundColor: AppColors.onErrorFill(context),
                  )
                : null,
            child: Text(options.labelFor(now)),
          ),
        ],
      ),
    );
    if (choice == null || !mounted || ref.read(currentAccountProvider) != account) return;

    DateTime? date;
    if (options.requiresDate(choice)) {
      final window = NetworkReopenDateWindow(DateTime.now());
      date = await showDatePicker(
        context: context,
        initialDate: window.earliest,
        firstDate: window.earliest,
        lastDate: window.latest,
        helpText: '选择预约复通日期',
      );
      if (date == null || !mounted) return;
    }

    await _submitAccountStatus(
      account,
      stopping ? NetworkStatusAction.stop : NetworkStatusAction.reopen,
      immediate: choice == now,
      date: date,
    );
  }

  Future<void> _submitAccountStatus(
    String account,
    NetworkStatusAction action, {
    required bool immediate,
    DateTime? date,
  }) async {
    bool stillCurrent() => mounted && ref.read(currentAccountProvider) == account;
    if (!stillCurrent()) return;
    final dio = ref.read(wxcourseDioProvider);
    void refreshCurrentAccount() {
      if (stillCurrent()) _refreshAll();
    }
    final label = action == NetworkStatusAction.stop ? '报停' : '复通';
    await runNetworkAction(
      context,
      ref,
      action: (guid) async {
        try {
          await AppKernel.instance.changeNetworkAccountStatus(
            account, guid, action, immediate: immediate, date: date, dio: dio,
            beforeWrite: () {
              if (!stillCurrent()) {
                throw const NetworkServiceException('账号已切换，未提交办理。');
              }
            },
          );
        } on NetworkStatusWriteException catch (error) {
          if (error.failure == NetworkStatusWriteFailure.outcomeUnknown) {
            refreshCurrentAccount();
          }
          rethrow;
        }
        return NetworkActionResult(
          success: true,
          message: immediate ? '已确认$label生效' : '校园网已受理预约$label',
        );
      },
      invalidate: refreshCurrentAccount,
    );
  }

  Future<void> _packageDialog() async {
    final account = ref.read(currentAccountProvider);
    final List<NetworkPackageChoice> options;
    try {
      options = await ref.read(networkPackageOptionsProvider.future);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(friendlyErrorText(error)),
          ),
        );
      return;
    }
    if (!mounted || ref.read(currentAccountProvider) != account ||
        options.isEmpty) {
      return;
    }

    final picked = await showDialog<NetworkPackageChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.swap_horiz_outlined),
        title: const Text('预约套餐'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '${NetworkPackageOptions.effectText}。',
              style: TextStyle(fontSize: 13, height: 1.6),
            ),
            const SizedBox(height: 12),
            for (final plan in options)
              ListTile(
                dense: true,
                enabled: plan.planRef != null,
                contentPadding: EdgeInsets.zero,
                title: Text(plan.name, style: const TextStyle(fontSize: 13.5)),
                subtitle: plan.description.isEmpty
                    ? null
                    : Text(
                        plan.description,
                        style: const TextStyle(fontSize: 11.5, height: 1.4),
                      ),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: plan.planRef == null
                    ? null
                    : () => Navigator.of(dialogContext).pop(plan),
              ),
            if (options.any((plan) => plan.planRef == null))
              const Text('无法唯一核对的套餐暂不可预约。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    final planRef = picked?.planRef;
    if (picked == null || planRef == null || !mounted ||
        ref.read(currentAccountProvider) != account) return;
    final dio = ref.read(wxcourseDioProvider);
    void refreshCurrentAccount() {
      if (mounted && ref.read(currentAccountProvider) == account) _refreshAll();
    }
    await runNetworkAction(
      context,
      ref,
      action: (guid) async {
        try {
          await AppKernel.instance.reserveNetworkPackage(
            account, guid, picked.name, planRef: planRef, dio: dio,
            beforeWrite: () {
              if (!mounted || ref.read(currentAccountProvider) != account) {
                throw const NetworkServiceException('账号已切换，未提交预约。');
              }
            },
          );
        } on NetworkPackageWriteException catch (error) {
          if (error.failure == NetworkPackageWriteFailure.outcomeUnknown) {
            refreshCurrentAccount();
          }
          rethrow;
        }
        return const NetworkActionResult(success: true, message: '已确认套餐预约');
      },
      invalidate: refreshCurrentAccount,
    );
  }
}
