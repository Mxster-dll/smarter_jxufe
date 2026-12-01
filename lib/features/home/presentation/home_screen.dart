import 'dart:async';

import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/core/navigation/route_history.dart';
import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/window_chrome/app_window_chrome.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/core/window/window_title_bar_actions.dart';
import 'package:smarter_jxufe/design/app_page_transitions.dart';
import 'package:smarter_jxufe/design/card_frame.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/settings_entry.dart';
import 'package:smarter_jxufe/features/home/data/home_edit_mode.dart';
import 'package:smarter_jxufe/features/home/data/home_grid_prefs.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/home/data/sidebar_visibility.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_gap.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/home/presentation/dashboard_panel.dart';
import 'package:smarter_jxufe/features/home/presentation/home_detail_pane.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_grid.dart';
import 'package:smarter_jxufe/features/home/presentation/overview_pane.dart';
import 'package:smarter_jxufe/features/home/presentation/home_sidebar.dart';
import 'package:smarter_jxufe/features/home_widget/presentation/home_widget_sync_scope.dart';
import 'package:smarter_jxufe/shared/widgets/account_avatar.dart';

/// 单页功能主页 —— 登录后的统一落地页。
///
/// 两种布局（用户 2026-09-15 裁定第 1 条，**切换入口只在设置页**、选择记住）：
/// - **宫格视图**（默认，手机端唯一形态）：图标磁贴铺满页面，点磁贴 push 整页；
/// - **左侧导航栏视图**（仅电脑端且宽度 ≥ [homeSidebarMinWidth]）：左侧按分组
///   列出全部服务，点击**把功能页内嵌在右侧面板**（`HomeDetailPane`，用户同日
///   第 2 条），右侧默认内容是「数据一览」概览。
///
/// 侧栏视图下**两块区域各自可以是圆角卡片**（用户 2026-10-09 二轮：「我希望 内容区
/// 一个卡片、侧栏一个卡片，然后都是在设置了可选的。可以都不显示为卡片样式」+
/// 「要阴影」）：口径 = `home_card_style.dart` 的 `HomeCardStyle`（四档，设置页可拨），
/// 形状 / 缝 / 阴影落在 `lib/design/card_frame.dart`。默认「都不显示」，与改造前一致。
///
/// 服务条目表在 `home_service_catalog.dart`（宫格与侧栏共用一份，强调色随条目走）。
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// 侧栏当前选中的服务标题；`null` = 右侧显示「数据一览」概览。
  ///
  /// 只活在页面 State 里（不进 Hive）：切走再回来仍是概览，符合「主页 = 概览」
  /// 的直觉；窄窗口 / 宫格视图下这个字段被忽略。
  String? _selectedService;

  /// 侧栏底部固定区选中的那一行（设置 / 我的）；与 [_selectedService] **互斥**。
  ///
  /// 2026-10-09 五轮（用户原话：「我们目前『侧边栏』模式下，设置和我的页都不是在
  /// 右侧内容区显示，而是进入一个子页面，我希望与其他功能页统一」）：这两行不再
  /// `push` 子页面，而是和目录条目一样**在右侧内容区**显示（走同一个
  /// `HomeDetailPane` 内嵌通道）。宫格视图下这两个入口仍走整页跳转（那里没有右栏）。
  HomeSidebarFooter? _selectedFooter;

  /// 侧栏是否收起（用户 2026-10-09 七轮：「我希望侧边栏可收起」）。
  ///
  /// 与 [_selectedService] 同口径：**只活在页面 State 里、不进 Hive** —— 切走再
  /// 回来是展开的。收起时侧栏只剩一条 [HomeSidebar.collapsedWidth] 的窄轨 +
  /// 一枚展开按钮，右栏自动占满腾出来的宽度（`Row` + `Expanded` 天然如此）。
  /// **手动意愿**（三态）：`null` = 没表态（跟随自动那半）、`true` = 手动收起、
  /// `false` = 手动展开。
  ///
  /// ⚠ 为什么必须是三态而不是「手动收起」一个布尔（用户 2026-10-10：
  /// 「我希望自动折叠时，点击展开按钮是可以直接展开的」）：只有 `收起 = 手动 || 自动`
  /// 时，窄窗口里自动收起之后**点展开也展不开** ✗（自动那半立刻又把它按住）。
  /// 现在 `false` 表示「用户明确要展开」，**压过自动** ✓；用户再点一下就是 `true`（手动收起，
  /// 宽度变宽也不弹开 ✓）。


  /// 手动切换侧栏时自增 —— 标题栏那枚开关是**经插槽发布**的，而插槽只在可见性变化时
  /// 通知 ✗，所以不 tick 一下的话，点了开关图标不会跟着变（用户 2026-10-10：「我点击的
  /// 时候也要切换」）。发布的 builder 里裹一层 `ValueListenableBuilder` 听它。
  final ValueNotifier<int> _toggleTick = ValueNotifier<int>(0);

  /// 侧栏此刻是不是收起 —— **唯一口径**。
  ///
  /// ⚠ 2026-10-11：用户表态那一位搬到了共享层（[sidebarVisibilityController]）——
  /// 因为手机端**按钮在顶栏、被开合的侧栏在 body**，两处不在同一棵子树里，
  /// 状态留在本 State 里顶栏那枚按钮**改不动它**（见那个文件的注释）。
  ///
  /// 语义与改造前**逐值一致**：
  /// - 用户表过态 → 听他的（`true` 收起 / `false` 展开，`false` 压过自动）；
  /// - 没表过态 → **跟随自动**（窄于 900 且设置页开关为开 → 收起）。
  ///
  /// ⚠ **手机端没表过态时默认收起**（用户 2026-10-11：「我希望默认收起」）——
  /// 手机屏幕本来就放不下 232 宽的侧栏，展开态只该由用户主动点出来。
  /// 用户一旦点过（不论展开还是收起）就以他为准，不再回落这个默认。
  bool get _sidebarCollapsed {
    final manual = ref.watch(sidebarVisibilityProvider).manual;
    if (manual != null) return manual;
    if (!_desktopNow) return true;
    return _autoCollapsedNow;
  }

  /// 此刻是不是桌面平台（与 [homeUsesSidebarLayout] 收到的那一位同源）。
  bool get _desktopNow => switch (Theme.of(context).platform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => true,
    _ => false,
  };

  /// 「窄窗口自动收起」本次跨线是否已处理过（见 build 里的注释）。
  /// 「窄窗口自动收起」的**派生**结果（每次 build 重新算，不锁存；见 build 里的注释）。
  bool _autoCollapsedNow = false;

  /// Windows 最小化期间 Flutter 偶尔会收到 0 宽约束。那是窗口暂时不可见，
  /// 不是用户把主页改成手机宽度；用最后一个有效宽度维持当前布局子树，避免
  /// 侧栏 Navigator（以及其中的 WebView）被卸载。恢复出可见尺寸后立即重新判定。
  double _lastNonZeroWidth = 0;


  /// 标题栏那枚侧栏开关现在发不发布（避免每帧 notify 祖先）。
  bool? _sidebarToggleShown;

  /// 全局标题栏的「页面动作」插槽（2026-10-09：首页品牌栏并入标题栏后，
  /// 宫格视图的设置 / 头像要画到标题栏右侧去）。
  WindowTitleBarActions? _titleBarActions;

  /// 上一次发布的可见性（null = 还没发布过）。值没变就什么都不做。
  bool? _actionsVisible;

  @override
  void initState() {
    super.initState();
    _titleBarActions = ref.read(windowTitleBarActionsProvider);
  }

  @override
  void dispose() {
    // 标题栏是全局的：本页走了必须把动作收回，否则别的页面上会一直挂着首页的
    // 设置 / 头像（标题栏本身不认识路由）。
    _titleBarActions?.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layoutStore = ref.watch(homeLayoutStoreProvider);
    final layout = layoutStore.layout;
    final cardStyle = layoutStore.cardStyle;
    final cardGap = layoutStore.cardGap;
    final cardRadius = layoutStore.cardRadius;
    final gridStore = ref.watch(homeGridStoreProvider);
    final desktop = homeDesktopPlatform(Theme.of(context).platform.name);
    // ⚠⚠ **这条顶栏必须在这里先算好**（2026-10-11 踩过）：`Scaffold(appBar: …)` 在
    // **外层**，而"手机端 + 侧栏存在"的第一版判据我写在 `_buildSidebarBody` 里、
    // 赋值给一个字段 —— 那个字段在**更早**就被 Scaffold 读走了 → 恒为 null
    // → 手机上顶栏根本不画（实测 `AppBar=无`、按钮也找不到）。
    // 现在判据只用"平台 + 用户设置"（都不依赖宽度），可以在外层定下来。
    final mobileBar = !desktop && layout == HomeLayout.sidebar
        ? _buildMobileAppBar(context)
        : null;

    return Scaffold(
      // ⚠ 手机端必须有一条顶栏，那枚"展开/收起侧栏"的按钮才放得下；
      // 桌面端传 null（走全局自绘标题栏，见 `_publishSidebarToggle`）。
      appBar: mobileBar,
      // 底部**不**留 SafeArea 内边距：Android 已铺满整屏（edge-to-edge），
      // 若在这里避开导航栏，导航栏那一条只会露出 Scaffold 的白底（用户
      // 2026-09-16：「主页宫格底部只显示白色而不是内容」）。不避开后磁贴
      // 会一直画到屏幕底边；列表底部 48 的内边距保证最后一行仍在导航栏之上。
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 强调色随亮度解析（宫格磁贴与侧栏共用这一份目录）：
            // 深色下 `FeatureColors.forBrightness` 会把每条 accent 提到可读档。
            final entries = homeServiceEntries(
              brightness: Theme.of(context).brightness,
              push: (screen) => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => screen)),
            );
            final width = constraints.maxWidth;
            if (width > 0) _lastNonZeroWidth = width;
            final layoutWidth = width == 0 && desktop && _lastNonZeroWidth > 0
                ? _lastNonZeroWidth
                : width;
            final useSidebar = homeUsesSidebarLayout(
              layout: layout,
              desktop: desktop,
              width: layoutWidth,
            );
            // 顶栏（品牌 + 设置 / 头像）已于 2026-10-09 并入**全局窗口标题栏**：
            // 品牌（logo + 应用名）由 `WindowTitleBar` 画；宫格视图的设置 / 头像
            // 通过动作插槽交给它。侧栏视图下这两个入口仍在侧栏底部固定区（§3 口径），
            // 所以那条不发布动作。二级页盖上来时（本路由不再是当前路由）也收回 ——
            // 那些页面自己的 AppBar 里有齿轮，标题栏再挂一个会同时出现两个。
            //
            // ⚠⚠ **2026-10-11：手机端这里要自己画一条顶栏**（用户：「唯一的改变就是把
            // **展开按钮放到导航栏里**」）。原因：那条全局标题栏**只在 Windows 画**
            // （`windowTitleBarSupported` 判 `Theme.platform == windows`），而首页自己的
            // `Scaffold` 原来没有 `appBar` → **手机上首页顶部是空的**，按钮无处可放。
            // 现在：**手机端（非桌面）且侧栏存在时**补一条 `paneAppBar`，
            // 按钮插在 leading 动作簇**最左**（`☰ 头像 设置`）。
            // 桌面端一个字不改 —— 仍走上面那条全局标题栏插槽。

            _queueTitleBarActions(
              visible:
                  !useSidebar && (ModalRoute.of(context)?.isCurrent ?? true),
            );
      // 侧栏视图才发布「展开 / 收起」（宫格视图没有侧栏）。
      // 侧栏「收起」的两半**互相独立**（用户 2026-10-10：「自动折叠与手动折叠独立，自动
      // 折叠等窗口宽度足够会自动展开，而手动折叠则不会」）：
      // - **自动**：由宽度**派生**（不锁存）—— 窄于 900 就收、回到 900 以上**自己展开**；
      // - **手动**：三态 `_sidebarManual`（null 跟随自动 / true 收起 / false 展开）——
      //   点一下就是「表态」，`false`（要展开）**压过自动**，所以窄窗口里点展开能真的展开 ✓；
      //   而 `true`（要收起）宽度再宽也不会自己弹开 ✓。
      // 实际是否收起 = 两者取或。
      //
      // ⚠ 这里把派生结果记在 `_autoCollapsedNow` 上，由两个 `_build*Body` 读取 ——
      // 它们内部再各自 `MediaQuery.sizeOf` 派生一遍的话，「宽度」这条依赖就散成三处了
      // （2026-10-10 试过：宽窗口下也判成窄，几条既有用例当场变红）。
      final autoCollapsePref = layoutStore.autoCollapseSidebar;
      _autoCollapsedNow = autoCollapsePref &&
          constraints.maxWidth < homeSidebarAutoCollapseWidth;
      _publishSidebarToggle(show: useSidebar);
            return useSidebar
                ? _buildSidebarBody(
                    context,
                    entries,
                    cardStyle,
                    cardGap,
                    cardRadius,
                    layoutStore.sidebarCardShadow,
                    layoutStore.contentCardShadow,
                    // 卡片毛玻璃（用户 2026-10-11 追加）：两块**各自独立**，
                    // store 已经把"开关关着"折算成 0（= 不糊）。
                    layoutStore.effectiveSidebarGlassBlur,
                    layoutStore.effectiveContentGlassBlur,
                    // 侧栏贴哪一边（用户 2026-10-11：「位置在上下左右」）。
                    layoutStore.sidebarSide,
                    // 手机端要不要走抽屉形态（见 `homeSidebarAsOverlay`）。
                    desktop,
                  )
                // 宫格视图 = 窄屏唯一的形态：声明「我在底栏的主页这一格上」。
                // （侧栏视图不声明 —— 那时底栏本来就不显示，见 `bottomNavVisibleFor`。）
                : BottomNavClaim(
                    id: 'home',
                    child: _buildGridBody(context, entries, gridStore),
                  );
          },
        ),
      ),
    );
  }

  /// 手机端首页那条顶栏（**桌面端不用它** —— 桌面走全局自绘标题栏）。
  ///
  /// 用户 2026-10-11：「唯一的改变就是把**展开按钮放到导航栏里**」。
  ///
  /// ⚠ 用统一的 [paneAppBar] 造（不是裸 `AppBar`）：
  /// - 窄屏排布、动作簇左置、全局设置按钮那些口径都收在那一处，别在这里另拼一套；
  /// - `actions` 传首页那份动作簇（宫格视图的设置 / 头像）—— 与全局标题栏同源
  ///   （[_buildTitleBarActions]），所以手机上不会出现"少了一个入口"。
  ///
  /// ⚠ `leading` 传的是 `Row`：`paneAppBar` 的窄屏分支在 `leading == null` 时
  /// 才自己拼动作簇；我们要**在动作簇最左再加一枚**，所以自己拼一份传进去
  /// （顺序 = `☰ 头像 设置`，用户要的"放到导航栏里"）。
  ///
  /// ⚠⚠ **品牌那一行必须自己夹住宽度**（2026-10-11 实测 `RenderFlex overflowed
  /// by 58 pixels on the right`）：`AppBar` 的 `title` 默认独占剩余宽，而
  /// `leading` 一旦变宽（30 + 动作簇），400 宽的手机上"logo + 应用名"就顶出去了。
  /// 用 `Flexible` + `TextOverflow.ellipsis` 兜住 —— 名字长了也不会溢出。
  PreferredSizeWidget? _buildMobileAppBar(BuildContext context) {
    final theme = Theme.of(context);
    return paneAppBar(
      context,
      // 品牌：与全局标题栏同款（logo + 应用名），但**必须可收缩**。
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            // ⚠ 路径必须与全局标题栏那一处（`window_title_bar.dart` 的品牌位）**同值**：
            // 我第一版写成 `assets/images/logo.png` —— 那是个**不存在的路径**，
            // 图片加载失败会让 `Row` 量到无界宽 → `RenderFlex overflowed by 738 pixels`
            // （实测），而报错头是 `IMAGE RESOURCE SERVICE`，很容易被误当成布局问题。
            'assets/images/brand/logo.png',
            width: 22,
            height: 22,
            filterQuality: FilterQuality.medium,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '智慧er江财',
              style: theme.textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ☰ / 侧栏图标：**复用 PC 那枚同一个 builder**（key 也同一个，
          // 所以守卫按 `homeSidebarTitleBarToggleKey` 一条就能覆盖两个平台）。
          _buildSidebarToggle(context),
          // ⚠ 动作簇跟在后面 —— 与 `paneAppBar` 窄屏分支的顺序口径一致
          // （`home_screen.dart` 的 `_buildTitleBarActions` 是唯一出处）。
          Builder(builder: _buildTitleBarActions),
        ],
      ),
      // ⚠⚠ **`leadingWidth` 必须自己给**（2026-10-11 · 实测 `overflowed by 58 pixels`）：
      // `paneAppBar` 只在它自己拼动作簇（`leading == null`）时才设这个宽
      // （`leadingWidth: 40.0 + 40.0 * cluster.length`）—— 我们传了 `leading`，
      // 于是它落到 `AppBar` 的默认 56 宽，装不下「☰(30) + 头像(26) + 缝 + 设置(32)」。
      // 口径照抄它那一套：**每枚 40**（含 ☰ 这一枚）。
      leadingWidth: 40.0 + 40.0 * 3,
    );
  }

  /// 宫格视图：仪表盘（左：指标卡；右：今日课程 12 格）+ 服务宫格。
  ///
  /// 两个小标题（原「数据一览」「全部服务」）已按用户 2026-09-18 裁定撤掉。
  /// **下拉刷新整页卡片**（用户 2026-09-19：「主页视图下拉刷新所有卡片」）——
  /// 面板里的刷新按钮已撤，这里是唯一刷新入口。
  ///
  /// [gridStore] 提供宫格聚合布局（长按拖动 / 合并的结果，用户 2026-09-21 需求）：
  /// 布局由本页 watch、由宫格回写，宫格组件本身不碰 Riverpod（见 `home_service_grid.dart`）。
  ///
  /// 宫格编辑模式（原名「拆解模式」）的开关在**设置页** —— 用户 2026-09-21 十三轮原话：
  /// 「我希望标题栏不显示编辑模式按钮和重置按钮，这两个都放到设置里」。状态由
  /// [homeEditModeProvider] 持有：设置页拨、这里听，不再是本 State 的字段。
  Widget _buildGridBody(
    BuildContext context,
    List<HomeServiceEntry> entries,
    HomeGridStore gridStore,
  ) {
    final editMode = ref.watch(homeEditModeProvider);
    return RefreshIndicator(
      onRefresh: () => refreshDashboard(ref),
      child: ListView(
        // 恒可下拉（内容不足一屏时也要能触发刷新）。
        physics: const AlwaysScrollableScrollPhysics(),
        // 底部内边距只留 12：Android 已铺满整屏（edge-to-edge），导航栏那一栏
        // 归 App 绘制；留 48 会让列表末尾空出一条通屏宽白带（用户 2026-09-16
        // 两次追问「主页宫格底部为什么只显示白色」，并裁定「铺到最底」）。
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
        children: [
          // 桌面小组件同步触发点（首帧推送 + 回前台重推 + 冷启动路由）
          const HomeWidgetSyncScope(child: DashboardPanel()),
          const SizedBox(height: 26),
          HomeServiceGrid(
            entries: entries,
            layout: gridStore.layout,
            editMode: editMode,
            onLayoutChanged: (next) => unawaited(gridStore.save(next)),
          ),
        ],
      ),
    );
  }

  /// 左侧导航栏视图：侧栏（全部服务，按分组）+ 右侧「概览 / 内嵌功能页」。
  ///
  /// **卡片形态**（用户 2026-10-09 二轮：「我希望 内容区一个卡片、侧栏一个卡片，然后
  /// 都是在设置了可选的。可以都不显示为卡片样式」+「要阴影」）：两块**各自**可以是
  /// 一张圆角卡片（[HomeCardStyle] 四档，设置页可拨）。
  ///
  /// **间距逐边按卡片给**（用户 2026-10-09 七轮：「是不是只要内容和侧边栏不都处于
  /// 非卡片状态，就会有一个整体相对于窗口的边距，我希望取消」—— 是的，原来那一版是
  /// **整块主体**统一 `Padding`，于是顶部（卡片↔标题栏）也白留了一条带子）：
  ///
  /// | 边 | 留多少 | 谁来留 |
  /// |---|---|---|
  /// | 侧栏左 | **a**，只要侧栏是卡片（**收起也留**） | 侧栏外面那层 `AnimatedPadding` |
  /// | 侧栏底 | **a**，同上（**和内容卡同值**，否则两张卡下边不齐） | 同一个 `AnimatedPadding` |
  /// | 两块之间 | **a**（十七轮起与边距同值），只要**两块都是卡片**（**收起也留**，否则是 1px 空隙） | 中间的间隔件 |
  /// | 内容区右 / 底 | **a**，仅当内容区是卡片 | 右栏那层 `AnimatedPadding` |
  /// | 顶（贴标题栏） | **恒 0**（两块都是） | —— |
  ///
  /// 三条推论（都是有意为之）：
  /// 1. **不是卡片的那一侧不缩边** —— 侧栏不是卡片时它左边缘就是窗口边缘（通栏），
  ///    内容区不是卡片时它的右侧 / 底部一直铺到窗口边；
  /// 2. 只有一侧是卡片时中间**不留那道缝**（留了也只是一条白带子：另一侧没有
  ///    「卡片边」要跟它分开）；
  /// 3. **收起来不改任何一道缝**（十八 / 十九轮）：侧栏是卡片时，收起后的窄轨仍然是卡片
  ///    （圆角 / 描边 / 阴影都在），左边照样留 `a`、与内容卡之间照样是 `a`。
  ///    十八轮前这里是「收起就不算卡片」、十九轮前是「收起就不留块间缝」——
  ///    用户 2026-10-09 十八轮：「我希望卡片模式的侧边栏收起后仍然是卡片」、
  ///    十九轮：「我希望收起之后与右侧卡片的间距不要变」；
  /// 4. **左右两张卡的"下边"必须同值**（二十三轮）：侧栏卡片的下边一度漏了 `a`
  ///    （只留了左缝），于是它一路铺到窗口底、和内容卡不齐 —— 用户读作
  ///    「没有应用设置里的卡片间距设置」。
  ///
  /// ⚠ **右栏的卡片层包在 `AnimatedSwitcher` 外面**（二十一轮）：包在里面会让整张卡片
  /// 跟着换页动画横移 + 被 `Stack` 裁掉一截（用户报的「切换页面时卡片水平闪动」与
  /// 「圆角处框线断开」是同一个 bug，见 §44.1.15）。
  Widget _buildSidebarBody(
    BuildContext context,
    List<HomeServiceEntry> entries,
    HomeCardStyle cardStyle,
    double cardGap,
    double cardRadius,
    bool sidebarCardShadow,
    bool contentCardShadow,
    double sidebarCardGlass,
    double contentCardGlass,
    HomeSidebarSide side,
    bool desktop,
  ) {
    final footer = _selectedFooter;
    final selected = footer == null ? _selectedEntry(entries) : null;
    // 右栏当前内容的面板 id（也当切换动画的 key）：底部固定区两行不是目录条目，
    // 用它们自己的名字当 id（与目录标题天然不会撞）。
    final paneKey =
        footer?.name ?? selected?.title ?? homeSidebarOverviewTitle;
    final sidebarCard = cardStyle.sidebarIsCard;
    final contentCard = cardStyle.contentIsCard;
    // 侧栏是横置（贴上下）还是竖置（贴左右）—— 间距账要看它（见下面那两处 padding）。
    final horizontal = side.isHorizontal;
    // 间距口径：卡片↔卡片 = a、卡片↔窗口左/右/底边 = a（十七轮起同值；顶边贴标题栏不受限）。
    final gap = cardGapMetricsOf(cardGap);
    // ⚠⚠ **手机端贴左右 = 抽屉**（用户 2026-10-11：「当在左右时，显示为抽屉，
    // 在上下就像 PC 端一样显示」）。判据只此一处出处 = `homeSidebarAsOverlay`。
    final asOverlay = homeSidebarAsOverlay(side: side, desktop: desktop);
    return CardFrameBackdrop(
      // 卡片背后露出来的那层窗口背景 = **标题栏色**（用户 2026-10-09 八轮：
      // 「我希望卡片后露出来的窗口背景色要与标题栏一致」）—— 之前露的是页面底，
      // 深色下它就是 #121212、比标题栏 #1A1A1A 更深，卡片四周会有一圈突兀的深带子。
      visible: sidebarCard || contentCard,
      child: asOverlay
          // ---------------- 手机端：窄轨内联 + 抽屉盖在内容上 ----------------
          //
          // 「甲 + 漏」（用户 2026-10-11 定稿）：抽屉**默认关着**；开着时
          // **左边仍留那一列窄轨**（40）—— 抽屉从窄轨右侧起画，盖住内容。
          ? _overlaySidebarLayout(
              context,
              entries: entries,
              cardRadius: cardRadius,
              sidebarCardShadow: sidebarCardShadow,
              sidebarCardGlass: sidebarCardGlass,
              sidebarCard: sidebarCard,
              side: side,
              content: _buildPane(
                context,
                contentCard: contentCard,
                cardRadius: cardRadius,
                contentCardShadow: contentCardShadow,
                contentCardGlass: contentCardGlass,
                paneKey: paneKey,
                footer: footer,
                selected: selected,
                side: side,
                gap: gap,
                horizontal: horizontal,
              ),
            )
          : _sidebarLayout(
        context,
        side: side,
        gap: gap,
        sidebarCard: sidebarCard,
        contentCard: contentCard,
        sidebar: _buildSidebar(
          context,
          entries,
          cardRadius,
          sidebarCardShadow,
          sidebarCardGlass,
          sidebarCard,
          side,
        ),
        content: _buildPane(
          context,
          contentCard: contentCard,
          cardRadius: cardRadius,
          contentCardShadow: contentCardShadow,
          contentCardGlass: contentCardGlass,
          paneKey: paneKey,
          footer: footer,
          selected: selected,
          side: side,
          gap: gap,
          horizontal: horizontal,
        ),
      ),
    );
  }

  /// 内容区那一格（卡片 + 内嵌面板 + 贴窗口那几条边距）。
  ///
  /// ⚠ 抽出来是因为**手机端的抽屉分支也要同一份**（它不走 [_sidebarLayout]）——
  /// 两处若各写一遍，间距账迟早会漂。
  Widget _buildPane(
    BuildContext context, {
    required bool contentCard,
    required double cardRadius,
    required bool contentCardShadow,
    required double contentCardGlass,
    required String paneKey,
    required HomeSidebarFooter? footer,
    required HomeServiceEntry? selected,
    required HomeSidebarSide side,
    required CardGapMetrics gap,
    required bool horizontal,
  }) => Padding(
    // ⚠⚠ **内容卡的间距账要按方向补全**（2026-10-11 用户报：
    // 「内容卡片距离窗口左界怎么完全没有边距，要应用设置里的」）。
    //
    // 原来只按"贴窗口那一侧"给了一条（竖置给右、横置给左/上），
    // 横置时就漏掉了**左右两条边** —— 那两张卡一路铺到窗口边上。
    //
    // 规则（与竖置那套**改造前逐值一致**）：
    // - 竖置：右 + 下（顶边贴标题栏恒 0）；
    // - 横置：**左右两边恒留 a**，再按侧栏在哪一边补 下/上。
    padding: EdgeInsets.only(
      right: contentCard ? gap.edge : 0,
      left: horizontal ? (contentCard ? gap.edge : 0) : 0,
      top: horizontal && !side.isTrailing ? (contentCard ? gap.edge : 0) : 0,
      bottom: horizontal
          ? (side.isTrailing ? (contentCard ? gap.edge : 0) : 0)
          : (contentCard ? gap.edge : 0),
    ),
    child: CardFrame(
      card: contentCard,
      radius: cardRadius,
      // 内容卡片的阴影：**可关**（用户 2026-10-10 三十六轮
      // 「我希望侧边栏内容卡片的阴影是可选」，默认关）。
      shadow: contentCardShadow,
      // 卡片毛玻璃（用户 2026-10-11 追加；开关关着时 store 给的就是 0）。
      glass: contentCardGlass,
      // 滑入的内容按卡片的圆角裁掉（内嵌页的 Scaffold 会自己铺满整块）。
      child: _paneSwitcher(paneKey: paneKey, footer: footer, selected: selected),
    ),
  );

  /// 主排轴：侧栏 + 那道缝 + 内容区（**方向化** —— 用户 2026-10-11：
  /// 「我希望可以设置侧边栏的位置在上下左右」）。
  ///
  /// 竖置（贴左右）= 改造前那套 `Row`；横置（贴上下）= `Column`。
  /// 谁排前面由 [HomeSidebarSide.isTrailing] 决定（右 / 下 → 侧栏在后）。
  ///
  /// ## 间距账（与 `cardGapMetricsOf` 同一套 `a`，只是换了条边）
  ///
  /// | 谁 | 留哪条边 | 判据 |
  /// |---|---|---|
  /// | 侧栏贴窗口那侧 | **a**（左/右/上/下，看贴哪边） | 侧栏是卡片（**收起也留**） |
  /// | 侧栏另一条横向边（底/顶） | **a**，与内容卡同值 | 同上 |
  /// | 两块之间 | **a**（两块都是卡片），否则 1px 占位 | 两块都是卡片 |
  /// | 内容区贴窗口那侧 | **a** | 内容区是卡片 |
  ///
  /// ⚠ 「侧栏另一条边也要留」是用户 2026-10-09 二十三轮的教训（当时只留了左边 →
  /// 侧栏卡片一路铺到窗口底边、和内容卡**下边不齐**，被读成"没应用间距设置"）。
  /// 方向化之后这条仍然成立：竖置留**下**边、横置留**另一条侧边**。
  ///
  /// ---------------------------------------------------------------------------
  /// ## 手机端：窄轨内联 + 抽屉盖在内容上（用户 2026-10-11「甲 + 漏」）
  /// ---------------------------------------------------------------------------
  ///
  /// 用户原话：「**直接复用我们电脑端的侧边栏**就好了，只不过电脑端的侧边栏会**挤占**
  /// 内容区，手机端侧边栏**抽出来盖在内容区上方**就是了」+ 追问后定稿
  /// 「甲（只手机改默认收起）+ **漏**（抽屉开着时左边仍留那一列窄轨）」。
  ///
  /// 于是画两层：
  /// - **窄轨**（[kSidebarCollapsedExtent] 40）**内联**在最左，占据布局 —— 那一列图标
  ///   一直都看得见、点得到（"漏"）；
  /// - **抽屉**（展开的完整侧栏）**盖在内容之上**，从窄轨右侧起画（所以不会盖住那列
  ///   图标），左侧带一层可点的遮罩（点它 = 收起）。
  ///
  /// ⚠ **两处都是同一个 `HomeSidebar`**（同一份目录 / 选中态 / 底部固定区），
  /// 只是一个 `forcedCollapsed: true`、一个不强制 —— 不另造一套导航。
  ///
  /// ⚠ 抽屉默认**关着**（用户：「我希望默认收起」）。
  Widget _overlaySidebarLayout(
    BuildContext context, {
    required List<HomeServiceEntry> entries,
    required double cardRadius,
    required bool sidebarCardShadow,
    required double sidebarCardGlass,
    required bool sidebarCard,
    required HomeSidebarSide side,
    required Widget content,
  }) {
    final rail = _buildSidebar(
      context,
      entries,
      cardRadius,
      sidebarCardShadow,
      sidebarCardGlass,
      sidebarCard,
      side,
      forcedCollapsed: true,
    );
    final drawerOpen = !(ref.watch(sidebarVisibilityProvider).manual ?? true);
    return Stack(
      children: [
        Positioned.fill(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 窄轨：贴左恒（抽屉也从左边抽，两者同一侧）。
              rail,
              Expanded(child: content),
            ],
          ),
        ),
        if (drawerOpen) ...[
          // 遮罩：点它 = 收起。
          Positioned(
            left: kSidebarCollapsedExtent,
            top: 0,
            right: 0,
            bottom: 0,
            child: GestureDetector(
              key: const Key('homeSidebarDrawerScrim'),
              behavior: HitTestBehavior.opaque,
              onTap: () =>
                  ref.read(sidebarVisibilityProvider).setCollapsed(true),
              child: const ColoredBox(color: kScrimColor),
            ),
          ),
          // 抽屉本体：**从窄轨右侧起画**（"漏" = 那列图标不被盖住）。
          Positioned(
            left: kSidebarCollapsedExtent,
            top: 0,
            bottom: 0,
            width: HomeSidebar.overlayWidth,
            child: Material(
              // ⚠ 抽屉里**必须自带 `Material`**：缺了它 `Text` 会落回
              // 「红字 + 黄色下划线」的兜底样式（§47.7.3 踩过同一个坑）。
              color: Colors.transparent,
              child: _buildSidebar(
                context,
                entries,
                cardRadius,
                sidebarCardShadow,
                sidebarCardGlass,
                sidebarCard,
                side,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _sidebarLayout(
    BuildContext context, {
    required HomeSidebarSide side,
    required CardGapMetrics gap,
    required bool sidebarCard,
    required bool contentCard,
    required Widget sidebar,
    required Widget content,
  }) {
    final horizontal = side.isHorizontal;
    // ⚠⚠ **侧栏的间距账同样要按方向补全**（2026-10-11 修）：
    // 原来四边都给 `sidebarCard ? gap.edge : 0` —— 竖置时正好（左/右/上/下都留也没关系，
    // 因为 `Column` 的交叉轴上它本来就铺满），但横置时**上边会多留一条 a**：
    // 侧栏贴底时上面那条边不该留（那里是它和内容卡之间的缝，由间隔件负责）。
    //
    // 规则：
    // - 竖置：左 + 右（交叉轴）+ **下**（贴窗口底边）；
    // - 横置：**下恒留**（贴窗口底边）+ 左 + 右（交叉轴）+ 贴顶时留**上**。
    final sidebarPadding = EdgeInsets.only(
      left: sidebarCard ? gap.edge : 0,
      right: sidebarCard ? gap.edge : 0,
      top: sidebarCard && horizontal && !side.isTrailing ? gap.edge : 0,
      bottom: sidebarCard ? gap.edge : 0,
    );
    final gapSize = sidebarCard && contentCard ? gap.between : 1.0;
    return Flex(
      direction: horizontal ? Axis.vertical : Axis.horizontal,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!side.isTrailing) ...[
          AnimatedPadding(
            duration: CardFrame.duration,
            curve: Curves.easeOutCubic,
            padding: sidebarPadding,
            child: sidebar,
          ),
          _gapSpacer(horizontal: horizontal, size: gapSize),
        ],
        Expanded(child: content),
        if (side.isTrailing) ...[
          _gapSpacer(horizontal: horizontal, size: gapSize),
          AnimatedPadding(
            duration: CardFrame.duration,
            curve: Curves.easeOutCubic,
            padding: sidebarPadding,
            child: sidebar,
          ),
        ],
      ],
    );
  }

  /// 两块之间那道缝。
  ///
  /// ⚠ **宽度仍是 1 也不能删掉这个间隔件**（`AnimatedContainer` 的补间要有落点），
  /// 方向化后改成沿主排轴取 size（竖置是宽、横置是高）。
  Widget _gapSpacer({required bool horizontal, required double size}) =>
      AnimatedContainer(
        duration: CardFrame.duration,
        curve: Curves.easeOutCubic,
        width: horizontal ? null : size,
        height: horizontal ? size : null,
      );
          // 侧栏那一侧：**左边 + 下边**（贴窗口）由这里留；右边（贴内容卡）由下面那个
          // 间隔件留；**顶边不留**（贴标题栏，见下面那条口径）。
          // ⚠ 判据只看「**侧栏是不是卡片**」——收起与否**都要留**（用户 2026-10-09 十八轮：
          // 「我希望卡片模式的侧边栏收起后仍然是卡片」→ 窄轨也是卡片，自然也要离窗口 `a`）。
          // 不是卡片时才去掉 —— 否则会白留一条缝（用户 2026-10-09 七轮：
          // 「只要内容和侧边栏不都处于非卡片状态，就会有一个整体相对于窗口的边距，我
          // 希望取消」说的就是这种「不是卡片却仍有边距」）。
          //
          // ⚠⚠ **下边必须有**（用户 2026-10-09 二十三轮：「侧边栏以卡片形式显示时，距离
          // 页面底部太近，似乎没有应用设置里的卡片间距设置」）：二十二轮之前这里只有
  /// 侧栏本体（方向 / 卡片 / 高亮强调色都在这里接线）。
  ///
  /// ⚠ 外边距**不在这里留** —— 由 [_sidebarLayout] 那层 `AnimatedPadding` 按方向给，
  /// 这样"贴窗口那侧的 a"与"另一条边的 a"只有一处口径。
  Widget _buildSidebar(
    BuildContext context,
    List<HomeServiceEntry> entries,
    double cardRadius,
    bool sidebarCardShadow,
    double sidebarCardGlass,
    bool sidebarCard,
    HomeSidebarSide side, {
    /// 强制按"收起"画（手机端那条**内联窄轨**用；见 [_overlaySidebarLayout]）。
    bool forcedCollapsed = false,
  }) {
    final footer = _selectedFooter;
    final selected = footer == null ? _selectedEntry(entries) : null;
    final collapsed = forcedCollapsed || _sidebarCollapsed;
    return HomeSidebar(
              entries: entries,
              side: side,
              // ⚠ **卡片形态与"收没收起"无关**（十八轮改）：收起后那条窄轨**仍然是卡片**
              // （圆角 / 描边都在），只是变窄了。所以这里不再带 `&& !collapsed`。
              card: sidebarCard,
              radius: cardRadius,
              // 侧栏卡片的阴影：**可关**（用户 2026-10-10 三十六轮，默认关）。
              cardShadow: sidebarCardShadow,
              // 侧栏卡片毛玻璃（用户 2026-10-11 追加；开关关着时 store 给的就是 0）。
              cardGlass: sidebarCardGlass,
              collapsed: collapsed,
              onToggleCollapsed: () {
                // 翻转的是**当前实际状态**，并记为手动意愿（点击即表态，压过自动）。
                // ⚠ 2026-10-11：状态放到共享层（手机端顶栏那枚按钮要能改同一个值），
                // 所以这里不再 `setState` —— 那条 provider 会通知两处重建。
                ref
                    .read(sidebarVisibilityProvider)
                    .toggle(currentlyCollapsed: collapsed);
                _toggleTick.value++;
              },
              width: homeSidebarWidth,
              selectedTitle: selected?.title,
              // 底部固定区选中时「数据一览」不许跟着高亮（它不是 null 就等于概览）。
              overviewSelected: footer == null && selected == null,
              // 高亮框要能飞到「我的 / 设置」那两行上去（2026-10-10：
              // 认不出它们时框会直接消失，点这两行就是"啪"地一闪）。
              footerSelected: footer != null,
              settingsSelected: footer == HomeSidebarFooter.settings,
              // 高亮胶囊的强调色与各自那行的**图标色同一套**（用户 2026-10-11：
              // 「那设置的高亮框应该也要应用设置的颜色」）—— 否则会出现
              // "设置图标是灰的、高亮框还是红的"这种两处对不上。
              // 飞行中的那个胶囊也读这两个值（`_accentOfCurrent()`），
              // 所以从「设置」切到别处时颜色会一起补间过去。
              aiAccent: fp(context).cardAccent,
              settingsAccent: fp(context).settings,
              onOverview: () => _select(null),
              onSelect: (entry) => _select(entry.title),
              // 底部固定区：头像在上、设置在下（用户 2026-09-16 裁定 —— 桌面端这两个
              // 入口从顶栏搬到这里，恒贴侧栏底部、不随服务列表滚动）。
              // 2026-10-09 五轮：点击改成**在右栏显示**（不再是 push 子页面），
              // 所以这两行也要能显示选中态。
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // AI 助手（2026-10-11 从**顶部固定项**移到这里，用户原话：
                  // 「把 ai 功能从顶部移动到底部固定区」+「侧边栏顶部不留 AI 了」）。
                  // 点它 = 在右侧内容区打开（与「设置」同一套 `_selectFooter` 通道）。
                  //
                  // ⚠ 图标色 = **功能特征色**（用户 2026-10-11：「为什么底部悬停的两个
                  // 功能图标没有颜色，而是白色」→ 选定「用各功能的特征色」）：
                  // 原来这里给的是 `scheme.onSurface`（正文色）—— 深色下就是白、浅色下是
                  // 深灰，与上方目录行 /「数据一览」那套「图标拿 accent」的语言不一致。
                  // AI 在服务目录里那条用的就是 `f.cardAccent`，这里取同一个值。
                  // ⚠ 取 `fp(context).cardAccent`（**随明暗分档**）而不是那个 const：
                  // 深色下要自动提亮成亮红 `#F2555A`，直接写 const 会是一支暗红。
                  // `fp()` 已在别处用过（本仓取功能色的标准写法）。
                  HomeSidebarFooterRow(
                    key: homeSidebarAiKey,
                    leading: Icon(
                      Icons.auto_awesome_outlined,
                      size: 18,
                      color: fp(context).cardAccent,
                    ),
                    label: 'AI助手',
                    selected: footer == HomeSidebarFooter.ai,
                    onTap: () => _selectFooter(HomeSidebarFooter.ai),
                    iconColor: fp(context).cardAccent,
                    // 选中胶囊同色（高亮框与图标一套）。
                    accent: fp(context).cardAccent,
                  ),
                  HomeSidebarFooterRow(
                    key: homeSidebarSettingsKey,
                    leading: Icon(
                      Icons.settings_outlined,
                      size: 18,
                      color: fp(context).settings,
                    ),
                    label: '设置',
                    selected: footer == HomeSidebarFooter.settings,
                    onTap: () => _selectFooter(HomeSidebarFooter.settings),
                    // ⚠ 设置用**中性浅灰**（用户 2026-10-11：「我希望给设置换一个颜色」
                    // →「还是浅灰吧」），与上面那行 AI 的主题红分开、一眼能认出哪个是哪个。
                    //
                    // ⚠ 取 `fp(context).settings`（**深浅两档各自定死**），
                    // 不是 `FeaturePalette.settings` 那个 const：后者在深色下会太暗
                    // （`#6B6B6B` 压在 `#1A1A1A` 上只有 2.9:1），而中性色走 `featureTone`
                    // 提亮又会与另外四档撞成同一个 `#8EA3AE`。口径见该常量的注释。
                    // （下面这一行就是「设置」那行的图标色。）
                    iconColor: fp(context).settings,
                    // 选中胶囊同色（用户 2026-10-11：「那设置的高亮框应该也要应用
                    // 设置的颜色」）—— 图标灰、胶囊也灰。
                    accent: fp(context).settings,
                  ),
                ],
              ),
    );
  }

  /// 右栏内容：概览 / 目录条目 / 底部固定区那两页 —— 三者都走**同一套内嵌通道**
  /// （`HomeDetailPane`：面板内独立 Navigator + `PaneScope(embedded: true)`）。
  ///
  /// ⚠ 设置页 / 我的页的 builder 一律经**跳转缝**取（`serviceScreenBuilder`，
  /// 组装根 `lib/main.dart` 注册）：`home` 不许直接 import 别家 presentation 页面
  /// —— 那条边早在 2026-09-20 就收口了，守卫会拦（见 §33.6.1.1）。
  ///
  /// ⚠ 三者都带 `sidebarPane: true`：右栏这一格上**任何**路由都不画导航栏
  /// （见 `_overviewPane()` 的注释）。
  Widget _buildPaneContent({
    required HomeSidebarFooter? footer,
    required HomeServiceEntry? selected,
  }) {
    final seamId = switch (footer) {
      HomeSidebarFooter.settings => kServiceSettings,
      // AI 助手（2026-10-11 从顶部固定项移到底部）：**在右栏内嵌打开**
      // （用户当面选定「在内容区打开」）—— 与「设置」走同一条 `_selectFooter` 通道，
      // 所以这里只是多认一个 id，不需要新的机制。
      HomeSidebarFooter.ai => kServiceAi,
      null => null,
    };
    if (seamId != null) {
      final builder = serviceScreenBuilder(seamId);
      // 未注册（单测只 pump 一个页面、不走组装根）→ 静默回落概览，与跳转缝同口径。
      if (builder == null) return _overviewPane();
      return HomeDetailPane(
        paneKey: footer!.name,
        sidebarPane: true,
        sidebarHost: _openEntryInPane,
        builder: builder,
      );
    }
    if (selected == null) return _overviewPane();
    return HomeDetailPane(
      paneKey: selected.title,
      sidebarPane: true,
      sidebarHost: _openEntryInPane,
      builder: selected.builder,
    );
  }

  /// 把右栏切到目录里的某一个条目 —— **概览卡片点开也走这里**。
  ///
  /// 用户 2026-10-10 二十七轮：「点击数据一览的卡片后，顶部路由不记录」。
  /// 根因是那段从前直接 `Navigator.of(context).push(...)` —— 只往面板内部的 Navigator
  /// 压了一层，**绕过了宿主的记账**（全局路由历史记在 [_select] / [_recordPaneHistory] 里）。
  ///
  /// 所以由宿主把它收回来：走和点侧栏条目**同一套**通道（记账 + 侧栏高亮 + 换页动画），
  /// 「往前退回到概览」也就自然由历史里那条 `restore` 负责（它本来就是切回那一格）。
  void _openEntryInPane(String entryTitle) {
    if (!mounted) return;
    _select(entryTitle);
  }

  /// 右栏默认那一格「数据一览」。
  ///
  /// ⚠⚠ **必须走 `HomeDetailPane`（= 面板的一条路由）**，不能再像从前那样直接
  /// `return _buildOverviewPane()` 把 `ListView` 裸渲染在右栏里（用户 2026-10-09
  /// 二十四轮的真因）：裸渲染时概览**不是面板路由**，它里面的卡片上查不到
  /// `PaneScope` → `dashboardPush` 退回整页 push → **页面占满整个窗口**。
  ///
  /// 所以这里和别的服务一视同仁：`HomeDetailPane(paneKey: kServiceOverview, builder: 概览)`。
  /// 页面本体在 `presentation/overview_pane.dart`（能在跳转缝里注册，必须独立成文件）。
  /// 未注册（单测不走组装根）→ 就地建一个，行为等价。
  ///
  /// ⚠ 这里取的 id 是 **`kServiceOverview`**（不是 `kServiceHome`！）：缝里那一个是
  /// "整页打开主页"，用它当键会让**注册表永远查不中** → 每次都走就地兜底，
  /// 于是"注册了却没用上"（本轮真踩过：两者不一致时表现完全一样，光跑测试看不出来）。
  ///
  /// ⚠ `sidebarPane: true` 一并交给 [HomeDetailPane]：右栏这一格上**任何**路由都不画
  /// 导航栏（用户 2026-10-10 二十六轮：「点击主页卡片后的效果还是不对，顶部不应该显示
  /// 标题栏」）—— 从概览点卡片是往同一个 Navigator 压第二层，若仍按"只有首路由才不画"
  /// 的判据，那一层就会凭空多出一条导航栏 + 返回键。
  Widget _overviewPane() {
    final builder = serviceScreenBuilder(kServiceOverview);
    return HomeDetailPane(
      paneKey: kServiceOverview,
      sidebarPane: true,
      sidebarHost: _openEntryInPane,
      builder: builder ?? () => const HomeOverviewPane(),
    );
  }

  /// 右栏的**换页动画**（内容滑入 + 淡入；与页面转场同一语言，见
  /// `lib/design/app_page_transitions.dart`）—— 从概览/上一个服务**硬切**改成滑动。
  ///
  /// ⚠⚠ **它只包"页内容"，卡片框不在这里**（用户 2026-10-09 二十一轮：
  /// 「点击切换页面，会导致整个右侧内容卡片出现位置的水平闪动」）。
  /// 卡片层由调用方（`_buildSidebarBody` 的 `Expanded`）包在**外面**，
  /// 于是切换时**框不动、只有页内容动**。
  ///
  /// ⚠ 必须自备 layoutBuilder：`AnimatedSwitcher` 默认那个用
  /// `Stack(alignment: center)` 且不撑满 → 右栏内容（`ListView` / 内嵌 `Navigator`）
  /// 会缩成内容大小、贴着中间，看起来像「页面变小了」。
  Widget _paneSwitcher({
    required String paneKey,
    required HomeSidebarFooter? footer,
    required HomeServiceEntry? selected,
  }) => AnimatedSwitcher(
    duration: appPaneSwitchDuration,
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.expand,
      children: <Widget>[...previous, ?current],
    ),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(appPaneSwitchOffsetX, 0),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    ),
    child: KeyedSubtree(
      key: ValueKey<String>(paneKey),
      child: _buildPaneContent(footer: footer, selected: selected),
    ),
  );

  /// 按标题找回当前条目；目录里已不存在该标题（改版残留）→ 回落概览。
  HomeServiceEntry? _selectedEntry(List<HomeServiceEntry> entries) {
    final title = _selectedService;
    if (title == null) return null;
    for (final entry in entries) {
      if (entry.title == title) return entry;
    }
    return null;
  }

  void _select(String? title) {
    if (_selectedService == title && _selectedFooter == null) return;
    // 先把「离开的位置」记进历史，再切 —— 于是从任何一格都能按「后退」回到上一格。
    _recordPaneHistory(_selectedFooter, _selectedService);
    setState(() {
      _selectedService = title;
      _selectedFooter = null; // 目录条目与底部固定区互斥
    });
    _recordPaneHistory(null, title);
  }

  /// 把「右栏此刻显示哪一格」记进全局路由历史（顶部的前进 / 后退要用它）。
  ///
  /// `restore` 直接改选中项、**不走 `_select`**：历史回放时游标已经停在那一格上，
  /// 再记一笔会把历史顶歪。同 key 连续记两次只留一条（`RouteHistory.record` 去重）。
  void _recordPaneHistory(HomeSidebarFooter? footer, String? serviceTitle) {
    final label = footer == null
        ? (serviceTitle ?? homeSidebarOverviewTitle)
        // ⚠ 底部那两行的显示名要**跟着行文案走**（2026-10-11：「我的」整行撤掉、
        // 换成 AI 助手）—— 写死三元表达式漏一个分支会静默记错名字。
        : switch (footer) {
            HomeSidebarFooter.settings => '设置',
            HomeSidebarFooter.ai => 'AI助手',
          };
    ref.read(routeHistoryProvider).record(
          RouteHistoryEntry(
            label: label,
            key: 'pane:$label',
            restore: () {
              if (!mounted) return;
              setState(() {
                _selectedFooter = footer;
                _selectedService = serviceTitle;
              });
            },
          ),
        );
  }

  /// 选中底部固定区的某一行（设置 / 我的）→ 右栏显示它（不再 push 子页面）。
  ///
  /// 「再点当前那行**不**回概览」—— 与目录行 [ _select ] 同口径（点已选中的服务是空操作，
  /// 回概览一律走顶部「数据一览」行）：两条路径行为一致才叫「与其他功能页统一」。
  void _selectFooter(HomeSidebarFooter footer) {
    if (_selectedFooter == footer && _selectedService == null) return;
    _recordPaneHistory(_selectedFooter, _selectedService);
    setState(() {
      _selectedFooter = footer;
      _selectedService = null;
    });
    _recordPaneHistory(footer, null);
  }

  /// push 一个整页（顶栏品牌区与侧栏底部共用同一种转场）。
  void _pushPage(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  // ---------- 标题栏的「页面动作」（宫格视图：设置 + 头像） ----------
  //
  // 顶栏不再显示账号名/卡号，也不再有「切换账号」按钮：姓名与卡号在「我的」页里看，
  // 账号管理（添加/切换/删除账户）走「我的」页右上角的退出图标 → AccountScreen。
  //
  // **侧栏视图下这两个入口不在这里**（用户 2026-09-16 裁定）：它们在左侧导航栏
  // 底部的固定区（头像在上、设置在下，见 `home_sidebar.dart`），标题栏那条
  // 只留品牌 + 三键。
  //
  // ⚠ 发布必须**排在构建之后**（post-frame）：标题栏是首页的**祖先**（挂在
  // `MaterialApp.builder` 上，在 Navigator 之上），在 build 里 notify 祖先 =
  // 「build 期间 markNeedsBuild」直接报错。
  /// 侧栏视图下：把「展开 / 收起侧边栏」那一枚发布到标题栏（中间组的**路由历史之后**）。
  ///
  /// 用户 2026-10-09：「我希望展开/收起侧边栏的按钮放在标题栏」—— 从前它是侧栏工具栏
  /// 行尾那枚 chevron（收起后还会落到列表下方），现在**只**在标题栏，侧栏里不再画。
  /// 与 `_queueTitleBarActions` 一样必须 post-frame（标题栏是本页的祖先，build 里
  /// notify 祖先 = build 期间 markNeedsBuild）。
  void _publishSidebarToggle({required bool show}) {
    if (_sidebarToggleShown == show) return;
    _sidebarToggleShown = show;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final actions = _titleBarActions;
      if (actions == null) return;
      actions.update(
        // ⚠ 别动右侧那组（宫格视图的设置 / 头像由 `_queueTitleBarActions` 管）。
        visible: actions.visible,
        builder: actions.builder,
        leadingVisible: show,
        leadingBuilder: show
          ? (ctx) => ValueListenableBuilder<int>(
                valueListenable: _toggleTick,
                builder: (_, __, ___) => _buildSidebarToggle(ctx),
              )
          : null,
      );
    });
  }

  /// 标题栏里那枚「展开 / 收起侧边栏」。
  ///
  /// ⚠ `context` 是标题栏的（在 Navigator 之上）—— 一律走 `ref` 与 `_toggleTick`，
  /// 不要 `setState`（那个 context 与本 State 不同源）。
  ///
  /// ⚠ 2026-10-11：手机端顶栏那枚按钮**复用这个 builder**（见 `_buildMobileAppBar`），
  /// 所以这里的 `key` 在手机上也是同一个 —— 守卫按 key 找得到，一条就够。
  Widget _buildSidebarToggle(BuildContext context) {
    final collapsed = _sidebarCollapsed;
    return IconButton(
      key: homeSidebarTitleBarToggleKey,
      tooltip: collapsed ? '展开侧边栏' : '收起侧边栏',
      // 用户 2026-10-10 自绘的两个图标：源文件 `design/icons/侧边栏展开|收起.svg`，
      // Inkscape 导出到 `assets/images/icons/`（见 design/icons/README 的归置规矩）。
      // 图标**跟着侧栏状态走**（用户 2026-10-10：「两个图标我希望随侧边栏状态转换」）：
      // 收起态显示「收起」那枚、展开态显示「展开」那枚（tooltip 说的是动作，两者刻意不同）。
      // ⚠ `Image.asset` 不跟 IconButton 的 color 走，用 `color` + `BlendMode.srcIn`
      // 染色（按 alpha 当遮罩），深浅色主题都跟着前景色。
      icon: Image.asset(
        collapsed
            ? 'assets/images/icons/sidebar_collapse.png'
            : 'assets/images/icons/sidebar_expand.png',
        width: 18,
        height: 18,
        filterQuality: FilterQuality.medium,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        colorBlendMode: BlendMode.srcIn,
      ),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      visualDensity: VisualDensity.compact,
      style: kTitleBarIconButtonStyle,
      onPressed: () {
        // ⚠ 取**当下**的实际状态（闭包捕获的 `collapsed` 是外层旧值 → 「点展开后再也收不起来」）。
        ref
            .read(sidebarVisibilityProvider)
            .toggle(currentlyCollapsed: _sidebarCollapsed);
        _toggleTick.value++;
      },
    );
  }

  void _queueTitleBarActions({required bool visible}) {
    if (_actionsVisible == visible) return;
    _actionsVisible = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final actions = _titleBarActions;
      if (actions == null) return;
      if (visible) {
        actions.update(visible: true, builder: _buildTitleBarActions);
      } else {
        actions.clear();
      }
    });
  }

  /// 标题栏右侧那两颗（设置 + 头像）。
  ///
  /// ⚠ 传进来的 `context` 是**标题栏**的（在 Navigator 之上）→ `Navigator.of(context)`
  /// 找不到路由。导航一律走本 State 自己的 `context`（在 Navigator 之内），
  /// 并先判 `mounted`（动作已收回后仍可能有一帧的旧 widget 被点到）。
  Widget _buildTitleBarActions(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ⚠ **头像在前、设置在后**（用户 2026-10-10：窄屏顶栏要「头像在最左侧」）。
        // 消费方（标题栏的窄屏排布 / `paneAppBar` 的窄屏排布）都是**原样**摆这串，
        // 不再自己反转 —— 顺序的唯一出处就是这里。
        // 个人入口：本地头像（未设置则姓名首字，再退通用图标）。
        AccountAvatar(
          radius: 13,
          tooltip: '我的',
          onTap: () {
            if (!mounted) return;
            // 页面经跳转缝取（`home` 不直接 import 别家 presentation 页面）。
            final build = serviceScreenBuilder(kServiceStudentInfo);
            if (build == null) return;
            _pushPage(this.context, build());
          },
        ),
        const SizedBox(width: 2),
        IconButton(
          tooltip: '设置',
          icon: const Icon(Icons.settings_outlined, size: 18),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          visualDensity: VisualDensity.compact,
          onPressed: () {
            if (!mounted) return;
            openSettings(this.context);
          },
        ),
        const SizedBox(width: 2),
      ],
    );
  }
}
