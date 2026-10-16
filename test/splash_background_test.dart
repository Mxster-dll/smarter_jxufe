/// **开屏背景三态**的守卫（2026-10-11 · 用户 ⑥ 拍板的优先级链）。
///
/// 三个状态各一条断言：
/// 1. **单独设了开屏图** → 用开屏图（这一页自己画）；
/// 2. **开屏留空、应用设了** → 跟随应用背景（这一页**自己不画**，交给全局背景层）；
/// 3. **两张都没设** → 回落现有图书馆插画（页面上不画任何背景）。
///
/// 被测件 = `splash_screen.dart` 的 `splashBackgroundArea`（**唯一出处**：
/// 「画不画 / 画哪张」的判据只有它一处，`SplashScreen` 只是把它套在 `Scaffold.body` 上）。
///
/// ⚠ 为什么不在本文件里 pump 真 `SplashScreen`：它 `initState` 就开跑自动登录
/// （Hive + 网络 + `path_provider`），在 widget 测试里既慢又会留 MissingPluginException
/// 噪音；而"画哪一层背景"这件事与登录无关 —— 拿 `splashBackgroundArea` 单独量最准。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/features/splash/presentation/splash_screen.dart';

/// 开屏页那张背景图在树里画出来了吗？画的是哪一张？
///
/// 返回 `null` = 没画（= 页面上只剩插画 / 或者交给全局那层）。
String? drawnSplashImage(WidgetTester tester) {
  final found = find.byKey(appBackgroundImageKey);
  if (found.evaluate().isEmpty) return null;
  final image = tester.widget<Image>(found);
  final provider = image.image;
  // 控件的 provider = `ResizeImage(FileImage(...))`（见 `appBackgroundImageProvider`）。
  final inner = provider is ResizeImage ? provider.imageProvider : provider;
  return inner is FileImage ? inner.file.path : inner.toString();
}

/// 遮罩那层**实际**画出来的不透明度（没图时应当是 0 = 全透明）。
double drawnOverlayAlpha(WidgetTester tester) => tester
    .widget<ColoredBox>(find.byKey(appBackgroundOverlayKey))
    .color
    .a;

Future<void> pumpSplashBackground(
  WidgetTester tester, {
  required BackgroundPrefs prefs,
  Brightness brightness = Brightness.light,
  Widget child = const SizedBox.expand(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark ? appDarkTheme : appLightTheme,
      home: Scaffold(
        body: splashBackgroundArea(
          prefs: prefs,
          brightness: brightness,
          child: child,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  const appImage = r'C:\pics\app-background.png';
  const splashImage = r'C:\pics\splash-background.png';

  group('开屏背景三态（★ 用户拍板的优先级链）', () {
    testWidgets('① 单独设了开屏图 → 用开屏图（这一页自己画）', (tester) async {
      await pumpSplashBackground(
        tester,
        prefs: const BackgroundPrefs(
          appImagePath: appImage,
          splashImagePath: splashImage,
        ),
      );
      expect(
        drawnSplashImage(tester),
        splashImage,
        reason: '单独设过开屏图就必须用它（不许被"应用那张"顶掉）',
      );
      expect(
        drawnOverlayAlpha(tester),
        kAppBackgroundOverlayDefaultLight,
        reason: '开屏这一层也要盖遮罩（不然正文压在照片上读不清）',
      );
    });

    testWidgets('② 开屏留空、应用设了 → **跟随应用背景**（这一页自己不画）', (tester) async {
      await pumpSplashBackground(
        tester,
        prefs: const BackgroundPrefs(appImagePath: appImage),
      );
      expect(
        drawnSplashImage(tester),
        isNull,
        reason: '跟随 = 全局背景层那一张；这一页再画一次会把遮罩叠两遍（≈0.98，图全糊）',
      );
      expect(
        drawnOverlayAlpha(tester),
        0,
        reason: '没画图就不许上遮罩（那 0.15 的"窗底"会毁掉逐像素一致）',
      );
      // 子树仍然在（恒同一个 Stack）：换组件类型会把本页 State 重挂、自动登录重跑。
      expect(find.byType(Stack), findsWidgets);
    });

    testWidgets('③ 两张都没设 → 回落现有图书馆插画（页面上不画任何背景）', (tester) async {
      await pumpSplashBackground(tester, prefs: BackgroundPrefs.none);
      expect(drawnSplashImage(tester), isNull);
      expect(drawnOverlayAlpha(tester), 0);
      expect(find.byType(Stack), findsWidgets);
      // 空白 / 只有空格也算"没设"（盘上脏值不许把插画顶掉）。
      await pumpSplashBackground(
        tester,
        prefs: const BackgroundPrefs(
          appImagePath: '   ',
          splashImagePath: '',
        ),
      );
      expect(drawnSplashImage(tester), isNull);
    });

    testWidgets('开屏页的内容（插画那件）照旧画在这一层之上', (tester) async {
      await pumpSplashBackground(
        tester,
        prefs: BackgroundPrefs.none,
        child: const Text('插画位置', textDirection: TextDirection.ltr),
      );
      expect(find.text('插画位置'), findsOneWidget);
    });

    testWidgets('深色下遮罩用深色那一档（默认 0.88）', (tester) async {
      await pumpSplashBackground(
        tester,
        prefs: const BackgroundPrefs(splashImagePath: splashImage),
        brightness: Brightness.dark,
      );
      expect(
        drawnOverlayAlpha(tester),
        kAppBackgroundOverlayDefaultDark,
        reason: '深色默认值单独一档',
      );
    });
  });
}
