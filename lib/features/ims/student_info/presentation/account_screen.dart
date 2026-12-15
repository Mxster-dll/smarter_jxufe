import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:smarter_jxufe/core/platform/app_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/auth/data/auth_repository.dart';
import 'package:smarter_jxufe/features/auth/data/providers/auth_repository_for_account_provider.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/auth/presentation/login_screen.dart';
import 'package:smarter_jxufe/features/ims/data/ims_exception.dart';
import 'package:smarter_jxufe/features/qr_login/presentation/qr_login_viewmodel.dart';
import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/core/navigation/navigator_key.dart';
import 'package:smarter_jxufe/features/auth/data/mfa_relogin_service.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 账户管理页面 —— 多账户卡片 + 添加账户。
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  /// 当前正在登录的账户卡号，非空时对应按钮显示加载状态。
  String? _loggingInCardNumber;

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(_accountsProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('账户'),
        centerTitle: true,
      ),
      body: accountsAsync.when(
        loading: () => const AppLoadingState(),
        error: (e, _) => AppErrorState(
          error: e,
          onRetry: () => ref.invalidate(_accountsProvider),
        ),
        data: (accounts) {
          return Column(
            children: [
              Expanded(
                child: accounts.isEmpty
                    ? const AppEmptyState(message: '暂无账户')
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          for (final account in accounts)
                            _buildAccountCard(context, account),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              const LoginScreen(showBackButton: true),
                        ),
                      );
                      if (mounted) ref.invalidate(_accountsProvider);
                    },
                    icon: const Icon(Icons.person_add),
                    label: const Text('添加账户'),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _avatarContent(BuildContext context, String? initial) {
    if (initial != null) {
      return Text(
        initial,
        style: TextStyle(
          fontSize: 20,
          color: AppColors.onErrorFill(context),
        ),
      );
    }
    return Icon(
      Icons.person,
      size: 24,
      color: AppColors.onErrorFill(context),
    );
  }

  Widget _buildAccountCard(
    BuildContext context,
    SavedAccountCard account,
  ) {
    final isCurrent = account.isCurrent;
    final isLoading = _loggingInCardNumber == account.cardNumber;
    return AppCard(
      elevation: isCurrent ? 3 : 1,
      // 当前账号那张卡用 2px error 描边强调，其余透明 —— 圆角与纹理走共享口径（§54）。
      shape: appCardShape(context).copyWith(
        side: BorderSide(
          color: isCurrent
              ? Theme.of(context).colorScheme.error
              : Colors.transparent,
          width: 2,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: AppColors.errorFill(context),
              child: _avatarContent(context, account.avatarInitial),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.cardNumber,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (isCurrent)
                    Text(
                      '当前登录',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            if (account.canSignIn)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: isLoading ? 1 : 0),
                duration: const Duration(milliseconds: 300),
                builder: (context, t, child) {
                  return ElevatedButton(
                    onPressed: () => _switchAccount(account.cardNumber),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Color.lerp(
                        AppColors.errorFill(context),
                        Theme.of(context).colorScheme.primary.withAlpha(160),
                        t,
                      ),
                      foregroundColor: AppColors.onErrorFill(context),
                    ),
                    child: child,
                  );
                },
                child: SizedBox(
                  width: 32,
                  height: 18,
                  child: Center(
                    child: isLoading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.onErrorFill(context),
                            ),
                          )
                        : const Text('登录'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// ⚠ 本方法**不再收 `BuildContext` 参数**（原样是调用方把 `build` 的 context
  /// 传进来，于是方法体内的 `if (!mounted)` 在分析器眼里是「守着一个不相干的
  /// 对象」——`context` 是参数、`mounted` 是 State 的，守卫证明不了任何事）。
  /// 改用 `State.context` 后，`mounted` 就是它的**真**守卫：
  /// `use_build_context_synchronously` 的 7 条告警随之消失，行为逐字不变。
  Future<void> _switchAccount(String cardNumber) async {
    if (_loggingInCardNumber != null) return; // 已有账户在登录中
    setState(() => _loggingInCardNumber = cardNumber);
    final kernel = AppKernel.instance;
    // 展示层不持有口令；只有 MFA 交互才按精确卡号读取该账号。
    Future<Account> readMfaAccount() async {
      final saved = await kernel.savedAccount(cardNumber);
      if (saved == null) {
        throw AuthLoginException(AuthLoginProblem.accountNotFound);
      }
      return saved;
    }
    try {
      // 取**该账号**的统一登录仓库（TGC / 凭据都按账号存放）
      final authRepo = await ref.read(
        authRepositoryForAccountProvider(cardNumber).future,
      );
      if (!mounted) return;

      // 注入 MFA 回调，供后续自动重登时使用。
      // 使用全局 navigatorKey 获取当前 context，避免原 widget 销毁后 context 失效。
      final qrVm = ref.read(qrLoginViewModelProvider.notifier);
      final isDesktop =
          !isMobileAppPlatform(defaultTargetPlatform.name);
      // 用**函数声明**而不是 `final f = (…) async {…}`（lint：声明比变量赋值更清楚，
      // 也免得一个 264 行闭包被当成值传来传去）。类型同 `AuthMfaHandler`。
      Future<bool> mfaHandler(String mfaState) async {
        final account = await readMfaAccount();
        final ctx = navigatorKey.currentContext;
        if (ctx == null || !ctx.mounted) {
          throw ImsApiException('无法获取当前页面上下文');
        }
        final result = await qrVm.unifiedMfaVerify(
          ctx,
          account.cardNumber,
          account.password,
          mfaState,
          startInQrMode: isDesktop,
          displayName: account.displayName,
          barrierDismissible: true,
        );
        if (!result.authorized) throw ImsApiException('用户取消 MFA 验证');
        // 把「信任此设备」带回 AuthRepository → 自动重登时继续登记到 CAS。
        return result.trustDevice;
      }
      await kernel.switchSavedAccount(
        cardNumber,
        checkActive: () {
          if (!mounted) throw AuthLoginException(AuthLoginProblem.cancelled);
        },
        verifyMfa: (state) async {
          if (!mounted) return null;
          final account = await readMfaAccount();
          if (!mounted) return null;
          final result = await qrVm.unifiedMfaVerify(
            context,
            account.cardNumber,
            account.password,
            state,
            startInQrMode: !isMobileAppPlatform(Theme.of(context).platform.name),
            showSwitchAccount: false,
            displayName: account.displayName,
            barrierDismissible: true,
          );
          return result.authorized ? result.trustDevice : null;
        },
      );
      authRepo.onMfaRequired = mfaHandler;
      mfaReloginService.setHandler(mfaHandler);
      if (!mounted) return;
      await _completeSwitch(cardNumber);
    } on AuthLoginException catch (e) {
      if (e.problem != AuthLoginProblem.cancelled) _showError(e.message);
    } catch (e) {
      _showError(friendlyErrorText(e));
    } finally {
      if (mounted) {
        setState(() => _loggingInCardNumber = null);
      }
    }
  }

  /// 内核已持久化当前账号；通知 GUI 切换数据源、刷新显示名并跳首页。
  ///
  /// 「TGC 免登录」与「完整登录」两条路径共用（差别只在前面怎么拿到会话）。
  ///
  /// 更新 `currentAccountProvider` → 全局 IMS 会话（`imsSessionProvider`）
  /// **销毁重建**为新账号的会话，`currentImsDioProvider` 随之切换。
  /// 这里**不再**调 `imsAuthRepo.logout()` / `studentInfoRepo.clearCache()`：
  /// 会话与个人缓存（成绩/学籍/课表/调课）都已按账号隔离存放，清掉反而会
  /// 把刚登录的新账号数据删了、也丢了切回来能直接复用的缓存。
  Future<void> _completeSwitch(String cardNumber) async {
    ref.read(currentAccountProvider.notifier).state = cardNumber;

    await AppKernel.instance.syncAccountDisplayName(
      cardNumber,
      shouldApply: () => mounted &&
          ref.read(currentAccountProvider) == cardNumber,
    );
    // 跳转到主页宫格（2026-09-20 架构审查 ⑦：走「跳转缝」而不是直接 import 首页 ——
    // 那条 `ims → home/presentation` 的边曾与 `home → ims` 的数据依赖构成双向环）。
    if (mounted) {
      resetToServiceScreen(context, kServiceHome);
    }
  }

  /// 错误提示的唯一出口：**先判 `mounted` 再用 `State.context`**（见
  /// [_switchAccount] 的注释：从前 `context` 是参数，这里的 `mounted` 证明不了
  /// 那个 context 还活着）。
  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

final _accountsProvider = FutureProvider.autoDispose<List<SavedAccountCard>>(
  (ref) async {
    final current = ref.watch(currentAccountProvider);
    final snapshot = await AppKernel.instance.readSavedAccountCards(
      activeCardNumber: current,
    );
    return snapshot.accounts;
  },
);
