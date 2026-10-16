/// **全应用背景图**（垫在卡片下 · 2026-10-11 立）。
///
/// 用户 2026-10-11 拍板（`docs/待办细化-2026-10-11.md` ⑥）：
/// **背景图垫在卡片下，背景图上盖一层可调不透明度的白色（浅色）/ 黑灰（深色）**，
/// 默认 85%；**卡片保持不透明** —— 卡片颜色不变、文字对比度完全不变，
/// 背景只在卡片缝里与页面边缘露出来。
///
/// ## 唯一实现（页面里不要再拼一套）
/// | 件 | 作用 |
/// |---|---|
/// | [AppBackgroundLayer] | 全局那一层（图 + 遮罩 + 把页面包在上面），挂在 `main.dart` 的 `MaterialApp.builder` 里 |
/// | [AppBackgroundImage] | 只有"图 + 遮罩"两笔（开屏页自己那一张也用它） |
/// | [AppBackgroundScope] / [appBackgroundActive] | 「现在铺没铺背景」——页面底 / 卡片缝那层据此**让位** |
/// | [appBackgroundOverlayDefault] / [kAppBackgroundOverlayMin] … | 遮罩档位（**可测常量**，不许内联到页面里） |
///
/// ## 四条硬口径（都踩过 / 都会被守卫钉住）
/// 1. **页面底要让位**：`Scaffold` 恒铺不透明的 `scaffoldBackgroundColor`，所以铺了
///    背景时 `main.dart` 会给主题套一层
///    `appThemeWithTransparentScaffold`（见 `app_theme.dart`）；卡片自己的底色
///    （`app_card.dart` 的 `appCardColorOf`）**一个字不改**，于是卡片仍然完全不透明。
/// 2. **不许在「有图 / 没图」之间换子树**（§44.4 ② 那条教训的同一族）：
///    [AppBackgroundLayer] 与 [AppBackgroundImage] **恒返回同一个组件类型与子件数**
///    —— 少了这一条，拨一次开关就会把整棵 `Navigator`（或开屏页的 State，
///    连带重跑一遍自动登录）重新挂载。
/// 3. **遮罩不透明度是常量 + 可调覆盖**：默认档按亮度分两档（浅色
///    [kAppBackgroundOverlayDefaultLight] / 深色 [kAppBackgroundOverlayDefaultDark]），
///    用户可调范围 [kAppBackgroundOverlayMin] ~ [kAppBackgroundOverlayMax]。
///    ⚠ 这套主题对**透明度**极敏感（§44.2 记着「阴影 alpha 调到 .14 就逐像素测不到」），
///    所以下限不是随手取的 —— 见 [kAppBackgroundOverlayMin] 的算账。
/// 4. **标题栏不铺背景**（Windows 那条自绘栏，§43）：背景层挂在
///    `AppWindowChrome` 的**内容区**里（标题栏是它的兄弟），几何上报不受影响。
///
/// ## 背景图存哪
/// **存用户自己选的本机文件路径**（Hive 里一个字符串），**绝不复制进仓库 / 资源目录**
/// （隐私守卫 + 体量）。文件没了 / 读不出来 → [AppBackgroundImage] 不画（页面照旧）。
library;

import 'dart:io';

import 'package:flutter/material.dart';

import 'app_ladder.dart';
import 'glass.dart';

// ── 遮罩档位（可测常量） ─────────────────────────────────────────────────────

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

/// 当前亮度下的默认遮罩档（浅色 [kAppBackgroundOverlayDefaultLight] /
/// 深色 [kAppBackgroundOverlayDefaultDark]）。
double appBackgroundOverlayDefault(Brightness brightness) =>
    brightness == Brightness.dark
    ? kAppBackgroundOverlayDefaultDark
    : kAppBackgroundOverlayDefaultLight;

/// 夹取遮罩值（盘上脏数据 / 滑杆越界都走这里；NaN / 无穷 → 浅色默认档）。
double clampAppBackgroundOverlay(double value) {
  if (value.isNaN || value.isInfinite) return kAppBackgroundOverlayDefaultLight;
  return value.clamp(kAppBackgroundOverlayMin, kAppBackgroundOverlayMax);
}

/// 遮罩本色：浅色**纯白** / 深色**中性黑灰**（`#121212`，R=G=B）。
///
/// ⚠ 深色那档刻意用 [AppLadder.darkSurface] 而不是"半透明黑"：它要同时满足
/// ① 与 §3「纯白」口径同族（中性、不着色，不从 primary 派生）；
/// ② 落在背景图上时"往页面底那个方向压"，深色下页面底本来就是 `#121212`。
Color appBackgroundOverlayColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppLadder.darkSurface
    : AppLadder.lightSurface;

