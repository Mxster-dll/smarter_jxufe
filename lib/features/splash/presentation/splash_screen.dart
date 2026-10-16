import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/core/storage/hive_initializer.dart';
import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/features/auth/data/auth_exception.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_repository_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/auth_repository_for_account_provider.dart';
import 'package:smarter_jxufe/features/auth/presentation/login_screen.dart';
import 'package:smarter_jxufe/features/home/presentation/home_screen.dart';
import 'package:smarter_jxufe/features/ims/student_info/presentation/account_screen.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/qr_login/presentation/qr_login_viewmodel.dart';
import 'package:smarter_jxufe/core/navigation/navigator_key.dart';
import 'package:smarter_jxufe/features/auth/data/mfa_relogin_service.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_prefs.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/features/splash/presentation/splash_flow_light_stage.dart';

/// 开屏页那一层背景（**唯一出处**：三个状态的落地在这里，守卫按它断言）。
///
/// 口径（用户 2026-10-11 拍板，纯逻辑见 [splashBackgroundPlan]）：
/// **单独设了开屏图 → 用开屏图；开屏留空 → 跟随应用背景；两张都没设 → 回落现有图书馆插画。**
///
/// ⚠ 「跟随应用背景」那一档这一页**自己不画**：那张图已经由全局背景层
/// （`AppBackgroundLayer`，挂在 `MaterialApp.builder` 上）画在页面**底下**了，
/// 这里再画一次会把 85% 的遮罩叠成两遍（合成 ≈ 0.98，图几乎全糊）。
/// 「都没设」那一档同理（返回一个全透明的背景层 = 页面上只剩插画，与改造前逐像素一致）。
///
/// ⚠ 返回值**恒是同一个 `Stack`**（`AppBackgroundArea`），不许在"画 / 不画"之间换组件类型
/// —— 换了会把本页 `State` 重新挂载，`initState` 里那趟自动登录会再跑一遍（§44.4 ② 的教训）。
Widget splashBackgroundArea({
  required BackgroundPrefs prefs,
  required Brightness brightness,
  required Widget child,
}) {
  final plan = splashBackgroundPlan(prefs);
  return AppBackgroundArea(
    imagePath: plan.drawsOwnLayer ? plan.imagePath : null,
    overlayAlpha: prefs.overlayAlphaFor(brightness),
    child: child,
  );
}

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();

    _checkAuth();
  }

  Future<void> _checkAuth() async {
    await HiveInitializer.init();

    await Future.delayed(const Duration(milliseconds: 500));

    try {
      // 读取本地存储的账号
      final accountRepo = await ref.read(accountRepositoryProvider.future);
      final accountResult = accountRepo.getCurrentAccount();
      final account = accountResult.fold((_) => null, (a) => a);

      if (account == null) {
        _goToLogin();
        return;
      }

      // 有本地账号 → 取**该账号**的统一登录仓库（TGC / 凭据都按账号存放）
      final authRepo = await ref.read(
        authRepositoryForAccountProvider(account.cardNumber).future,
      );
      authRepo.cacheCredentials(account.cardNumber, account.password);

      // 注入 MFA 回调，供后续自动重登时使用。
      // 使用全局 navigatorKey 获取当前 context，避免原 widget 销毁后 context 失效。
      final qrVm = ref.read(qrLoginViewModelProvider.notifier);
      final isDesktop =
          defaultTargetPlatform != TargetPlatform.iOS &&
          defaultTargetPlatform != TargetPlatform.android;
      final mfaHandler = (String mfaState) async {
        final ctx = navigatorKey.currentContext;
        if (ctx == null) throw AuthException('无法获取当前页面上下文');
        final result = await qrVm.unifiedMfaVerify(
          ctx,
          account.cardNumber,
          account.password,
          mfaState,
          startInQrMode: isDesktop,
          displayName: account.displayName,
        );
        if (!result.authorized) throw AuthException('用户取消 MFA 验证');
        // 把「信任此设备」带回 AuthRepository → 自动重登时继续登记到 CAS。
        return result.trustDevice;
      };
      authRepo.onMfaRequired = mfaHandler;
      mfaReloginService.setHandler(mfaHandler);

      // 免登录闸门：该账号磁盘上的 TGC 在 CAS 侧仍有效 → 直接进首页，
      // 不再走 MFA / 密码（「统一登录也按账号持久化」）。
      if (await authRepo.isTgcAlive()) {
        await _enterHome(account.cardNumber);
        return;
      }

      // TGC 已失效 → 用保存的凭据静默重登（必要时才弹 MFA）。
      // 第〇步：预请求 CAS 登录页面
      final prepareResult = await authRepo.prepareLogin();
      if (prepareResult.isLeft()) {
        final msg = prepareResult.fold((f) => f.message ?? '未知错误', (_) => '');
        _showErrorThenLogin(msg);
        return;
      }

      // 第一步：检测 MFA
      final mfaResult = await authRepo.detectMfa(
        account.cardNumber,
        account.password,
      );

      final mfaState = mfaResult.fold((failure) {
        _showErrorThenLogin('${failure.message}');
        return null;
      }, (result) => result);
      if (mfaState == null) {
        // detectMfa 失败 → 显示错误后跳转登录页
        return;
      }

      // 需要 MFA → 扫码/短信可切换
      String? trustAgent;
      if (mfaState.needMfa) {
        if (!mounted) return;
        final qrViewModel = ref.read(qrLoginViewModelProvider.notifier);
        final isDesktop =
            Theme.of(context).platform != TargetPlatform.iOS &&
            Theme.of(context).platform != TargetPlatform.android;
        final result = await qrViewModel.unifiedMfaVerify(
          context,
          account.cardNumber,
          account.password,
          mfaState.mfaState,
          startInQrMode: isDesktop,
          displayName: account.displayName,
        );
        // 用户取消 → 回退到账户管理页（此时尚无账户登录，无需清状态）
        if (!result.authorized) {
          if (mounted) {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const AccountScreen()),
              (_) => false,
            );
          }
          return;
        }
        trustAgent = result.trustDevice ? 'true' : '';
        // 记住用户本次选择（勾选=长信任；取消勾选=清掉旧信任）。
        await authRepo.rememberTrustDevice(
          account.cardNumber,
          result.trustDevice,
        );
      }

      // 第二步：直接登录（无需 MFA）
      final loginResult = await authRepo.login(
        account.cardNumber,
        account.password,
        mfaState.mfaState,
        trustAgent: trustAgent ?? '',
      );

      loginResult.fold(
        (failure) => _goToLogin(),
        (_) => _enterHome(account.cardNumber),
      );
    } catch (e) {
      _goToLogin();
    }
  }

  /// 进入首页：标记当前账号 → 刷新学籍并更新显示名 → 跳转宫格页。
  ///
  /// 「TGC 免登录」与「完整登录」两条路径共用（差别只在前面怎么拿到会话）。
  Future<void> _enterHome(String cardNumber) async {
    // 标记为已登录账户 → 全局 IMS 会话（imsSessionProvider）随之切到本账号。
    ref.read(currentAccountProvider.notifier).state = cardNumber;
    // 刷新学生信息并更新账户显示名称
    final studentInfoRepo = await ref.read(
      studentInfoRepositoryProvider.future,
    );
    final accountRepo = await ref.read(accountRepositoryProvider.future);
    final infoResult = await studentInfoRepo.getStudentInfo(forceRefresh: true);
    infoResult.fold(
      (_) => null,
      (info) => accountRepo.updateDisplayName(cardNumber, info.name),
    );
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
        (_) => false,
      );
    }
  }

  void _showErrorThenLogin(String message) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('自动登录失败'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _goToLogin();
            },
            child: const Text('前往登录'),
          ),
        ],
      ),
    );
  }

  void _goToLogin() {
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // 开屏主视觉（蛟桥图书馆插画 + 流动光效）：见 `SplashFlowLightStage`。
    //
    // 用户 2026-10-08 定稿：**只留这一件**。此前的「主体建筑线条稿逐层生长」
    // 与页面底部那条来回滑动的细进度条一并撤掉 —— 光在图上流动本身就在说
    // 「正在加载」，再加一根进度条是两套加载语言打架（同 §3「三态组件」的
    // 口径：转圈已经在说这件事，就别再叠一句话）。
    //
    // ── 开屏背景（2026-10-11，用户 ⑥ 拍板）────────────────────────────────
    // 三个状态（单独设 / 跟随应用 / 都没设）的落地全在 [splashBackgroundArea] 里，
    // 守卫见 `test/splash_background_test.dart`。
    final background = ref.watch(appBackgroundStoreProvider);
    return Scaffold(
      body: splashBackgroundArea(
        prefs: background.prefs,
        brightness: Theme.of(context).brightness,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => Align(
              alignment: Alignment.center,
              child: SplashFlowLightStage(
                imageWidth: SplashFlowLightStage.responsiveWidth(
                  constraints.maxWidth,
                  availableHeight: constraints.maxHeight,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
