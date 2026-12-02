/// 自定义背景的**纯逻辑**（解析 / 夹取 / 优先级）—— 不碰 Hive，也不碰 Flutter 的树。
///
/// 口径全文见 `docs/agents/51-自定义背景与主题色.md`；用户拍板原话在
/// `docs/待办细化-2026-10-11.md` ⑥。
///
/// 四项偏好（共用存储见 app_background_storage.dart）：
/// | 项 | 说明 |
/// |---|---|
/// | [appImagePath] | 全应用那一张（垫在卡片下）；空 = 不铺背景 |
/// | [splashImagePath] | 开屏那一张；**空 = 跟随应用背景** |
/// | [overlayAlpha] | 遮罩不透明度覆盖值；`null` = 跟随亮度默认档（浅 0.85 / 深 0.88）|
/// | [blur] | 背景图自身的模糊强度（0 = 关） |
library;

import 'package:smarter_jxufe/design/glass_values.dart';

/// 遮罩默认不透明度 · **浅色档**（用户 2026-10-11 拍板的口径：默认 85%）。
///
/// 语义 = 「遮罩盖住多少」：0.85 → 背景图只剩 15% 透出来，
/// 于是页面边缘是一层"带纹理的白"，正文/次级文字压在它上面仍然读得清。
const double kAppBackgroundOverlayDefaultLight = 0.85;

/// 遮罩默认不透明度 · **深色档**（**单独一档**，用户 2026-10-11 拍板：
/// 「深色下的默认值单独一档」）。
///
/// 取 **0.88**（比浅色那一档再压 3 个点）：同一张照片在深底上透出来比在浅底上
/// **更扎眼**（浅色是"给白底加一点纹理"，深色是"深底上浮起一片亮"），
/// 所以深色的默认档更沉一点。两档各自是独立常量 —— 改深色不会连坐浅色。
const double kAppBackgroundOverlayDefaultDark = 0.88;

/// 遮罩可调下限。
///
/// ⚠ **不是随手取的 0**：遮罩是页面底上唯一那层"保对比度"的东西，正文
/// （浅色 `onSurface` / 深色 `#EBEBEB`）压在「遮罩 + 最坏情况下的背景图」上
/// 仍要过 WCAG AA（4.5:1）：
/// - 浅色最坏（背景图纯黑）：遮罩 = 白 `@ a` → 底 = `255a`，解得 **a ≥ 0.537**；
/// - 深色最坏（背景图纯白）：遮罩 = `#121212 @ a` → 底 = `18a + 255(1−a)`，解得 **a ≥ 0.624**。
///
/// 取两者上整 **0.65**（对 0.01 步长的滑杆，落在刻度上）。再往下拖正文就会掉到
/// AA 以下 —— 那时"换个背景"换来的是"读不清"，不是本次要的东西。
const double kAppBackgroundOverlayMin = 0.65;

/// 遮罩可调上限 = **1.0**（= 遮罩全不透明，背景图完全看不见）。
///
/// 保留这一档是有用的：想"先留着图、暂时不想看见"时拖到底即可，
/// 不必去按「清除」（清除会把选过的路径丢掉）。
const double kAppBackgroundOverlayMax = 1.0;

/// 滑杆步长（每 1% 一格）。
const double kAppBackgroundOverlayStep = 0.01;
/// 夹取遮罩值（盘上脏数据 / 滑杆越界都走这里；NaN / 无穷 → 浅色默认档）。
double clampAppBackgroundOverlay(double value) {
  if (value.isNaN || value.isInfinite) return kAppBackgroundOverlayDefaultLight;
  return value.clamp(kAppBackgroundOverlayMin, kAppBackgroundOverlayMax);
}

/// 背景偏好四项（不可变）。
class BackgroundPrefs {
  const BackgroundPrefs({
    this.appImagePath,
    this.splashImagePath,
    this.overlayAlpha,
    this.blur = kBackgroundBlurDefault,
  });

  /// 默认：什么都不铺（= 改造前的纯色观感）。
  static const BackgroundPrefs none = BackgroundPrefs();

  /// 全应用背景图（**本机绝对路径**；null = 不铺）。
  final String? appImagePath;

  /// 开屏背景图（null = 跟随 [appImagePath]）。
  final String? splashImagePath;

  /// 遮罩不透明度的**用户覆盖值**（null = 用当前亮度的默认档）。
  final double? overlayAlpha;

  /// 背景图**自身的模糊强度**（σ；`0` = 关，见 `lib/design/glass.dart`）。
  ///
  /// 用户 2026-10-11 追加：「背景图本身可以设置毛玻璃效果」。**默认 0** ——
  /// 没动过这一项时与改造前逐像素一致。
  final double blur;

  /// 铺了全应用背景图。
  ///
  /// ⚠ 判据是**归一后**的（trim）：盘上只剩空白/空串一律当"没设"
  /// （与 [parseBackgroundImagePath] 同口径 —— 否则一个 `'   '` 会把开屏那张图顶掉）。
  bool get hasAppImage => (appImagePath ?? '').trim().isNotEmpty;

  /// 单独设了开屏背景图（口径同上）。
  bool get hasSplashImage => (splashImagePath ?? '').trim().isNotEmpty;

