import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/core/window/window_size_keeper.dart';
import 'package:smarter_jxufe/core/window/window_chrome.dart'
    show controlDesktopWindow, resizeDesktopWindow;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:path_provider/path_provider.dart';

import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_runtime.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_sync.dart';
import 'package:smarter_jxufe/features/alerts/data/providers/alerts_providers.dart';
import 'package:smarter_jxufe/features/alerts/domain/desktop_alert_check_receipt.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_actions.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_controller.dart';
import 'package:smarter_jxufe/core/navigation/navigator_key.dart';
import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/core/navigation/route_history.dart';
import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/core/navigation/window_navigation.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/storage/hive_initializer.dart';
import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/bottom_nav_host.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/design/window_title_bar.dart';
import 'package:smarter_jxufe/features/ai/presentation/ai_chat_screen.dart';
import 'package:smarter_jxufe/features/ai/presentation/ai_floating_ball.dart';
import 'package:smarter_jxufe/features/auth/data/auth_exception.dart';
import 'package:smarter_jxufe/features/auth/data/mfa_relogin_service.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_poll_entry.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_runtime.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_sync.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_notice_push_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/desktop_chaoxing_check_receipt.dart';
import 'package:smarter_jxufe/features/comprehensive_service/presentation/comprehensive_service_home_screen.dart';
import 'package:smarter_jxufe/features/ehall/presentation/ehall_screen.dart';
import 'package:smarter_jxufe/features/home/presentation/home_screen.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';
import 'package:smarter_jxufe/features/home/presentation/overview_pane.dart';
import 'package:smarter_jxufe/features/ims/splash/presentation/ims_splash_screen.dart';
import 'package:smarter_jxufe/features/ims/student_info/presentation/student_info_screen.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/presentation/teaching_plan_screen.dart';
import 'package:smarter_jxufe/features/home_widget/data/home_widget_background.dart';
import 'package:smarter_jxufe/features/home_widget/presentation/home_widget_launcher.dart';
import 'package:smarter_jxufe/features/qr_login/presentation/qr_login_viewmodel.dart';
import 'package:smarter_jxufe/features/library_sync/data/providers/libsp_providers.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs.dart';
import 'package:smarter_jxufe/features/settings/presentation/settings_screen.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_scope.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart';
import 'package:smarter_jxufe/shared/services/notification_service.dart';

/// 桌面小组件后台刷新入口（原生 headless FlutterEngine 用命名入口点调用）。
///
/// ⚠️ 必须定义在 **root library（本文件）**：原生侧用
/// `DartEntrypoint(bundlePath, "homeWidgetBackgroundMain")` 调用，而 DartEntrypoint
/// 不指定 libraryUri 时，Flutter 只在根库里查找该函数。曾把它定义在子库
/// （`features/home_widget/data/home_widget_background.dart`）→ 引擎日志
/// `Could not resolve main entrypoint function.` / `Could not create root isolate.`
/// → 后台刷新静默失败（快照永远不更新）。这里只做转发，实现仍在子库。
@pragma('vm:entry-point')
Future<void> homeWidgetBackgroundMain() => runHomeWidgetBackground();

/// 学习通通知轮询入口（原生 headless FlutterEngine 用命名入口点调用）。
///
/// ⚠️ 与上面 `homeWidgetBackgroundMain` 同一条铁律：**命名入口点只能定义在
/// root library**（本文件），定义在子库会得到「Could not resolve main entrypoint
/// function.」→ 后台检查静默失效（用户会以为「学习通一直没新消息」）。
/// 原生侧常量见 `android/.../notice/NoticePollJobService.kt` 的 `ENTRY_POINT`，
/// 两处由 `test/chaoxing_notice_push_test.dart` 逐字钉住。这里只做转发。
@pragma('vm:entry-point')
Future<void> chaoxingNoticePollMain() => runChaoxingNoticePoll();

