/// 侧栏视图里两张**区域卡片**的**毛玻璃开关**口径（侧栏一个、内容区一个）。
///
/// 用户 2026-10-11：「我希望背景图本身可以设置毛玻璃效果，然后**内容卡片还可以
/// 独立设置**毛玻璃效果」；当面拍板：
/// - 强度用**滑杆**（0 = 关），背景一张、卡片一张，**各自独立**；
/// - 「内容卡片」= §44 侧栏视图那张区域卡（`CardFrame`），**侧栏卡片同样给一个开关**
///   （与既有「侧栏卡片阴影 / 内容卡片阴影」成对）；
/// - ⚠ 卡片要毛玻璃就必须**半透明**，而半透明会让卡片上的文字对比度**随背景图变化**
///   —— 所以**底色不透明度有下限**（浅 `0.65` / 深 `0.70`，算账见
///   `lib/design/glass.dart` 的文件头）。这是本轮唯一一处**故意偏离**
///   「卡片保持不透明」那条既有口径的地方，且**只在开关打开时生效**。
///
/// 纯逻辑、无 Flutter 依赖：模糊强度的取值 / 夹取只在 `lib/design/glass.dart`，
/// 开关的目标枚举在这里（与 `home_card_shadow.dart` 同一套路）。
library;

/// 卡片毛玻璃的**默认开关** —— 两块**默认都关**。
///
/// ⚠ 必须是 false：关着才是「卡片不透明、与改造前逐像素一致」那条老口径；
/// 打开是用户显式选择的观感（对比度从此依赖背景图）。
const bool kCardGlassDefault = false;

/// 是否可以调节两个区域共用的模糊强度，仅取决于已保存的开关。
bool canAdjustHomeCardGlassBlur({required bool sidebar, required bool content}) =>
    sidebar || content;

/// 毛玻璃开关作用在哪张区域卡上。
///
/// 这两个都是「各自独立」的：与阴影那两个开关一样，两块互不影响。
enum HomeCardGlassTarget {
  /// 左侧导航栏那张卡。
  sidebar('侧栏卡片毛玻璃', '左侧导航栏那张卡磨砂化'),

  /// 右侧内容区那张卡。
  content('内容卡片毛玻璃', '右侧内容区那张卡磨砂化');

  const HomeCardGlassTarget(this.label, this.description);

  /// 设置页里的选项名。
  final String label;

  /// 设置页里的说明文案。
  final String description;
}