/// 遮罩那层的 Key（守卫按它读**实际画出来的**不透明度）。
const Key appBackgroundOverlayKey = Key('appBackgroundOverlay');

/// 背景图那层的 Key（守卫按它读路径 / `fit`）。
const Key appBackgroundImageKey = Key('appBackgroundImage');

/// 背景图**最大解码宽**（物理像素）。
///
/// ⚠ 没有这个上限会出事：手机随手拍的 4000×3000 照片全解约 **48 MB 像素**，
/// 而背景铺满一屏根本用不到那么大（§42.8 对开屏那张图是同一条教训）。
/// 2560 够覆盖「1500 逻辑宽 × 1.5 dpr」这类桌面档，也比一张原图小一个数量级。
const int kAppBackgroundMaxDecodeWidth = 2560;

/// 本窗口下背景图该按多宽解码（物理像素；拿不到 `MediaQuery` → 用封顶值）。
///
/// 逻辑宽 × dpr = 这块屏真正要画的像素宽，再夹进 [kAppBackgroundMaxDecodeWidth]。
int appBackgroundDecodeWidth(BuildContext context) {
  final mq = MediaQuery.maybeOf(context);
  if (mq == null) return kAppBackgroundMaxDecodeWidth;
  final pixels = (mq.size.width * mq.devicePixelRatio).round();
  if (pixels <= 0) return kAppBackgroundMaxDecodeWidth;
  return pixels.clamp(1, kAppBackgroundMaxDecodeWidth);
}

/// 背景图的 `ImageProvider` —— **唯一出处**（控件与测试的预缓存都必须走它）。
///
/// ⚠ [decodeWidth] 会进 `ImageCache` 的 key：两处不一致就会**重复解码**
/// （在测试里表现为"图根本没画出来"——预缓存的那一份不是控件要的那一份，
/// 而控件那一份落在假异步区里永远解不出来）。
ImageProvider appBackgroundImageProvider(
  String path, {
  required int decodeWidth,
}) => ResizeImage(
  FileImage(File(path)),
  width: decodeWidth,
  allowUpscaling: false,
);

// ── 「现在铺没铺背景」 ─────────────────────────────────────────────────────

/// 把「铺了背景图」这件事往下传（页面底 / 卡片缝那层据此让位）。
///
/// ⚠ 它挂在 `MaterialApp.builder` 里、**在 `Navigator` 之上**，
/// 所以任何页面、任何弹层都能 `context` 查到（守卫见
/// `test/app_background_test.dart`「Scope 在 Navigator 之上」）。
class AppBackgroundScope extends InheritedWidget {
  const AppBackgroundScope({
    super.key,
    required this.active,
    required super.child,
  });

  /// 此刻是否铺了背景图。
  final bool active;

  /// 最近一层 Scope 的取值；**没有 Scope（单测 / 别处单独用某个页面）→ false**。
  static bool activeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AppBackgroundScope>()
          ?.active ??
      false;

  @override
  bool updateShouldNotify(AppBackgroundScope oldWidget) =>
      oldWidget.active != active;
}

/// 此刻是否铺了背景图（= 页面底要让位、卡片缝那层要透明）。
bool appBackgroundActive(BuildContext context) =>
    AppBackgroundScope.activeOf(context);

// ── 背景层 ──────────────────────────────────────────────────────────────────

/// 「背景图 + 遮罩」两笔（**不含** `child`：开屏页那一张也用它，所以拆开）。
///
/// [imagePath] 为空 / 文件读不出来 → **整层等于没画**（图不画、遮罩取全透明）：
/// 没有图就没有"背景"，页面底照旧不透明，用户看到的是纯色
/// （这正是"关掉背景图 = 与改造前逐像素一致"的那一档）。
class AppBackgroundImage extends StatelessWidget {
  const AppBackgroundImage({
    super.key,
    required this.imagePath,
    required this.overlayAlpha,
    this.blur = kBackgroundBlurDefault,
  });

  /// 用户选的**本机绝对路径**；null / 空串 = 不铺。
  final String? imagePath;

  /// 遮罩不透明度（0~1，调用方已夹取）。
  final double overlayAlpha;

  /// **背景图自身的模糊强度**（σ；0 = 关 · 用户 2026-10-11 追加的「背景图毛玻璃」）。
  ///
  /// ⚠ 默认 0：没动过这一项时与改造前逐像素一致（[blurSelf] 在 σ = 0 时
  /// `enabled: false`，**不换组件类型**、也不加图层）。
  final double blur;