/// MFA 兜底处理器注册（**组装根职责**，2026-09-20 · 架构审查 ⑦）。
///
/// `MfaReloginService` 的兜底从前直接写在 auth 的数据层里 —— 那段代码要弹
/// `features/qr_login` 的 MFA 对话框，等于让 data 层 import 别家 presentation。
/// 现在数据层只留一个注册位（`setFallback`），实现放在这里：
/// 组装根本来就该知道所有模块，feature 之间因此少一条 `qr_login → auth` 的环。
///
/// ⚠ 2026-11-04：兜底签名去掉了 `BuildContext`（数据层要能跑在纯 Dart 里，CLI
/// 入口复用同一套重登逻辑）。**取上下文的责任落到组装根**——就是下面这两行。
void _installMfaFallback() {
  mfaReloginService.setFallback((account, password, mfaState) async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) throw AuthException('无法获取当前页面上下文');
    final container = ProviderScope.containerOf(ctx);
    final qrVm = container.read(qrLoginViewModelProvider.notifier);
    final result = await qrVm.unifiedMfaVerify(
      ctx,
      account,
      password,
      mfaState,
    );
    if (!result.authorized) throw AuthException('用户取消 MFA 验证');
    return result.trustDevice;
  });
}

/// 页面之间的「跳转缝」注册（**组装根职责**，2026-09-20 · 架构审查 ⑦）。
///
/// 已收口的反向导航边：`zongce → 材料库`、`student_info → 主页`、`home / ai → 设置页`、
/// `platform 选择器 → IMS / 综合服务 / 数据中台`（各自反向都还有**数据**依赖，见
/// `docs/agents/33-…md` §33.6）。业务代码只喊 id，目标页在这里登记 ——
/// 与 [_installMfaFallback] 同一套路：**组装根本来就知道所有模块**。
@visibleForTesting
void installServiceScreens() {
  final homePages = homeDesktopPages();
  // ⚠ `label` = 顶部「路由历史」里的显示名（2026-10-09 七轮加的全局前进/后退）。
  registerServiceScreen(kServiceHome, () => const HomeScreen(), label: '主页');
  // 右栏默认那一格「数据一览」：**必须也注册**（用户 2026-10-09 二十四轮）——
  // 它要不是"注册过的页面"，`home_screen` 就只能裸渲染它，那样它里面的卡片上查不到
  // `PaneScope`，点开就会整页盖住窗口。注册之后概览成为面板首路由，一切都走内嵌通道。
  registerServiceScreen(
    kServiceOverview,
    () => const HomeOverviewPane(),
    label: '数据一览',
  );
  registerServiceScreen(
    kServiceMaterials,
    homePages.remove(kServiceMaterials)!.builder,
    label: '材料库',
    allowDesktopOpen: true,
  );
  // ⚠ 用 `consumeOriginSlot`（不是写死 `slot: 'right'`）：设置页**不是只有底栏能进**，
  // 首页宫格齿轮 / 标题栏齿轮也打开同一页 —— 那几条路不该点亮右圆钮。
  // 认领式：底栏点它 → `_open` 记来源 → 本页认领 → 亮；从别处进 → 没人记 → 不亮。
  registerServiceScreen(
    kServiceSettings,
    () => const BottomNavClaim(consumeOriginSlot: true, child: SettingsScreen()),
    label: '设置',
    allowDesktopOpen: true,
  );
  // 桌面直达用稳定的分节 ID；与页面齿轮一样只给 SettingsScreen 传目标节。
  for (final section in SettingsSection.values) {
    registerServiceScreen(
      section.desktopPageId,
      () => SettingsScreen(sections: [section]),
      label: '设置 · ${section.label}',
      allowDesktopOpen: true,
    );
  }
  registerServiceScreen(kServiceIms, () => const ImsSplashScreen(),
      label: '教学信息服务', allowDesktopOpen: true);
  registerServiceScreen(
    kServiceTeachingPlan,
    () => const TeachingPlanScreen(),
    label: '教学计划',
    allowDesktopOpen: true,
  );
  registerServiceScreen(
    kServiceComprehensive,
    () => const ComprehensiveServiceHomeScreen(),
    label: '综合管理服务平台',
    allowDesktopOpen: true,
  );
  registerServiceScreen(
    kServiceDataCenter,
    homePages.remove(kServiceDataCenter)!.builder,
    label: '数据中台',
    allowDesktopOpen: true,
  );
  // ⚠ 2026-10-11 起侧栏底部**不再有**「我的」那行（用户：「把"我的"移入设置页顶部置顶
  // 卡片」）—— 它现在的入口是**设置页顶部那张置顶卡**（点击 `dashboardPush` 到这里）。
  // 仍然不特判：页面自己走 `paneAppBar`，内嵌首路由时整条导航栏自动不画（见 §19）。
  registerServiceScreen(kServiceStudentInfo, () => const StudentInfoScreen(),
      label: '我的', allowDesktopOpen: true);
  // 侧栏底部固定区的「AI 助手」（2026-10-11）：从**顶部固定项**移到底部，
  // 且**在右栏内嵌打开** —— 和「设置」同一条通道，所以这里注册它即可。
  registerServiceScreen(
    kServiceAi,
    homePages.remove(kServiceAi)!.builder,
    label: 'AI助手',
    allowDesktopOpen: true,
  );
  // 移动端底部导航栏的两格（2026-10-11）：成绩与智慧江财。
  // ⚠ 成绩走 IMS 宿主（`ImsSplashScreen(initialTab: grade)`）而不是裸 `GradesScreen`：
  // 教务会话要先换票、失败还要有出路，宿主页已经在做这件事（§12）。
  registerServiceScreen(
    kServiceGrades,
    homePages.remove(kServiceGrades)!.builder,
    label: '成绩',
    allowDesktopOpen: true,
  );
  registerServiceScreen(
    kServiceEhall,
    () => const EhallScreen(),
    label: '智慧江财',
  );
  for (final page in homePages.entries) {
    registerServiceScreen(
      page.key,
      page.value.builder,
      label: page.value.label,
      allowDesktopOpen: true,
    );
  }
}

