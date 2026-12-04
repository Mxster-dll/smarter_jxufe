import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/net_fee/domain/charge_document.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_recharge.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/charge_doc_screen.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_card_state.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_pay_screen.dart';
import 'package:smarter_jxufe/features/net_fee/presentation/net_fee_recharge_sheet.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_service_section.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/platform_guid/presentation/guid_guide_screen.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 校园网（原「网费」）：账户余额充值 + 网络服务。
///
/// 计费段双源兜底（用户拍板）：已配置平台 GUID → 小程序实时计费源
/// （余额 + 近一年充值记录）；未配置 → 门户个人数据中心概览源（仅余额）。
///
/// 第二段「网络服务」= 学校自助服务系统的真实数据（账号概览 / 在线设备 /
/// 近期上网记录 / 账单与服务入口），实现见 `features/network_service/`。
class NetFeeScreen extends ConsumerStatefulWidget {
  const NetFeeScreen({super.key});

  @override
  ConsumerState<NetFeeScreen> createState() => _NetFeeScreenState();
}

class _NetFeeScreenState extends ConsumerState<NetFeeScreen> {
  bool _campusCardPaymentInFlight = false;

  late final PageAutoRefresher _autoRefresh = PageAutoRefresher(
    onRefresh: _refreshAll,
  );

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

  /// 首次进入 / 从子页面返回 / 回前台：两段一起刷新。
  void _refreshAll() {
    if (!mounted) return;
    _refresh();
    invalidateNetworkService(ref);
  }