  /// 两张里至少设了一张（决定"遮罩滑杆"那一行要不要压暗）。
  bool get hasAnyImage => hasAppImage || hasSplashImage;

  /// 当前亮度下**实际用**的遮罩不透明度（覆盖值已夹取）。
  double overlayAlphaFor({required bool dark}) {
    final override = overlayAlpha;
    if (override == null) {
      return dark
          ? kAppBackgroundOverlayDefaultDark
          : kAppBackgroundOverlayDefaultLight;
    }
    return clampAppBackgroundOverlay(override);
  }

  /// 是否用的是「跟随亮度默认档」（设置页要显示"默认"而不是一个被改过的数）。
  bool get usesDefaultOverlayAlpha => overlayAlpha == null;

  /// 背景图要不要糊（`blur > 0`）。
  bool get blursImage => clampGlassBlur(blur) > 0;

  /// 换一项（其余照旧）。
  BackgroundPrefs copyWith({
    String? appImagePath,
    String? splashImagePath,
    double? overlayAlpha,
    double? blur,
    bool clearAppImage = false,
    bool clearSplashImage = false,
    bool clearOverlayAlpha = false,
  }) => BackgroundPrefs(
    appImagePath: clearAppImage ? null : (appImagePath ?? this.appImagePath),
    splashImagePath: clearSplashImage
        ? null
        : (splashImagePath ?? this.splashImagePath),
    overlayAlpha: clearOverlayAlpha
        ? null
        : (overlayAlpha ?? this.overlayAlpha),
    blur: blur ?? this.blur,
  );

  @override
  bool operator ==(Object other) =>
      other is BackgroundPrefs &&
      other.appImagePath == appImagePath &&
      other.splashImagePath == splashImagePath &&
      other.overlayAlpha == overlayAlpha &&
      other.blur == blur;

  @override
  int get hashCode =>
      Object.hash(appImagePath, splashImagePath, overlayAlpha, blur);

  @override
  String toString() =>
      'BackgroundPrefs(app: $appImagePath, splash: $splashImagePath, '
      'overlay: $overlayAlpha, blur: $blur)';
}

/// 盘上的路径文本 → 归一（去掉首尾空白；空串一律当"没设"）。
///
/// ⚠ 用户选了文件之后我们**只存这个字符串**（不复制文件、不进仓库）——
/// 见 `docs/agents/51-自定义背景与主题色.md` 的「存哪」。
String? parseBackgroundImagePath(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

/// 盘上的遮罩文本 → 覆盖值（空 / 认不出 / NaN → `null` = 跟随默认档）。
///
/// 越界一律**夹回**（[clampAppBackgroundOverlay]）—— 盘上脏值不许把界面带坏。
double? parseBackgroundOverlayAlpha(String? raw) {
  if (raw == null) return null;
  final value = double.tryParse(raw.trim());
  if (value == null || value.isNaN || value.isInfinite) return null;
  return clampAppBackgroundOverlay(value);
}

/// 遮罩覆盖值 → 盘上文本（两位小数，够 0.01 的步长）。
String formatBackgroundOverlayAlpha(double value) =>
    clampAppBackgroundOverlay(value).toStringAsFixed(2);

/// 开屏页那张图从哪儿来。
enum SplashBackgroundSource {
  /// 单独设了开屏图 → 画它。
  splashImage,

  /// 开屏留空、应用设了 → **跟随应用背景**（由全局背景层画，开屏自己不再画，
  /// 否则遮罩会叠两次）。
  inheritedAppImage,

  /// 两张都没设 → **回落现有图书馆插画**（页面上只剩插画，与改造前一致）。
  none,
}

/// 开屏背景的**最终落点**（纯逻辑，守卫直接调它断言三个状态）。
class SplashBackgroundPlan {
  const SplashBackgroundPlan(this.source, this.imagePath);

  /// 来源。
  final SplashBackgroundSource source;

  /// 开屏**自己**要画的那张图（[SplashBackgroundSource.splashImage] 才有值）。
  final String? imagePath;

  /// 开屏自己要不要画背景层。
  bool get drawsOwnLayer => source == SplashBackgroundSource.splashImage;

  @override
  bool operator ==(Object other) =>
      other is SplashBackgroundPlan &&
      other.source == source &&
      other.imagePath == imagePath;

  @override
  int get hashCode => Object.hash(source, imagePath);

  @override
  String toString() => 'SplashBackgroundPlan(${source.name}, $imagePath)';
}

/// 优先级（用户 2026-10-11 拍板）：
/// **单独设了开屏图 → 用开屏图；开屏留空 → 跟随应用背景；两张都没设 → 回落到插画。**
SplashBackgroundPlan splashBackgroundPlan(BackgroundPrefs prefs) {
  if (prefs.hasSplashImage) {
    return SplashBackgroundPlan(
      SplashBackgroundSource.splashImage,
      prefs.splashImagePath,
    );
  }
  if (prefs.hasAppImage) {
    return const SplashBackgroundPlan(
      SplashBackgroundSource.inheritedAppImage,
      null,
    );
  }
  return const SplashBackgroundPlan(SplashBackgroundSource.none, null);
}