/// 移动端底部导航栏里**不属于跳转缝**的那几格（用户 2026-10-11：左圆钮默认 AI 功能）。
///
/// AI 助手不在服务目录的服务页集合里（它是「能查所有服务」的对话页，没有自己的
/// 注册 id），所以走 [registerBottomNavAction]。底栏那边未注册就**根本不画这一格**
/// （见 `bottom_nav_host.dart` 的 `_resolveOne`）。
void _installBottomNav() {
  registerBottomNavAction(kBottomNavAi, () {
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    navigator.push(
      MaterialPageRoute<void>(
        // ⚠ **必须传 slot**（2026-10-11 实测 · 用户报「左右圆没有正常变色」）：
        // 圆钮的高亮靠「打开的那一页声明槽位」，而 AI 页原来一个声明都没有 →
        // 它的路由上永远是空的 → `activeSlot` 恒 null → **左圆钮永远不亮**。
        // `BottomNavHost._open` 已经先把来源槽位记进 controller 了，
        // 这里只要让页面**认领**它（页面内部会 `BottomNavClaim(slot: …)`）。
        builder: (_) => const AiChatScreen(slot: 'left'),
      ),
    );
  });
}

/// 主题（浅色 / 深色 / 卡片语言 / 转场 / 字体）唯一出处 = `lib/design/app_theme.dart`。
/// 底色阶梯的取值与口径见 `lib/design/app_ladder.dart`。
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 数据层的日志出口接到 `debugPrint`（行为与改造前逐字一致）。
  // 数据层已不再 import flutter —— 不接这一句的话，那些诊断会走 `appLog` 的
  // stderr 兜底（GUI 下不可见）。CLI 入口（`bin/sjxufe.dart`）**刻意不接**，
  // 让诊断留在 stderr、stdout 只留 JSON。
  appLogHandler = debugPrint;

  // pdfrx（pdfium）初始化:必须显式调用，否则首次打开文档会抛
  // `Bad state: Pdfrx getCacheDirectory is not set.`（它负责设置
  // Pdfrx.loadAsset 与 Pdfrx.getCacheDirectory，见 pdfrx_flutter.dart）。
  // 幂等，阅读器内部也会再兜一次。
  unawaited(pdfrxFlutterInitialize());

  // 全局捕获未处理异常，打印完整信息和堆栈
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('══╡ FlutterError ╞══════════════════════════════');
    debugPrint('Exception: ${details.exception}');
    debugPrint('Stack:\n${details.stack}');
    // ⚠ 布局溢出这类错误的**真凶在「The relevant error-causing widget was…」那一段**，
    // 而 `details.context` 对布局溢出**只有一句「during layout」**（实测 2026-10-11：
    // 补了 `context` 之后日志仍然指不到行，还在为「overflowed by 21 pixels」猜是哪一页）。
    // 真正带 `file:line` 的那串在 `informationCollector` 里（以及 `library` 指库），
    // 所以要**自己遍历**打出来 —— 这才是「一眼看出哪一行」的那一条。
    debugPrint('Context:\n${details.context}');
    if (details.library != null) debugPrint('Library: ${details.library}');
    final collector = details.informationCollector;
    if (collector != null) {
      final lines = <String>[];
      for (final node in collector()) {
        lines.add(node.toStringDeep().trimRight());
      }
      if (lines.isNotEmpty) debugPrint('真凶（informationCollector）:\n${lines.join('\n')}');
    }
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('══╡ PlatformDispatcher Error ╞═════════════════');
    debugPrint('$error');
    debugPrint('$stack');
    return true;
  };

  NotificationService.instance.init().catchError((_) {});

  // 桌面小组件：注册「点小组件唤起 App」的回调（冷启动的待处理路由由首页消费）。
  HomeWidgetLauncher.install();

  // 系统托盘（Windows）：点**气泡**→ 原生已把窗口拉到前台，这里只负责按路由跳页
  // （与小组件共用同一张路由表；`chaoxing` 这条就是学习通主页）。
  // ⚠ 点**托盘图标本身**不再触发任何 Dart 动作 —— 窗口由原生拉起来（2026-11-07）。
  DesktopTrayBridge.installBalloonClickHandler(HomeWidgetLauncher.openRoute);

  _installMfaFallback();
  installServiceScreens();
  _installBottomNav();

  // ── 外观偏好预热（深色模式适配，2026-09-16）──────────────────────────────
  // 必须在 `runApp` **之前**把用户选定的 ThemeMode 读出来，否则首帧会先按
  // 「跟随系统」画一次再跳到用户选择，深色用户会看到一次白闪。
  // 本地存储和外观预热失败退回默认外观，绝不等待网络认证再画主页。
  //
  // 窗口标题栏的两项偏好（三键风格 / 左右互换）同样要预热：标题栏是第一帧就画的
  // chrome，异步读盘会让它先按 Windows 风格 + 右侧三键画一次再跳一下。
  // 底部导航栏的配置（哪几格 / 两颗圆钮放什么）也一样：底栏在第一帧就画。
  // 自定义背景（2026-10-11）同理：铺了背景的用户，第二帧才读到路径就会先闪一帧纯色。
  final themeModeStore = ThemeModeStore();
  final windowBarStore = WindowBarPrefsStore(
    applyCloseToTray: (enabled) =>
        DesktopTrayBridge.setCloseToTray(enabled: enabled),
  );
  final bottomNavStore = BottomNavPrefsStore();
  final backgroundStore = AppBackgroundStore();
  final libspSessionObserver = LibspSessionObserver();
  try {
    final dataDir = await HiveInitializer.init();
    // 应用内核（GUI 与 CLI 共用的唯一装配处，2026-11-04）：
    // Hive 已由 HiveInitializer 初始化过 → `initHive: false`（不重复 init）。
    // 这一步让数据层 provider 能直接 `AppKernel.instance.xxxRepository()`
    // 取仓库，与 `bin/sjxufe.dart` 走**同一个装配**；失败不致命（内核会按需懒创建）。
    final kernel = await AppKernel.open(dataDir: dataDir, initHive: false);
    unawaited(kernel.prepareAccountAvatars(getApplicationSupportDirectory));
    unawaited(kernel.prepareScoreEstimateMemoImages(getApplicationSupportDirectory));
    await themeModeStore.ensureLoaded();
    await windowBarStore.ensureLoaded();
    await bottomNavStore.ensureLoaded();
    await backgroundStore.ensureLoaded();
    // Optional Windows IPC: the GUI's live kernel writes its own Hive boxes.
    // Do not wait on discovery I/O before painting the home screen.
    unawaited(
      DesktopThemeHost.start(
        kernel,
        applyCloseToTray: windowBarStore.syncCloseToTray,
        checkAlerts: _checkDesktopAlerts,
        checkNoticePush: _checkDesktopNoticePush,
        syncNotificationSettings: (_, {required alerts}) async {
          final context = navigatorKey.currentContext;
          if (context == null || !context.mounted) return false;
          try {
            final container = ProviderScope.containerOf(context, listen: false);
            return alerts
                ? await container.read(alertsSyncProvider).syncNow()
                : await container.read(chaoxingNoticePushSyncProvider).syncNow();
          } on StateError {
            return false;
          }
        },
        librarySyncSnapshot: libspSessionObserver.snapshot,
        controlWindow: controlDesktopWindow,
        resizeWindow: resizeDesktopWindow,
        windowHistory: (action, id) {
          final context = navigatorKey.currentContext;
          if (context == null) return null;
          return ProviderScope.containerOf(context)
              .read(windowNavigationProvider).dispatch(action, id);
        },
        requestWindowClose: (action, response) => DesktopTrayBridge.requestWindowClose(
          responsePath: response,
          quit: action == DesktopWindowCloseAction.quit,
        ),
        testPresenters: {
          DesktopTestNotification.alerts: AlertsDesktopRuntime.presentTestOnWindows,
          DesktopTestNotification.noticePush:
              ChaoxingNoticePushDesktopRuntime.presentTestOnWindows,
        },
      ),
    );
  } catch (_) {}

  // 系统托盘（Windows）：把「点 ✕ 收进托盘还是直接退出」的选择推给原生。
  // 原生默认也是收进托盘，所以这条失败不影响默认行为；放在 `runApp` 之前是为了
  // 让窗口一出现就带着正确的关闭语义（用户可能第一件事就是点 ✕）。
  unawaited(
    windowBarStore.syncCloseToTray(windowBarStore.closeToTray),
  );

  runApp(
    ProviderScope(
      observers: [libspSessionObserver],
      overrides: [
        themeModeStoreProvider.overrideWith((ref) => themeModeStore),
        windowBarPrefsProvider.overrideWith((ref) => windowBarStore),
        bottomNavPrefsProvider.overrideWith((ref) => bottomNavStore),
        appBackgroundStoreProvider.overrideWith((ref) => backgroundStore),
      ],
      // `WindowSizeKeeper`：记住上次的窗口大小（用户 2026-10-10）。它挂在根上是为了
      // 收 `didChangeMetrics`（窗口尺寸一变就落盘），`restore()` 则在首帧之后把上次
      // 的尺寸交给原生 —— 两件事都不影响首帧渲染，失败一律静默降级。
      child: const WindowSizeKeeper(child: SmarterJxUFE()),
    ),
  );

  // 首帧之后再把上次的窗口大小交给原生 —— 太早（引擎还没建好窗口）原生会拒绝，
  // 太晚用户会先看到默认尺寸再「跳」一下。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(WindowSizeKeeper.restore());
  });
}