  Future<void> _refresh() => refreshNetFeeCard(ref);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final card = ref.watch(netFeeCardStateProvider);
    final refreshing = card.loading;
    final summary = card.summary;

    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('校园网'),
        // 实时计费源依赖平台标识（GUID）。
        settingsSections: const [SettingsSection.platformGuid],
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
          children: [
            if (summary != null) ...[
              _buildSourceRow(context, scheme, summary),
              const SizedBox(height: 12),
              _buildBalanceCard(context, scheme, summary, card),
              if (!refreshing && summary.hasGuid && summary.liveError != null) ...[
                const SizedBox(height: 12),
                AppRefreshIndicator(
                  active: false,
                  message: summary.source == NetFeeSource.portal
                      ? '实时计费源不可用，当前显示门户概览余额。'
                      : '实时计费源不可用。',
                ),
              ],
              if (!summary.hasGuid) ...[
                const SizedBox(height: 12),
                _buildGuidHint(context, scheme),
              ],
              if (summary.records.isNotEmpty || (!refreshing && summary.recordsChanged)) ...[
                const SizedBox(height: 22),
                appSectionTitle(
                  context,
                  text: '充值记录',
                  trailing: !refreshing && summary.recordsChanged
                      ? Semantics(liveRegion: true, child: const Text('记录已更新'))
                      : null,
                ),
                const SizedBox(height: 10),
                if (summary.records.isNotEmpty)
                  _buildRecordsCard(context, scheme, summary.records)
                else
                  const AppEmptyState(compact: true, message: '暂无充值记录'),
              ],
            ] else if (card.error case final error?)
              _whiteCard(
                context,
                child: AppErrorState(
                  compact: true,
                  error: error,
                  onRetry: _refresh,
                ),
              )
            else
              _whiteCard(
                context,
                child: const AppLoadingState(compact: true, message: '正在读取校园网余额…'),
              ),
            const SizedBox(height: 24),
            // 充值问题答疑 / 网费充值须知（2026-10-11 加 · ⑦ 的 7.5）。
            // 内容 = 学校那两页公开静态页，**网络取回 + 我们自己的 UI 渲染**
            // （不内嵌 WebView、不做内置副本）：学校改版自动跟上。
            _sectionTitle(context, '充值问题'),
            const SizedBox(height: 10),
            _buildChargeHelp(context, scheme),
            const SizedBox(height: 24),
            _sectionTitle(context, '网络服务'),
            const SizedBox(height: 10),
            NetworkServiceSection(
              onConfigureGuid: _showGuidDialog,
              onWechatRecharge: _startNetworkRecharge,
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 顶部：来源 + 配置入口 ----------

  Widget _buildSourceRow(
    BuildContext context,
    ColorScheme scheme,
    NetFeeSummary summary,
  ) {
    final live = summary.source == NetFeeSource.wxLive;
    return Row(
      children: [
        Icon(
          live ? Icons.cloud_done_outlined : Icons.storage_outlined,
          size: 16,
          color: live ? scheme.primary : scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Text(
          summary.source == NetFeeSource.none
              ? '暂无可用数据源'
              : '当前数据源：${summary.source.label}${summary.hasGuid ? '' : '（免配置）'}',
          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: _showGuidDialog,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          icon: Icon(
            summary.hasGuid ? Icons.settings_outlined : Icons.add_link_outlined,
            size: 16,
          ),
          label: Text(summary.hasGuid ? '实时源配置' : '启用实时源'),
        ),
      ],
    );
  }

  // ---------- 余额大卡 ----------

  Widget _buildBalanceCard(
    BuildContext context,
    ColorScheme scheme,
    NetFeeSummary summary,
    NetFeeCardState card,
  ) {
    final account = summary.username?.trim() ?? '';
    final failure = card.failureText;
    final updatedAt = card.updatedAtText;
    return _whiteCard(
      context,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.tint(context, scheme.primary, 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.wifi_outlined,
                    size: 22,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '账户余额',
                        style: TextStyle(
                          fontSize: 13.5,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        summary.source == NetFeeSource.wxLive
                            ? '实时校园网计费源'
                            : summary.source == NetFeeSource.portal
                            ? '门户概览口径（非实时）'
                            : '',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (summary.balance == null)
              Text(
                '暂无可用余额数据',
                style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  AnimatedSwitcher(
                    key: const Key('netfee_balance'),
                    duration: MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 280),
                    child: Text(
                      fmtYuan(summary.balance!),
                      key: ValueKey((summary.source, summary.balance)),
                      style: TextStyle(
                        fontSize: 46,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                        color: scheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '元',
                    style: TextStyle(
                      fontSize: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            if (card.balanceChangeText case final changeText?) ...[
              const SizedBox(height: 8),
              Semantics(
                key: const Key('netfee_balance_change'),
                liveRegion: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      card.balanceChange! > 0
                          ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                      size: 15,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        changeText,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (card.loading || failure != null) ...[
              const SizedBox(height: 10),
              AppRefreshIndicator(
                active: card.loading,
                message: failure ?? '正在更新…',
              ),
            ],
            if (updatedAt != null) ...[
              const SizedBox(height: 6),
              Text(updatedAt,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  )),
            ],
            const SizedBox(height: 14),
            Divider(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.badge_outlined,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '账号 ${summary.username ?? ''}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const Key('netfee_recharge'),
                  onPressed: account.isEmpty
                      ? null
                      : () => _startRecharge(summary),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(Icons.add_card_outlined, size: 18),
                  label: const Text('充值'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 充值（2026-10-09 加） ----------

  /// 充值：面板收集「账号 + 金额」→ **App 自己的收银台**（二维码就在里面）→ 回来自动刷新。
  ///
  /// ⚠ **刻意不在这里手动 invalidate**：本页挂着 `PageAutoRefresher.subscribeRoute`，
  /// 「从子页面返回」会走 `didPopNext → _refreshAll()`。两条路都留着就是同一 tick
  /// 的重复取数（AGENTS §3 那条「能 await push 就 await push」的反面教材）。
  ///
  /// ⚠ 实测（`test/net_fee_recharge_test.dart`）：**关掉充值面板本身也会触发一次
  /// 刷新** —— `ModalBottomSheetRoute` 被 pop 时 `appRouteObserver` 同样发
  /// `didPopNext`（取数量 1 → 2）。这一次数**有意留下**：用户刚离开余额卡，
  /// 支付前后本来就该看到新值；要省掉它得引入「抑制下一次 didPopNext」的机制，不值。
  ///
  /// 口径（下单 / 取码 / 轮询那三步）见
  /// `data/datasources/net_fee_recharge_remote_datasource.dart` 文件头。
  Future<void> _startRecharge(NetFeeSummary summary) async {
    final request = await showNetFeeRechargeSheet(
      context,
      account: summary.username,
      balance: summary.balance,
    );
    if (request == null || !mounted) return;

    // 「不是给自己充」要单独确认一次：钱进了别人账号就退不回来（2026-10-09 六轮）。
    final self = summary.username?.trim() ?? '';
    if (self.isNotEmpty && request.account != self) {
      if (request.kind == NetFeeChargeKind.campusCard) {
        // 校方写死「校园卡扣费只能给自己充值」——面板里已经把账号锁回自己了，
        // 这一条是兜底（例如余额是门户兜底值、或以后面板改了）。
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text('校园卡只能给自己充值（校方限制），请把账号改回自己的。'),
            ),
          );
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.warning_amber_outlined),
          title: const Text('给别人充值？'),
          content: Text(
            '账号 ${request.account} 不是你的上网账号（$self）。\n\n'
            '充值成功后这笔钱会进对方账号，退不回来。',
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('netfeeOtherAccountConfirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('确认给别人充'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    // 校园卡：直接从卡余额扣，没有二维码那一步（校方 `…/pay/cardPay`）。
    if (request.kind == NetFeeChargeKind.campusCard) {
      await _payByCampusCard(request);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NetFeePayScreen(request: request),
      ),
    );
  }

  /// 网络服务入口只允许微信充值；收银台仍由校园网宿主负责装配。
  Future<void> _startNetworkRecharge(NetworkAccount networkAccount) async {
    final request = await showNetFeeRechargeSheet(
      context,
      account: networkAccount.userName,
      balance: networkAccount.leftMoney,
      kinds: const <NetFeeChargeKind>[NetFeeChargeKind.weixin],
    );
    if (request == null || !mounted) return;

    final self = networkAccount.userName.trim();
    if (self.isNotEmpty && request.account != self) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.warning_amber_outlined),
          title: const Text('给别人充值？'),
          content: Text(
            '账号 ${request.account} 不是你的上网账号（$self）。\n\n'
            '充值成功后这笔钱会进对方账号，退不回来。',
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('netsvcRechargeOtherConfirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('确认给别人充'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final paid = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => NetFeePayScreen(request: request),
      ),
    );
    if (paid == true && mounted) {
      _refreshAll();
    }
  }

  /// 校园卡支付：**真扣款**。
  ///
  /// 链路口径见 `data/datasources/net_fee_remote_datasource.dart` 的
  /// `fetchChargeTypes` / `payByCampusCard`：先换 `enc` + `openId`，
  /// 再向校方下发的 `card` 地址提交 `{username, openId, total_fee}`。
  ///
  /// ⚠ 校方接口一提交就扣、没有密码也没有「未支付」中间态 → 这里**必须**再确认一次
  /// （面板里已经用红字说清，但那是说明不是确认）。
  Future<void> _payByCampusCard(NetFeeRechargeRequest request) async {
    if (_campusCardPaymentInFlight) return;
    final selectedAccount = ref.read(currentAccountProvider);
    final amountText = fmtYuan(request.amount);
    final account = request.account;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.credit_card_outlined),
        title: const Text('用校园卡支付？'),
        content: Text(
          '将从校园卡余额中扣除 $amountText 元，为账号 $account 充值网费。\n\n'
          '校方说明：校园卡扣费只能给自己充值；扣款成功即为网费充值成功。',
          style: const TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('netfeeCampusPayConfirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('确认扣款 $amountText 元'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _campusCardPaymentInFlight) return;
    _campusCardPaymentInFlight = true;

    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text('正在从校园卡扣款…'),
          duration: Duration(seconds: 30),
        ),
      );
    try {
      final source = ref.read(netFeeRemoteDataSourceProvider);
      final guid = await ref.read(platformGuidProvider.future);
      final error = await AppKernel.instance.payNetFeeByCampusCard(
        request: request,
        selectedAccount: selectedAccount,
        readGuid: () async => guid,
        remote: source,
        beforeSubmit: () {
          if (!mounted || ref.read(currentAccountProvider) != selectedAccount) {
            throw const NetFeeCampusCardAccountException();
          }
          final currentGuid = ref.read(platformGuidProvider);
          if (currentGuid.isLoading || currentGuid.valueOrNull != guid) {
            throw const NetFeeCampusCardUnavailableException('平台标识已变更，未提交校园卡扣款。');
          }
        },
      );
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              error ??
                  '校园卡扣款成功，$amountText 元已充入账号 $account。'
                      '到账可能略有延迟，余额马上刷新。',
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      if (error == null) _refreshAll();
    } catch (e) {
      if (!mounted) return;
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(friendlyErrorText(e)),
            duration: const Duration(seconds: 6),
          ),
        );
    } finally {
      _campusCardPaymentInFlight = false;
    }
  }

  // ---------- 充值问题（答疑 / 须知，2026-10-11 加） ----------

  /// 两个入口都指向**自家渲染**的页面（`ChargeDocScreen`）：
  /// 《充值问题答疑》= 小程序里那个 4 问 4 答 + 报修电话；
  /// 《网费充值须知》= 充值面板里那个勾选框对应的 6 条（含 30 个日历日口径）。
  Widget _buildChargeHelp(BuildContext context, ColorScheme scheme) {
    return _whiteCard(
      context,
      child: Column(
        children: [
          _chargeHelpTile(
            context,
            scheme,
            icon: Icons.help_outline,
            title: ChargeDocKind.faq.title,
            subtitle: '充值成功但余额为 0 / 充错账号 / 报错与套餐 / 连上路由器仍不能上网',
            kind: ChargeDocKind.faq,
          ),
          Divider(height: 1, indent: 60, color: scheme.outlineVariant),
          _chargeHelpTile(
            context,
            scheme,
            icon: Icons.menu_book_outlined,
            title: ChargeDocKind.notice.title,
            subtitle: '充值前必读：所有套餐计费周期都是 30 个日历日',
            kind: ChargeDocKind.notice,
          ),
        ],
      ),
    );
  }

  Widget _chargeHelpTile(
    BuildContext context,
    ColorScheme scheme, {
    required IconData icon,
    required String title,
    required String subtitle,
    required ChargeDocKind kind,
  }) {
    return ListTile(
      key: Key('netfeeChargeDoc-${kind.key}'),
      contentPadding: const EdgeInsets.fromLTRB(14, 4, 10, 4),
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: AppColors.tint(context, scheme.primary, 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 18, color: scheme.primary),
      ),
      title: Text(title, style: const TextStyle(fontSize: 13.5)),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 11.5, height: 1.4, color: scheme.onSurfaceVariant),
      ),
      trailing: Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ChargeDocScreen(kind: kind)),
      ),
    );
  }

  // ---------- 未配置 GUID 提示 ----------

  Widget _buildGuidHint(BuildContext context, ColorScheme scheme) {
    return _whiteCard(
      context,
      color: AppColors.tint(context, scheme.primary, 0.04),
      shape: appCardShape(context).copyWith(
        side: BorderSide(
          color: AppColors.tintBorder(context, scheme.primary, 0.08),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18, color: scheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '未配置微信平台标识，当前余额来自门户个人数据中心（非实时计费）。\n'
                '点击右上「启用实时源」填写平台标识后，可获取实时余额与充值记录。',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 充值记录 ----------

  Widget _buildRecordsCard(
    BuildContext context,
    ColorScheme scheme,
    List<NetFeeRecord> records,
  ) {
    return _whiteCard(
      context,
      child: Column(
        children: [
          for (var i = 0; i < records.length; i++) ...[
            if (i > 0)
              Divider(height: 1, indent: 62, color: scheme.outlineVariant),
            _buildRecordRow(context, scheme, records[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildRecordRow(
    BuildContext context,
    ColorScheme scheme,
    NetFeeRecord record,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.tint(context, scheme.primary, 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.add_card_outlined,
              size: 18,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _recordTitle(record),
                  style: const TextStyle(fontSize: 13.5),
                ),
                const SizedBox(height: 3),
                Text(
                  _fmtTime(record.paidAt),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '+${fmtYuan(record.payMoney)} 元',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: scheme.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _recordTitle(NetFeeRecord record) {
    final type = record.feeType.isNotEmpty
        ? record.feeType
        : record.businessType;
    if (type.contains('储值') || type.contains('充值')) return '校园网充值';
    return type.isEmpty ? '校园网记录' : type;
  }

  String _fmtTime(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  // ---------- GUID 配置对话框 ----------

  Future<void> _showGuidDialog() async {
    if (!mounted) return;
    final box = await ref.read(platformGuidBoxProvider.future);
    if (!mounted) return;
    final existing = box.get('guid') ?? '';
    final controller = TextEditingController(text: existing);
    final scheme = Theme.of(context).colorScheme;

    final action = await showDialog<_GuidAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('实时数据源配置'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '填写微信智慧江财平台的用户标识（GUID），即换取实时接口所需的访问凭证。'
                '它与校历页共用同一配置，填写一次两处均生效。',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: false,
                decoration: const InputDecoration(
                  labelText: '平台 GUID',
                  hintText: '例如 00000000-0000-4000-8000-000000000000',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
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
        actions: [
          if (existing.isNotEmpty)
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(const _GuidActionClear()),
              child: const Text('清除'),
            ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(const _GuidActionCancel()),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(_GuidActionSave(controller.text.trim())),
            child: const Text('保存'),
          ),
        ],
      ),
    );

    if (!mounted || action == null || action is _GuidActionCancel) return;
    try {
      final saved = await savePlatformGuid(
        box,
        action is _GuidActionSave ? action.guid : null,
      );
      if (!mounted) return;
      if (!saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(platformGuidInvalidText)),
        );
        return;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorText(e))),
        );
      }
      return;
    }
    ref.invalidate(platformGuidProvider);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action is _GuidActionClear
                ? '已清除平台标识，将使用门户概览源'
                : action is _GuidActionSave && action.guid.isNotEmpty
                ? '已保存平台标识，正在刷新实时数据'
                : '已清除平台标识',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  // ---------- 通用小块 ----------

  Widget _sectionTitle(BuildContext context, String text) =>
      appSectionTitle(context, text: text);

  Widget _whiteCard(
    BuildContext context, {
    required Widget child,
    Color? color,
    ShapeBorder? shape,
  }) {
    return Material(
      color: color ?? Theme.of(context).cardTheme.color,
      // 与 `appCardShape` 逐值同源（圆角 12 + hairline），走共享口径才带右上角纹理（§54）。
      borderOnForeground: false,
      shape: shape ?? appCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

}

// ---------- GUID 对话框动作 ----------

sealed class _GuidAction {
  const _GuidAction();
}

class _GuidActionCancel extends _GuidAction {
  const _GuidActionCancel();
}

class _GuidActionSave extends _GuidAction {
  final String guid;
  const _GuidActionSave(this.guid);
}

class _GuidActionClear extends _GuidAction {
  const _GuidActionClear();
}