  @override
  Widget build(BuildContext context) {
    final path = imagePath;
    final hasImage = path != null && path.trim().isNotEmpty;
    // ⚠ 恒返回同一个组件类型（`Stack`）与**同样两格** —— 见文件头第 2 条。
    // 第一格：图（没图时给一个零尺寸占位，位置不挪）。
    // 第二格：遮罩（**没图时取全透明**：那 15% 透出来的"窗底"会毁掉逐像素一致）。
    return Stack(
      fit: StackFit.expand,
      children: [
        if (hasImage)
          // 背景图毛玻璃：糊的是**这张图自己**（不是背后的东西，见 `glass.dart`）。
          blurSelf(
            sigma: blur,
            child: Image(
              key: appBackgroundImageKey,
              // ⚠ 按屏幕需要的宽度解码（别把一张 12 MP 的照片整张解进内存）。
              image: appBackgroundImageProvider(
                path,
                decodeWidth: appBackgroundDecodeWidth(context),
              ),
              // `cover`：铺满整窗、按需要裁 —— 背景图不该留白边。
              fit: BoxFit.cover,
              // 换图时不要闪一下空帧（设置页里连着换两张会看到）。
              gaplessPlayback: true,
              // 用户把文件删了 / 换了盘符：**不画就行**，绝不抛到界面上。
              errorBuilder: (context, error, stackTrace) =>
                  const SizedBox.shrink(),
            ),
          )
        else
          const SizedBox.shrink(),
        ColoredBox(
          key: appBackgroundOverlayKey,
          color: hasImage
              ? appBackgroundOverlayColor(context).withValues(alpha: overlayAlpha)
              : const Color(0x00000000),
        ),
      ],
    );
  }
}

/// 给**一块区域**铺背景（图在下、`child` 在上）。
///
/// [imagePath] 为空 → 整层等于没画（[AppBackgroundImage] 那两格都不出墨），
/// 但**子树不换**（恒是同一个 `Stack`）：开屏页那一层必须这样 ——
/// 换子树会把 `State` 重新挂载，`initState` 里那趟自动登录会**再跑一遍**。
class AppBackgroundArea extends StatelessWidget {
  const AppBackgroundArea({
    super.key,
    required this.imagePath,
    required this.overlayAlpha,
    this.blur = kBackgroundBlurDefault,
    required this.child,
  });

  /// 本机绝对路径；null / 空 = 不铺。
  final String? imagePath;

  /// 遮罩不透明度（0~1，调用方已夹取）。
  final double overlayAlpha;

  /// 背景图模糊强度（σ；0 = 关）。
  final double blur;

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // ⚠ 恒占一格（`Positioned.fill`）：`Stack` 是按**位置**对孩子的，
      // 少一格会把页面从 index 1 挪到 index 0 → 类型对不上 → 整棵重挂。
      Positioned.fill(
        child: AppBackgroundImage(
          imagePath: imagePath,
          overlayAlpha: overlayAlpha,
          blur: blur,
        ),
      ),
      child,
    ],
  );
}

/// **全局背景层**：把 `child` 包在一层"图 + 遮罩"之上（背景在下、页面在上）。
///
/// 挂点 = `main.dart` 的 `MaterialApp.builder` → `AppWindowChrome` 的**内容区**：
/// - 在 `Navigator` **之上**（所以任何页面都在它上面）；
/// - 在标题栏**之下**（所以顶部那条自绘栏不会被铺上背景，§43 的几何上报不受影响）。
///
/// ⚠ [imagePath] 为空时**仍然返回同一个 `Stack`**（背景那格是一个零尺寸的
/// `SizedBox`）：只换"背景那格画不画"，**不换子树**——否则拨一次背景开关，
/// 整棵 `Navigator` 会重新挂载（当前页面、滚动位置、输入框内容全丢）。守卫见
/// `test/app_background_test.dart`「开关背景不许把 Navigator 换掉」。
class AppBackgroundLayer extends StatelessWidget {
  const AppBackgroundLayer({
    super.key,
    required this.imagePath,
    required this.overlayAlpha,
    this.blur = kBackgroundBlurDefault,
    required this.child,
  });

  /// 全应用那一张（本机绝对路径；null = 不铺）。
  final String? imagePath;

  /// 遮罩不透明度（0~1，调用方已夹取）。
  final double overlayAlpha;

  /// 背景图模糊强度（σ；0 = 关）。
  final double blur;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = imagePath != null && imagePath!.trim().isNotEmpty;
    return AppBackgroundArea(
      imagePath: imagePath,
      overlayAlpha: overlayAlpha,
      blur: blur,
      // Scope 也在 `Navigator` 之上：页面里的 `CardFrameBackdrop` /
      // `HomeSidebar` 据此把"页面底那层"让出去。
      child: AppBackgroundScope(active: active, child: child),
    );
  }
}