Future<DesktopChaoxingCheckReceipt?> _checkDesktopNoticePush() async {
  final context = navigatorKey.currentContext;
  if (context == null) return null;
  final container = ProviderScope.containerOf(context);
  final runtime = container.read(chaoxingNoticePushRuntimeProvider);
  if (runtime is! ChaoxingNoticePushDesktopRuntime) return null;
  final receipt = await runtime.checkAndSend();
  if (receipt.ledgerRecorded && context.mounted) {
    container.invalidate(chaoxingNoticePushStateProvider);
  }
  return receipt;
}

Future<DesktopAlertCheckReceipt?> _checkDesktopAlerts() async {
  final context = navigatorKey.currentContext;
  if (context == null) return null;
  final container = ProviderScope.containerOf(context);
  final runtime = container.read(alertsRuntimeProvider);
  if (runtime is! AlertsDesktopRuntime) return null;
  final account = container.read(currentAccountProvider);
  if (account.isNotEmpty) {
    await container.read(alertPrefsStoreProvider).ensureLoaded();
  }
  if (!context.mounted) return null;
  if (container.read(currentAccountProvider) != account) {
    return const DesktopAlertCheckReceipt(
      status: DesktopAlertCheckStatus.accountChanged,
    );
  }
  final receipt = await runtime.checkWithReceipt(force: true);
  if (receipt.ledgerRecorded && context.mounted) {
    container.invalidate(alertsStateProvider);
  }
  return receipt;
}

