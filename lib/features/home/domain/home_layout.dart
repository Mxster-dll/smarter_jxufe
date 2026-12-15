/// 主页布局口径（宫格视图 / 左侧导航栏视图）。
///
/// 用户 2026-09-15 裁定：「电脑端主页可选宫格视图与左侧导航栏视图」，
/// 切换入口**只在设置页**、选择**记住**（落 Hive，见 `data/home_layout_prefs.dart`）。
///
/// 纯逻辑、无 Flutter 依赖 —— 判定集中在这里，页面只做渲染，
/// 免得「什么宽度、什么平台用侧栏」散在 build 里各写一遍。
library;

import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';

/// 主页布局形态。
enum HomeLayout {
  /// 图标磁贴铺满页面（默认形态）。
  grid('宫格视图', '图标磁贴铺满页面，适合一览全部功能'),

  /// 导航栏 + 内容区。**2026-10-11 起手机端也能用**：
  /// 贴左右 = 抽屉盖在内容上、贴上下 = 与桌面同款的横置导轨。
  sidebar('导航栏视图', '按分组列出全部服务，内容区显示数据一览');

  const HomeLayout(this.label, this.description);

  /// 设置页里的选项名。
  final String label;

  /// 设置页里的说明文案。
  final String description;

  /// 仅选择侧栏布局时，设置页才展示位置和自动收起控件。
  bool get showsSidebarSettings => this == HomeLayout.sidebar;

  /// 从落盘字符串还原（未知值 / null → 宫格，旧数据不会导致崩溃）。
  static HomeLayout fromName(String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return HomeLayout.grid;
  }
}

/// 桌面侧栏布局的最小可用宽度：桌面窄于它时回落到宫格。
///
/// **2026-10-10 由 900 降到 600**（用户裁定「B」：把「页面宫格⇄侧栏」与「顶栏宽⇄窄」
/// 两条线合成一条 ✓，此前 900/600 两段各变一次、用户看到的是两次形态切换 ✗）。
/// 判据仍是「侧栏 232 + 内容区」够不够用：600 时内容区 368，卡片退成单列但可用；
/// **挤的问题由 [homeSidebarAutoCollapseWidth] 那条线解决** —— 600~900 之间侧栏在、
/// 但自动收成 40 宽的窄轨，把地方让给内容。
const double homeSidebarMinWidth = 600;

/// 设置页与 CLI 共用的侧栏布局适用说明。
String get homeSidebarApplicabilityDescription =>
    '桌面端窗口宽度 ≥ ${homeSidebarMinWidth.toInt()} 逻辑像素时显示侧栏，'
    '更窄时回到宫格；移动端不受宽度限制，左右位置为抽屉，上下位置为横栏。';

/// 侧栏**自动收起**的宽度线：可用宽度窄于它时，侧栏自动收成窄轨（40 宽）。
///
/// 用户 2026-10-10：「加一个在 900 时，侧边栏自动收起的设置项，默认开启」——
/// 开关落在设置页「主页布局」卡里（`autoCollapseSidebar`，默认 true）。
/// 桌面没有手动选择时才跟随这条宽度线；移动端没有手动选择时默认收起。
const double homeSidebarAutoCollapseWidth = 900;

/// 设置页与 CLI 共用的自动收起说明。
String get homeSidebarAutoCollapseDescription =>
    '桌面侧栏在窗口宽度小于 ${homeSidebarAutoCollapseWidth.toInt()} 逻辑像素时自动收起，'
    '宽度恢复后自动展开，手动选择优先；移动端默认收起，不受此开关影响。';

/// 侧栏宽度（内容区 = 窗口宽 − 232 − 1px 分隔线）。
const double homeSidebarWidth = 232;

/// 是否采用左侧导航栏布局。
///
/// ## 口径（2026-10-11 改动 · 手机端抽屉那一轮）
///
/// 用户：「我希望**默认收起**，然后**位置可调**，当在**左右**时显示为**抽屉**，
/// 在**上下**就像 PC 端一样显示；唯一的改变就是把展开按钮放到导航栏里」。
///
/// 于是这条判据**不再要求桌面平台**：
///
/// | 平台 | 条件 | 形态 |
/// |---|---|---|
/// | 桌面 | 选了侧栏 **且** 宽 ≥ [homeSidebarMinWidth] (600) | **内联**（挤占内容区，与改造前逐值一致） |
/// | 手机 | 选了侧栏（**不看宽度**） | 贴左右 → **抽屉盖在内容上**；贴上下 → 与 PC 同款内联横轨 |
///
/// ⚠ 改动**只在手机侧**：桌面那三个条件一个字没变
/// （`home_layout_test.dart` 里"桌面宽窗口才用侧栏"那几条照旧绿）。
/// 600 那条线**只管 PC** —— 手机屏宽普遍 360~430，若也套这条线，
/// 抽屉就永远出不来（等于白做）。
bool homeUsesSidebarLayout({
  required HomeLayout layout,
  required bool desktop,
  required double width,
}) =>
    layout == HomeLayout.sidebar &&
    (desktop ? width >= homeSidebarMinWidth : true);

/// 侧栏此刻该**盖在内容上**（手机端贴左右时的抽屉形态），而不是挤占内容区。
///
/// 用户口径见 [homeUsesSidebarLayout]：**只在手机 + 贴左右**时成立。
/// 贴上下时"就像 PC 端一样显示"（内联横轨），所以这里返回 false。
///
/// ⚠ 单独抽成函数（而不是在 `home_screen` 里现算）：
/// PC 与手机的分支判据只留这一处出处，将来加平板档位也只改这里。
bool homeSidebarAsOverlay({
  required HomeSidebarSide side,
  required bool desktop,
}) => !desktop && !side.isHorizontal;


/// 平台名 → 是否桌面（windows / macOS / linux）。
bool homeDesktopPlatform(String platformName) {
  switch (platformName.toLowerCase()) {
    case 'windows':
    case 'macos':
    case 'linux':
      return true;
    default:
      return false;
  }
}