/// 顶部「路由历史」的接线（**组装根职责**，2026-10-09 · 用户要求「全局记录前进/后退」）。
///
/// 两件事：
/// 1. 把 `navigatorKey.currentState` 交给跳转缝 —— 历史回放（`restore()`）手里没有
///    `BuildContext`，只能靠它开页面；
/// 2. 把「记一笔」的动作注入缝：缝里三个跳转动作都会喊它，这里翻译成账本上的一条
///    （`restore` 走无 context 的 `openServiceScreenById`，没注册的记成不可回退）。
void _installRouteHistory(WidgetRef ref) {
  final history = ref.read(routeHistoryProvider);
  // ⚠⚠ **必须 post-frame**（2026-10-11 实测 · 用户报的「底栏按不动」的根因）：
  // 在 `build` 里读 `navigatorKey.currentState` 时 Navigator **还没建**（首次 build）→
  // 拿到 null 注进缝里 → `openServiceScreenById` 长期静默 false。
  // 页面自己 push 的入口看不见（走 `Navigator.of(context)`），**只有跳转缝这条路会中招**
  // —— 底栏正是只走缝，于是「点了完全没反应」。真机探针实测：
  // `[缝] open(grades): 有构造器=true 有Navigator=false`。
  // 兜底另有一道（`service_nav._resolveNavigator` 会回读全局 key），这里是**正解**。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    attachServiceNavigator(navigatorKey.currentState);
  });
  serviceNavHistoryRecorder = (id, label, canRestore) {
    history.record(
      RouteHistoryEntry(
        label: label,
        key: 'service:$id',
        restore: canRestore ? () => openServiceScreenById(id) : null,
      ),
    );
  };
}

/// 移动端底部导航栏的路由观察者接入见 `BottomNavRouteObserver.forRoot`
/// （`core/navigation/bottom_nav_controller.dart`）：底栏在 Navigator **之上**、
/// 拿不到「现在在哪一页」，高亮靠页面自己声明 + 那里喂的进栈 / 出栈事件。
class SmarterJxUFE extends ConsumerWidget {
  const SmarterJxUFE({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 用户选定的外观模式（跟随系统 / 浅色 / 深色），存在 Hive，已在 main() 预热。
    final themeStore = ref.watch(themeModeStoreProvider);
    final themeMode = themeStore.mode;
    // 主题强调色（2026-10-11 · 用户 ⑥：只给五档预设）：派生仍走
    // `ColorScheme.fromSeed`，只是换了种子 + 覆写 primary —— **语义色一个都不动**。
    // 默认档（校红）走的是 `appLightTheme` / `appDarkTheme` 这两个常量，逐值不变。
    final accent = themeStore.accent;
    // 自定义背景（2026-10-11 · 用户 ⑥）。**铺了图才**给主题套透明页面底补丁：
    // `Scaffold` 否则会用自己的不透明底色把背景层整个盖住；没铺图时一个字段都不改，
    // 与改造前逐像素一致（守卫见 `test/app_background_test.dart`）。
    final background = ref.watch(appBackgroundStoreProvider);
    final overlayAlpha = background.overlayAlphaFor(
      Theme.of(context).brightness,
    );
    final lightTheme = appLightThemeOf(accent);
    final darkTheme = appDarkThemeOf(accent);
    // 顶部「路由历史」的两个动作（前进 / 后退）：组装根把缝和账本接起来 ——
    // 缝只喊钩子（core 里不互相 import），回放走无 context 的 `openServiceScreenById`。
    _installRouteHistory(ref);
    return MaterialApp(
      navigatorKey: navigatorKey,
      // 「从子页面返回即刷新」的路由观察者（见 lib/core/navigation/page_auto_refresh.dart）。
      // 第二个是移动端底部导航栏的高亮记账（页面声明 → 底栏按路由栈取最上面那条）。
      navigatorObservers: [
        appRouteObserver,
        BottomNavRouteObserver.forRoot(ref),
      ],
      debugShowCheckedModeBanner: false,
      title: '智慧er江财',
      // 浅色 = 改动前逐值不变；深色 = A 中性深灰 + 亮红（用户 2026-09-16 拍板）。
      // 用户换过主题色（2026-10-11）时按所选档位派生，默认档仍是上面那两个常量。
      theme: background.hasAppImage
          ? appThemeWithTransparentScaffold(lightTheme)
          : lightTheme,
      darkTheme: background.hasAppImage
          ? appThemeWithTransparentScaffold(darkTheme)
          : darkTheme,
      themeMode: themeMode,
      // AI 助手的全局悬浮球：必须挂在 builder 上（浮在 Navigator 之上，
      // 页面切换不会把它一起销毁）。开关在「设置 → AI 助手」。
      //
      // 自绘窗口标题栏（隐藏系统标题栏后由应用自己画三键 / 拖动 / 贴靠）也挂在这里：
      // 它必须在 Navigator **之上** —— 任何页面、任何弹层下都要能关窗口。
      // 非 Windows 平台 `AppWindowChrome` 原样透传 child（系统标题栏还在）。
      //
      // `BottomNavHost` 同理（2026-10-11 移动端底部导航栏）：窄屏时把悬浮胶囊叠在
      // **所有页面之上**，并把 controller 经 `BottomNavScope` 递给页面（高亮靠声明）。
      //
      // `AppBackgroundLayer`（2026-10-11 全应用背景图）挂在 `AppWindowChrome` 的
      // **内容区**里，不是最外层 —— 顶部那条自绘标题栏是它的**兄弟**，所以背景图
      // 铺不到标题栏上（§43 的几何上报与"顶栏与侧栏视觉连续"都不受影响）。
      // `AppBackgroundLayer`（2026-10-11 全应用背景图）**罩在 `AppWindowChrome` 外面**
      // —— 背景在下、chrome（标题栏 + 页面）在上。
      //
      // ⚠⚠ **不许把它塞进 `AppWindowChrome` 的 `child` 里**（2026-10-11 实测踩过，
      // 用户报的「选了背景图没生效」「换图后仍显示原图」都是这一条）：
      // `AppWindowChrome` 用 `Overlay(initialEntries: …)` 起标题栏，而 **`Overlay` 只在
      // `initState` 里 `insertAll(initialEntries)`，`_OverlayState` 没有 `didUpdateWidget`**
      // —— 重建时传进去的新 entry（捧着新的 `child`）会被**整个忽略**。
      // 于是凡是靠**构造参数**变化的东西（`imagePath` / `overlayAlpha` / `blur`）都被冻在
      // 首帧：Store 明明已经写进新图（盘上都有），画出来的还是启动时那一张。
      // 主题切换之所以照旧生效，是因为 `AnimatedTheme` 是 **InheritedWidget**（走另一条路），
      // 与"塞在 child 里"无关 —— 别拿它当反例。
      //
      // 移到外面之后：标题栏那 40px 仍由它自己的**不透明底色**盖住（几何上报 §43 不受影响），
      // 背景层则每次 `MaterialApp` 重建都拿到新参数。守卫 = `test/app_background_test.dart`
      // 「★ 换图 / 调遮罩 / 调模糊都要立刻反映到画面上」与「★ 标题栏那 40px 不露背景」。
      builder: (context, child) => AppBackgroundLayer(
        imagePath: background.appImagePath,
        overlayAlpha: overlayAlpha,
        // 背景图自身的毛玻璃（用户 2026-10-11 追加；0 = 关）。
        blur: background.blur,
        child: AppWindowChrome(
          child: BottomNavHost(
            child: AiFloatingBallHost(child: child ?? const SizedBox.shrink()),
          ),
        ),
      ),
      home: const HomeStartupScope(child: HomeScreen()),
    );
  }
}


