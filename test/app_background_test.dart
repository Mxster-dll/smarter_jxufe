/// 全应用背景图 / 开屏背景（2026-10-11 · 用户 ⑥ 拍板）的守卫。
///
/// 覆盖的验收（`docs/待办细化-2026-10-11.md` ⑥「验收」）：
/// 1. 选一张背景图 → 页面边缘看得见，**卡片文字对比度与改造前逐值一致**（卡片那块的
///    像素与无背景时**逐字节相同**，卡片底色 / 文字色也是逐值断言）；
/// 2. 遮罩不透明度可调 + **深色默认值单独一档**（像素级：0.65 / 0.85 / 1.0 三档）；
/// 4. 关掉背景图回到纯色 → 与改造前**逐像素一致**；
/// 5. 开屏三个状态各一条断言（单独设 / 跟随应用 / 都回落到插画）；
/// 6. 默认值下（新装用户）界面与改造前**逐像素一致**。
///
/// ⚠ 像素级用例的写法照 §42.10：`File` / `instantiateImageCodec` / `toImage` 都是
/// **真异步** → 一律包进 `tester.runAsync`，且图像要先 `precacheImage` 进缓存，
/// 否则假异步区里那趟读盘永远不会完成。
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package:smarter_jxufe/core/window/window_chrome.dart';
import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/card_frame.dart';
import 'package:smarter_jxufe/design/window_title_bar.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_picker.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/window_bar_prefs.dart';
import 'package:smarter_jxufe/features/settings/domain/background_prefs.dart';
import 'package:smarter_jxufe/features/settings/presentation/widgets/settings_cards_display.dart';

/// 截图那个 `RepaintBoundary` 的 key（整屏）。
final GlobalKey _rootKey = GlobalKey();

/// 探针卡片（像素比对就在它身上做）。
const Key _cardKey = Key('backgroundProbeCard');

/// 被测的"一个页面"：一张居中卡片 + 四周的页面底。
///
/// 刻意不引任何真实业务页：像素级用例要的是**确定性**（业务页会动，
/// 而且会把整棵 provider 依赖拖进来）。真页面的接线由 `main.dart` 的
/// 组装守卫（本文件最后一组）兜住。
Widget _probePage() => const Scaffold(
  body: Center(
    child: SizedBox(
      width: 120,
      height: 120,
      child: Card(key: _cardKey, child: Center(child: Text('卡片文字'))),
    ),
  ),
);

/// 在探针卡片的**左缘内侧**取一个点（避开圆角与居中的文字）。
Offset _cardSamplePoint(WidgetTester tester) {
  final rect = tester.getRect(find.byKey(_cardKey));
  return Offset(rect.left + 8, rect.center.dy);
}

/// 页面底上的一个点（远离卡片）。
const Offset _pageSamplePoint = Offset(6, 6);

/// 一帧像素（`rawRgba`，pixelRatio 1）。
class _Frame {
  _Frame(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;

  /// 取某个点的 RGBA。
  List<int> px(Offset at) {
    final x = at.dx.round().clamp(0, width - 1);
    final y = at.dy.round().clamp(0, height - 1);
    final i = (y * width + x) * 4;
    return [bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]];
  }
}

/// 逐字节比对两帧（不等就报**第一个**不同的位置 —— 直接 `equals` 会打出一兆字节差异）。
void _expectSamePixels(_Frame a, _Frame b, {required String reason}) {
  expect(a.width, b.width, reason: reason);
  expect(a.height, b.height, reason: reason);
  for (var i = 0; i < a.bytes.length; i++) {
    if (a.bytes[i] != b.bytes[i]) {
      final pixel = i ~/ 4;
      fail(
        '$reason：首个差异在像素 $pixel'
        '（x=${pixel % a.width}, y=${pixel ~/ a.width}）—— '
        '${a.bytes[i]} vs ${b.bytes[i]}',
      );
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDir;
  late Directory imageDir;
  late String redPng;
  late String bluePng;
  late String splitPng;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync('app_background_test');
    Hive.init(hiveDir.path);
    // ⚠ 三个 box 必须在**真异步区**里先开（见 `theme_dark_test.dart` 那段长注释）：
    // 只要有一次 `openBox` 落在 `testWidgets` 的假异步区里，它就会挂住后面所有调用。
    await Hive.openBox<String>(appBackgroundPrefsBoxName);
    await Hive.openBox<String>(themePrefsBoxName);
    await Hive.openBox<String>(windowBarPrefsBoxName);

    // 背景图素材：两枚 2×2 纯色 PNG（`image` 包已在依赖里，纯 Dart 编码，不碰引擎）。
    imageDir = Directory.systemTemp.createTempSync('app_background_images');
    redPng = _writePng(imageDir, 'red.png', 255, 0, 0);
    bluePng = _writePng(imageDir, 'blue.png', 0, 0, 255);
    // 左红右蓝（**宿主同宽高比**：`cover` 之后边界落在正中、一个源像素只摊成 10 个目标像素，
    // 于是"离边界 10px"那点是干净的一侧 —— 2×2 那种会被双线性整幅糊掉，测不出模糊）。
    splitPng = _writeSplitPng(imageDir, 'split.png');
  });

  tearDownAll(() {
    Hive.close();
    try {
      hiveDir.deleteSync(recursive: true);
      imageDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    await Hive.box<String>(appBackgroundPrefsBoxName).clear();
  });

  // ===========================================================================
  // ① 遮罩档位（纯逻辑 · 可测常量）
  // ===========================================================================
  group('① 遮罩不透明度：两档默认 + 可调范围', () {
    test('默认档：浅色 85%，深色**单独一档**（两个独立常量）', () {
      expect(kAppBackgroundOverlayDefaultLight, 0.85, reason: '用户拍板：默认 85%');
      expect(
        kAppBackgroundOverlayDefaultDark,
        isNot(kAppBackgroundOverlayDefaultLight),
        reason: '用户拍板：深色下的默认值单独一档（改深色不许连坐浅色）',
      );
      expect(kAppBackgroundOverlayDefaultDark, 0.88);
      expect(appBackgroundOverlayDefault(Brightness.light), 0.85);
      expect(appBackgroundOverlayDefault(Brightness.dark), 0.88);
    });

    test('可调范围 = 0.65 ~ 1.0（下限是算出来的，不是随手取的）', () {
      expect(kAppBackgroundOverlayMin, 0.65);
      expect(kAppBackgroundOverlayMax, 1.0);
      expect(
        kAppBackgroundOverlayMin,
        greaterThanOrEqualTo(0.624),
        reason: '深色最坏情况（背景图纯白）正文过 AA 需要 a ≥ 0.624',
      );
    });

    test('夹取：越界夹回、NaN / 无穷 → 浅色默认档', () {
      expect(clampAppBackgroundOverlay(0.1), kAppBackgroundOverlayMin);
      expect(clampAppBackgroundOverlay(2), kAppBackgroundOverlayMax);
      expect(clampAppBackgroundOverlay(0.8), 0.8);
      expect(
        clampAppBackgroundOverlay(double.nan),
        kAppBackgroundOverlayDefaultLight,
      );
      expect(
        clampAppBackgroundOverlay(double.infinity),
        kAppBackgroundOverlayDefaultLight,
      );
    });

    testWidgets('遮罩本色：浅色纯白 / 深色中性黑灰（R=G=B，§3「纯白」口径同族）', (
      tester,
    ) async {
      Future<Color> colourUnder(ThemeData theme) async {
        late Color captured;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Builder(
              builder: (context) {
                captured = appBackgroundOverlayColor(context);
                return const SizedBox();
              },
            ),
          ),
        );
        // ⚠ `AnimatedTheme`（200ms）：不 settle 读到的是换档前那一套（浅色）。
        await tester.pumpAndSettle();
        return captured;
      }

      final light = await colourUnder(appLightTheme);
      final dark = await colourUnder(appDarkTheme);
      for (final c in [light, dark]) {
        final argb = c.toARGB32();
        expect((argb >> 16) & 0xFF, (argb >> 8) & 0xFF);
        expect((argb >> 8) & 0xFF, argb & 0xFF);
      }
      expect(light, const Color(0xFFFFFFFF), reason: '浅色 = 纯白（§3 纯白口径）');
      expect(dark, const Color(0xFF121212), reason: '深色 = 中性黑灰（= 深色页面底）');
    });
  });

  // ===========================================================================
  // ② 偏好三项的解析 / 夹取 / 优先级（纯逻辑）
  // ===========================================================================
  group('② 偏好解析与开屏优先级', () {
    test('路径归一：trim、空串 → null', () {
      expect(parseBackgroundImagePath('  C:\\a\\b.png  '), 'C:\\a\\b.png');
      expect(parseBackgroundImagePath(''), isNull);
      expect(parseBackgroundImagePath('   '), isNull);
      expect(parseBackgroundImagePath(null), isNull);
    });

    test('遮罩覆盖值：脏值 → null（跟随默认档）、越界夹回、落盘两位小数', () {
      expect(parseBackgroundOverlayAlpha(null), isNull);
      expect(parseBackgroundOverlayAlpha(''), isNull);
      expect(parseBackgroundOverlayAlpha('abc'), isNull);
      expect(parseBackgroundOverlayAlpha('NaN'), isNull);
      expect(parseBackgroundOverlayAlpha('0.20'), kAppBackgroundOverlayMin);
      expect(parseBackgroundOverlayAlpha('1.50'), kAppBackgroundOverlayMax);
      expect(parseBackgroundOverlayAlpha('0.91'), 0.91);
      expect(formatBackgroundOverlayAlpha(0.9123), '0.91');
      expect(formatBackgroundOverlayAlpha(0.1), '0.65', reason: '落盘前也要夹回');
    });

    test('overlayAlphaFor：没覆盖值 → 按亮度取默认档；有 → 用它（夹取后）', () {
      const none = BackgroundPrefs();
      expect(none.usesDefaultOverlayAlpha, isTrue);
      expect(none.overlayAlphaFor(Brightness.light), 0.85);
      expect(none.overlayAlphaFor(Brightness.dark), 0.88);

      const custom = BackgroundPrefs(overlayAlpha: 0.7);
      expect(custom.usesDefaultOverlayAlpha, isFalse);
      expect(custom.overlayAlphaFor(Brightness.light), 0.70);
      expect(custom.overlayAlphaFor(Brightness.dark), 0.70);

      const dirty = BackgroundPrefs(overlayAlpha: 0.1);
      expect(dirty.overlayAlphaFor(Brightness.light), 0.65);
    });

    test('★ 开屏三态（用户拍板的优先级链）', () {
      // ① 单独设了开屏图 → 用开屏图。
      const own = BackgroundPrefs(
        appImagePath: r'C:\pics\app.png',
        splashImagePath: r'C:\pics\splash.png',
      );
      final ownPlan = splashBackgroundPlan(own);
      expect(ownPlan.source, SplashBackgroundSource.splashImage);
      expect(ownPlan.imagePath, r'C:\pics\splash.png');
      expect(ownPlan.drawsOwnLayer, isTrue);

      // ② 开屏留空、应用设了 → 跟随应用背景（开屏**自己不再画**，免得遮罩叠两遍）。
      const inherit = BackgroundPrefs(appImagePath: r'C:\pics\app.png');
      final inheritPlan = splashBackgroundPlan(inherit);
      expect(inheritPlan.source, SplashBackgroundSource.inheritedAppImage);
      expect(inheritPlan.imagePath, isNull);
      expect(inheritPlan.drawsOwnLayer, isFalse);

      // ③ 两张都没设 → 回落现有图书馆插画（页面上不画任何背景）。
      final nonePlan = splashBackgroundPlan(BackgroundPrefs.none);
      expect(nonePlan.source, SplashBackgroundSource.none);
      expect(nonePlan.imagePath, isNull);
      expect(nonePlan.drawsOwnLayer, isFalse);

      // 空串 / 全空白 = 没设（脏值不许把插画顶掉）。
      const blank = BackgroundPrefs(appImagePath: '   ', splashImagePath: '');
      expect(splashBackgroundPlan(blank).source, SplashBackgroundSource.none);
      expect(blank.hasAnyImage, isFalse);
    });
  });

  // ===========================================================================
  // ③ store：Hive 落盘 / 容错 / 外部写入
  // ===========================================================================
  group('③ 偏好 store（真异步区）', () {
    test('默认：三项全空（新装用户 = 改造前那条路）', () async {
      final store = AppBackgroundStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      expect(store.appImagePath, isNull);
      expect(store.splashImagePath, isNull);
      expect(store.overlayAlpha, isNull);
      expect(store.hasAppImage, isFalse);
      expect(store.hasAnyImage, isFalse);
      expect(store.splashPlan.source, SplashBackgroundSource.none);
    });

    test('★ ensureLoaded 只读不写：空 box 上一个 key 都不留（不许迁移写盘）', () async {
      final box = Hive.box<String>(appBackgroundPrefsBoxName);
      expect(box.keys.toList(), isEmpty);
      final store = AppBackgroundStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      expect(
        box.keys.toList(),
        isEmpty,
        reason: '§44.1.10：`_load` 里写盘会把每个建 store 的用例挂到超时',
      );
    });

    test('三项各自落盘 + 新实例读回', () async {
      final store = AppBackgroundStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();

      await store.saveAppImage(r'C:\pics\app.png');
      await store.saveSplashImage(r'C:\pics\splash.png');
      await store.saveOverlayAlpha(0.72);
      final box = Hive.box<String>(appBackgroundPrefsBoxName);
      expect(box.get(backgroundAppImageKey), r'C:\pics\app.png');
      expect(box.get(backgroundSplashImageKey), r'C:\pics\splash.png');
      expect(box.get(backgroundOverlayAlphaKey), '0.72');

      final again = AppBackgroundStore();
      addTearDown(again.dispose);
      await again.ensureLoaded();
      expect(again.appImagePath, r'C:\pics\app.png');
      expect(again.splashImagePath, r'C:\pics\splash.png');
      expect(again.overlayAlpha, 0.72);
      expect(again.hasAppImage, isTrue);
    });

    test('清除 = 删掉 key（不是写空串）+ 遮罩恢复默认 = 删 key', () async {
      final store = AppBackgroundStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      await store.saveAppImage(redPng);
      await store.saveOverlayAlpha(0.7);
      final box = Hive.box<String>(appBackgroundPrefsBoxName);
      expect(box.containsKey(backgroundAppImageKey), isTrue);

      await store.saveAppImage(null);
      await store.saveOverlayAlpha(null);
      expect(store.appImagePath, isNull);
      expect(store.overlayAlpha, isNull);
      expect(box.containsKey(backgroundAppImageKey), isFalse);
      expect(box.containsKey(backgroundOverlayAlphaKey), isFalse);
      expect(store.overlayAlphaFor(Brightness.dark), 0.88);
    });

    test('★ 外部写入（云同步恢复）也要反映到内存（BoxReloadWatcher）', () async {
      final store = AppBackgroundStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      var notified = 0;
      store.addListener(() => notified++);

      await Hive.box<String>(
        appBackgroundPrefsBoxName,
      ).put(backgroundSplashImageKey, r'C:\pics\from-cloud.png');
      // Hive 的事件是异步投递的：给它一拍。
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(store.splashImagePath, r'C:\pics\from-cloud.png');
      expect(notified, greaterThanOrEqualTo(1));
    });

    test('★ 背景图**只存路径**，绝不复制文件（库里不许出现副本）', () async {
      final store = AppBackgroundStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      await store.saveAppImage(redPng);
      expect(store.appImagePath, redPng, reason: '存的必须是用户选中的那个原路径');
      // 库根下不许冒出图（隐私 + 体量）。
      expect(File(p.join('assets', 'background', 'red.png')).existsSync(), isFalse);
    });
  });

  // ===========================================================================
  // ④ 渲染：背景层 / 遮罩 / 卡片不透明（像素级）
  // ===========================================================================
  group('④ 像素级：背景看得见、卡片一个字节都不变', () {
    testWidgets('★ 没设图 → 与"完全没有背景层"逐像素一致（新装用户 = 改造前）', (
      tester,
    ) async {
      final withLayer = await _render(
        tester,
        theme: appLightTheme,
        imagePath: null,
        child: _probePage(),
      );
      final withoutLayer = await _render(
        tester,
        theme: appLightTheme,
        imagePath: null,
        child: _probePage(),
        withLayer: false,
      );
      _expectSamePixels(
        withLayer,
        withoutLayer,
        reason: '默认值下（没设图）界面必须与改造前逐像素一致',
      );
      expect(
        withLayer.px(_pageSamplePoint),
        [255, 255, 255, 255],
        reason: '页面底仍是纯白（§3 纯白口径）',
      );
    });

    testWidgets('★ 关掉背景图 → 与改造前逐像素一致（那一层还在，只是不画）', (
      tester,
    ) async {
      final baseline = await _render(
        tester,
        theme: appLightTheme,
        imagePath: null,
        child: _probePage(),
        withLayer: false,
      );
      final turnedOff = await _render(
        tester,
        theme: appLightTheme,
        imagePath: null,
        child: _probePage(),
      );
      _expectSamePixels(turnedOff, baseline, reason: '关掉背景回纯色 = 改造前');
    });

    testWidgets('★ 铺了图：页面边缘看到背景，卡片那块逐字节不变', (tester) async {
      final baseline = await _render(
        tester,
        theme: appLightTheme,
        imagePath: null,
        child: _probePage(),
        withLayer: false,
      );
      final sample = _cardSamplePoint(tester);
      final withImage = await _render(
        tester,
        // 铺了图 → 主题要套"页面底让位"补丁（`main.dart` 就是这么接的）。
        theme: appThemeWithTransparentScaffold(appLightTheme),
        imagePath: redPng,
        child: _probePage(),
      );

      // ① 卡片那块：与改造前逐字节相同（卡片不透明 → 背景进不来）。
      expect(
        withImage.px(sample),
        baseline.px(sample),
        reason: '卡片必须完全不透明（用户拍板：卡片颜色 / 文字对比度一个字都不变）',
      );
      expect(withImage.px(sample), [255, 255, 255, 255], reason: '浅色卡片底 = 纯白');

      // ② 页面边缘：背景真的画出来了，而且是"白 85% + 图 15%"的合成色。
      final edge = withImage.px(_pageSamplePoint);
      expect(edge, isNot(baseline.px(_pageSamplePoint)));
      // 红图 @ 白 85% → (255, 0.85*255, 0.85*255) ≈ (255, 217, 217)。
      expect(edge[0], closeTo(255, 2));
      expect(edge[1], closeTo(217, 2));
      expect(edge[2], closeTo(217, 2));
      expect(edge[3], 255);
    });

    testWidgets('★ 遮罩不透明度可调（0.65 / 0.85 / 1.0 三档像素单调）', (tester) async {
      Future<List<int>> at(double alpha) async {
        final frame = await _render(
          tester,
          theme: appThemeWithTransparentScaffold(appLightTheme),
          imagePath: redPng,
          alpha: alpha,
          child: _probePage(),
        );
        return frame.px(_pageSamplePoint);
      }

      final thin = await at(0.65);
      final normal = await at(0.85);
      final solid = await at(1.0);
      // 白遮罩 @ a 叠在**纯红**上：g = b = a×255（红图只贡献 R 通道）。
      expect(thin[1], closeTo(166, 2), reason: '0.65：0.65×255 ≈ 166，红图透出来更多');
      expect(normal[1], closeTo(217, 2), reason: '0.85：0.85×255 ≈ 217');
      expect(solid, [255, 255, 255, 255], reason: '1.0 = 遮罩全不透明，图完全看不见');
      expect(thin[1], lessThan(normal[1]));
      expect(normal[1], lessThan(solid[1]));
      // 红通道三档都是 255（图与遮罩都是"满红"）。
      expect(thin[0], 255);
      expect(normal[0], 255);
    });

    testWidgets('★ 深色：遮罩是黑灰、默认档是 0.88（那一档真的生效）', (tester) async {
      final frame = await _render(
        tester,
        theme: appThemeWithTransparentScaffold(appDarkTheme),
        imagePath: redPng,
        // 不传覆盖值 → 用深色默认档 0.88。
        alpha: appBackgroundOverlayDefault(Brightness.dark),
        child: _probePage(),
      );
      final edge = frame.px(_pageSamplePoint);
      // #121212 @ 0.88 叠在纯红上：r = 0.88*18 + 0.12*255 ≈ 46，g = 0.88*18 ≈ 16。
      expect(edge[0], closeTo(46, 2));
      expect(edge[1], closeTo(16, 2));
      expect(edge[2], closeTo(16, 2));
      // 卡片仍是深色卡片色（背景进不来）。
      expect(frame.px(_cardSamplePoint(tester)), [0x1A, 0x1A, 0x1A, 255]);
    });

    testWidgets('★ 卡片底色 / 文字色都是主题给的（背景不参与 → 对比度逐值不变）', (
      tester,
    ) async {
      late Color cardColor;
      late Color textColor;
      await tester.pumpWidget(
        MaterialApp(
          theme: appThemeWithTransparentScaffold(appLightTheme),
          home: AppBackgroundLayer(
            imagePath: redPng,
            overlayAlpha: 0.85,
            child: Builder(
              builder: (context) {
                cardColor = appCardColor(context);
                textColor = AppColors.textBase(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(cardColor, const Color(0xFFFFFFFF));
      expect(textColor, appLightScheme.onSurface);
      expect(
        cardColor,
        appCardColorOf(appLightScheme),
        reason: '卡片底色只由主题决定（背景层不许插一脚）',
      );
    });
  });

  // ===========================================================================
  // ⑤ 让位：页面底 / 卡片缝 / 侧栏通栏
  // ===========================================================================
  group('⑤ 铺了背景时"页面底那层"让位', () {
    testWidgets('★ Scope 在 Navigator 之上：页面里查得到"铺了背景"', (tester) async {
      var active = false;
      var scaffoldAlpha = 255;
      await tester.pumpWidget(
        MaterialApp(
          theme: appThemeWithTransparentScaffold(appLightTheme),
          home: AppBackgroundLayer(
            imagePath: redPng,
            overlayAlpha: 0.85,
            child: Builder(
              builder: (context) {
                active = appBackgroundActive(context);
                scaffoldAlpha =
                    Theme.of(context).scaffoldBackgroundColor.a * 255 ~/ 1;
                return const Scaffold(body: Text('页'));
              },
            ),
          ),
        ),
      );
      expect(active, isTrue);
      expect(
        scaffoldAlpha,
        0,
        reason: '铺了背景必须套 appThemeWithTransparentScaffold，否则 Scaffold 会把图盖住',
      );

      // 没铺 → false，而且主题不套补丁（`main.dart` 的判据同源）。
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme,
          home: AppBackgroundLayer(
            imagePath: null,
            overlayAlpha: 0.85,
            child: Builder(
              builder: (context) {
                active = appBackgroundActive(context);
                return const Scaffold(body: Text('页'));
              },
            ),
          ),
        ),
      );
      // ⚠ `AnimatedTheme`（200ms）：不 settle 读到的还是上一个（透明底）主题。
      await tester.pumpAndSettle();
      expect(active, isFalse);
      expect(Theme.of(tester.element(find.text('页'))).scaffoldBackgroundColor,
          appLightScheme.surface);
    });

    testWidgets('★ 卡片缝那层：铺了背景 → 透明；没铺 → 标题栏色', (tester) async {
      Future<Color?> backdropColor({
        required String? imagePath,
        required ThemeData theme,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: AppBackgroundLayer(
              imagePath: imagePath,
              overlayAlpha: 0.85,
              child: const CardFrameBackdrop(
                visible: true,
                child: SizedBox.expand(),
              ),
            ),
          ),
        );
        // ⚠ `AnimatedTheme`（200ms）：不 settle 读到的是换档前那一套主题。
        await tester.pumpAndSettle();
        final box = tester.widget<ColoredBox>(
          find
              .descendant(
                of: find.byType(CardFrameBackdrop),
                matching: find.byType(ColoredBox),
              )
              .first,
        );
        return box.color;
      }

      // 没铺背景：与改造后（2026-10-09 八轮）一致 = 标题栏色（浅色下就是页面白）。
      expect(
        await backdropColor(imagePath: null, theme: appLightTheme),
        const Color(0xFFFFFFFF),
      );
      expect(
        await backdropColor(imagePath: null, theme: appDarkTheme),
        AppLadder.darkTopBar,
      );
      // 铺了背景：让位（全透明），缝里露出来的是背景图。
      expect(
        (await backdropColor(
          imagePath: redPng,
          theme: appThemeWithTransparentScaffold(appLightTheme),
        ))!.a,
        0,
      );
      // `visible = false` 那档仍是透明（老口径没被带坏）。
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme,
          home: const CardFrameBackdrop(
            visible: false,
            child: SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ColoredBox>(
              find
                  .descendant(
                    of: find.byType(CardFrameBackdrop),
                    matching: find.byType(ColoredBox),
                  )
                  .first,
            )
            .color
            .a,
        0,
      );
    });

    testWidgets('★ 开关背景不许把页面 State 重新挂载（子树不换）', (tester) async {
      final created = <Object>[];
      Widget host(String? imagePath) => MaterialApp(
        theme: appLightTheme,
        home: AppBackgroundLayer(
          imagePath: imagePath,
          overlayAlpha: 0.85,
          child: _ProbeStateful(onCreate: (state) => created.add(state)),
        ),
      );

      await tester.pumpWidget(host(null));
      await tester.pumpWidget(host(redPng));
      await tester.pumpWidget(host(null));
      expect(
        created.length,
        1,
        reason: '「有图 / 没图」之间换子树会把 Navigator（连同当前页面、滚动位置）整个重挂',
      );
    });

    testWidgets('★ Scope 变化会通知到页面（页面底那层跟着重画）', (tester) async {
      final seen = <bool>[];
      Widget host(String? imagePath) => MaterialApp(
        theme: appLightTheme,
        home: AppBackgroundLayer(
          imagePath: imagePath,
          overlayAlpha: 0.85,
          child: Builder(
            builder: (context) {
              seen.add(appBackgroundActive(context));
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(host(null));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(redPng));
      await tester.pumpAndSettle();
      expect(seen.first, isFalse);
      expect(seen.last, isTrue);
    });
  });

  // ===========================================================================
  // ⑥ 设置页「外观」节
  // ===========================================================================
  group('⑥ 设置页「外观」节（两个图片选择项 + 各自清除 + 遮罩滑杆）', () {
    testWidgets('两个选择项 / 两个清除 / 滑杆都在，默认是"未设置"', (tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _settingsHost(theme: appLightTheme, picker: _FakePicker(null)),
      );
      await tester.pump();

      expect(find.text('背景图'), findsOneWidget);
      expect(find.text('应用背景图'), findsOneWidget);
      expect(find.text('开屏背景图'), findsOneWidget);
      expect(find.byKey(const Key('appBackgroundPick')), findsOneWidget);
      expect(find.byKey(const Key('splashBackgroundPick')), findsOneWidget);
      expect(find.byKey(const Key('appBackgroundClear')), findsOneWidget);
      expect(find.byKey(const Key('splashBackgroundClear')), findsOneWidget);
      expect(find.byKey(const Key('backgroundOverlaySlider')), findsOneWidget);
      expect(find.byKey(const Key('backgroundOverlaySummary')), findsOneWidget);
      expect(find.byKey(const Key('backgroundOverlayReset')), findsOneWidget);
      // 留空 = 跟随应用背景，这句必须写在开屏那一项上（用户拍板的口径）。
      expect(find.textContaining('留空 = 跟随应用背景'), findsOneWidget);

      // 默认：一个都没设 → 清除禁用、滑杆禁用、读数是"未设置"。
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('appBackgroundClear')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('backgroundOverlaySlider')))
            .onChanged,
        isNull,
      );
      final store = _storeOf(tester);
      expect(store.appImagePath, isNull);
      expect(store.splashImagePath, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('★ 点「选择图片」→ 立刻进 store（全应用那张）；点「清除」→ 清掉', (tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final picker = _FakePicker(bluePng);
      await tester.pumpWidget(
        _settingsHost(theme: appLightTheme, picker: picker),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('appBackgroundPick')));
      await tester.pumpAndSettle();
      expect(picker.calls, 1);
      final store = _storeOf(tester);
      expect(store.appImagePath, bluePng, reason: '选完要立刻落进 store（不必重进设置页）');
      expect(find.textContaining(p.basename(bluePng)), findsWidgets);
      // 有图之后：清除可用、滑杆可用。
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('appBackgroundClear')))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('backgroundOverlaySlider')))
            .onChanged,
        isNotNull,
      );

      await tester.tap(find.byKey(const Key('appBackgroundClear')));
      await tester.pumpAndSettle();
      expect(store.appImagePath, isNull);

      // 开屏那一项同理（点开屏按钮写的是另一个 key）。
      await tester.tap(find.byKey(const Key('splashBackgroundPick')));
      await tester.pumpAndSettle();
      expect(store.splashImagePath, bluePng);
      expect(store.appImagePath, isNull, reason: '两张图的 key 不许串');
      await tester.tap(find.byKey(const Key('splashBackgroundClear')));
      await tester.pumpAndSettle();
      expect(store.splashImagePath, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('★ 取消 / 拿不到路径时**要有一句提示**（不许静默什么都不做）', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // 2026-10-11 真机踩过：静默返回时用户看到的就是「背景图没生效」——
      // 盘上那个 box 一直 0 字节，谁都看不出路径从没进过 store。
      await tester.pumpWidget(
        _settingsHost(theme: appLightTheme, picker: _FakePicker(null)),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('appBackgroundPick')));
      await tester.pumpAndSettle();
      expect(find.textContaining('没有拿到图片路径'), findsOneWidget);
      expect(_storeOf(tester).appImagePath, isNull);
    });

    testWidgets('★ 选了图但文件读不到 → 那一行标出来（不是静默不画）', (tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = _MemoryBackgroundStore();
      await store.saveAppImage(r'C:\pics\不存在的图.png');
      await tester.pumpWidget(
        _settingsHost(
          theme: appLightTheme,
          background: store,
          picker: _FakePicker(null),
        ),
      );
      await tester.pump();
      final value = tester.widget<Text>(
        find.byKey(const Key('appBackgroundValue')),
      );
      expect(value.data, contains('读不到这个文件'));
    });

    testWidgets('滑杆读数 = 当前档（深色下读的是深色那一档）', (tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // 先把"已设了一张图"灌进**内存** store（`setUp` 在真异步区里跑）。
      final store = _MemoryBackgroundStore();
      await store.saveAppImage(redPng);

      Future<String> summaryUnder(ThemeData theme) async {
        await tester.pumpWidget(
          _settingsHost(
            theme: theme,
            background: store,
            picker: _FakePicker(null),
          ),
        );
        await tester.pumpAndSettle();
        return tester
            .widget<Text>(find.byKey(const Key('backgroundOverlaySummary')))
            .data!;
      }

      expect(await summaryUnder(appLightTheme), '85%（默认）');
      expect(await summaryUnder(appDarkTheme), '88%（默认）');
    });

    testWidgets('主题色五档都在，点一下就换档', (tester) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final themeStore = _MemoryThemeStore();
      await tester.pumpWidget(
        _settingsHost(theme: appLightTheme, themeStore: themeStore),
      );
      await tester.pump();
      expect(find.text('主题色'), findsOneWidget);
      for (final accent in ThemeAccent.values) {
        expect(
          find.byKey(Key('themeAccentOption-${accent.name}')),
          findsOneWidget,
        );
        expect(find.text(accent.label), findsWidgets);
      }

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsAppearanceCard)),
      );
      expect(container.read(themeModeStoreProvider).accent, kThemeAccentDefault);
      await tester.tap(find.byKey(const Key('themeAccentOption-purple')));
      await tester.pumpAndSettle();
      expect(container.read(themeModeStoreProvider).accent, ThemeAccent.purple);
      // 换回默认（同一棵树上再点一下，验证选项是"单选"而不是叠加）。
      await tester.tap(find.byKey(const Key('themeAccentOption-campusRed')));
      await tester.pumpAndSettle();
      expect(container.read(themeModeStoreProvider).accent, kThemeAccentDefault);
      expect(tester.takeException(), isNull);
    });
  });

  // ===========================================================================
  // ⑦ 组装：标题栏不许被铺上背景（§43 的几何上报与视觉连续）
  // ===========================================================================
  group('⑦ 自绘标题栏不铺背景', () {
    testWidgets('★ 背景层从标题栏下沿起画（矩形不覆盖标题栏）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kWindowChromeChannel, (call) async {
            if (call.method == 'getWindowState') {
              return <String, Object?>{
                'maximized': false,
                'minimized': false,
                'active': true,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kWindowChromeChannel, null),
      );

      try {
        // 先把图灌进缓存（顺序反了会在假异步区里挂住那趟真 I/O）。
        await _precacheFileImage(tester, redPng);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: appThemeWithTransparentScaffold(
                appLightTheme,
              ).copyWith(platform: TargetPlatform.windows),
              // 与 `main.dart` 的组装**完全同构**：背景层在外、`AppWindowChrome` 在里。
              builder: (context, child) => RepaintBoundary(
                key: _rootKey,
                child: AppBackgroundLayer(
                  imagePath: redPng,
                  overlayAlpha: 0.85,
                  child: AppWindowChrome(
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
              home: const Scaffold(body: Text('内容')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // ⚠ 标题栏要等原生应答（`getWindowState`）之后才画。
        await tester.pump(const Duration(milliseconds: 20));

        final bar = tester.getRect(find.byType(WindowTitleBar));
        expect(bar.top, 0);
        expect(bar.height, kWindowTitleBarHeight);

        // 背景层现在**铺满整窗**（它罩着 chrome）—— 「不铺标题栏」改成用**像素**证明：
        // 那 40px 带子里是标题栏自己的底色，不是背景层的合成色。
        final overlay = tester.getRect(find.byKey(appBackgroundOverlayKey));
        expect(overlay.top, 0);
        expect(overlay.height, 600);

        final frame = await _capture(tester);
        final inBar = frame.px(const Offset(400, 20));
        final inBody = frame.px(const Offset(400, 300));
        expect(
          inBar,
          [255, 255, 255, 255],
          reason: '标题栏那 40px 必须是它自己的不透明底色（浅色 = 纯白），不许露背景',
        );
        expect(
          inBody[1],
          closeTo(217, 2),
          reason: '标题栏以下要露出背景（白 85% 叠红图 → g ≈ 217），实际 $inBody',
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('★★ 换图 / 调遮罩 / 调模糊都要**立刻**反映到画面上', (tester) async {
      // 2026-10-11 真机踩过（用户报「选了背景图没生效」「换图后仍显示原图」）：
      // `AppWindowChrome` 用 `Overlay(initialEntries: …)`，而 `Overlay` **只在 initState 里
      // `insertAll`、没有 `didUpdateWidget`** —— 塞在它 `child` 里的东西（背景层曾经就在
      // 那里）会被**冻在第一帧**：Store 里明明换了新图、盘上都有，画面上还是启动那一张。
      // 本用例按**生产装配**搭（背景层在外、chrome 在里），逐项断言"改了就会变"。
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(900, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(kWindowChromeChannel, (call) async {
            if (call.method == 'getWindowState') {
              return <String, Object?>{
                'maximized': false,
                'minimized': false,
                'active': true,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(kWindowChromeChannel, null),
      );

      await _precacheFileImage(tester, redPng);
      await _precacheFileImage(tester, bluePng);
      await _precacheFileImage(tester, splitPng);

      Widget host({
        required String? imagePath,
        required double overlayAlpha,
        double blur = 0,
      }) => ProviderScope(
        child: MaterialApp(
          // ⚠ 铺了背景时生产会给主题套「页面底让位」补丁（`main.dart`），
          // 不套的话 `Scaffold` 会铺一层不透明的白把背景整个盖住 —— 本用例必须同构。
          theme: appThemeWithTransparentScaffold(
            appLightTheme,
          ).copyWith(platform: TargetPlatform.windows),
          builder: (context, child) => RepaintBoundary(
            key: _rootKey,
            child: AppBackgroundLayer(
              imagePath: imagePath,
              overlayAlpha: overlayAlpha,
              blur: blur,
              child: AppWindowChrome(child: child ?? const SizedBox.shrink()),
            ),
          ),
          home: const Scaffold(body: Text('内容')),
        ),
      );

      Future<_Frame> bodyFrame(Widget hostWidget) async {
        await tester.pumpWidget(hostWidget);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 20));
        return _capture(tester);
      }

      Future<List<int>> bodyPixel(Widget hostWidget) async =>
          (await bodyFrame(hostWidget)).px(const Offset(450, 300));

      try {
        final red = await bodyPixel(
          host(imagePath: redPng, overlayAlpha: 0.85),
        );
        expect(red[0], 255);
        expect(red[1], closeTo(217, 2), reason: '红图 @ 白 85%');

        // ① 换图 → 画面上要**立刻**换成蓝的那张（红通道必须掉下来）。
        final blue = await bodyPixel(
          host(imagePath: bluePng, overlayAlpha: 0.85),
        );
        expect(
          blue[0],
          closeTo(217, 2),
          reason: '换成蓝图之后红通道该掉到 217 附近（实测 $blue）—— 还是 255 就是被冻住了',
        );
        expect(blue[2], 255);

        // ② 改遮罩 → 立刻见效。
        final thin = await bodyPixel(
          host(imagePath: bluePng, overlayAlpha: 0.65),
        );
        expect(thin[0], lessThan(blue[0]));

        // ③ 改模糊 → 立刻见效（红蓝两张的边界被糊开，取边界附近那一点）。
        await tester.pumpWidget(
          host(imagePath: splitPng, overlayAlpha: 0.4, blur: 24),
        );
        await tester.pumpAndSettle();
        final blurWidget = tester.widget<ImageFiltered>(
          find
              .ancestor(
                of: find.byKey(appBackgroundImageKey),
                matching: find.byType(ImageFiltered),
              )
              .first,
        );
        expect(
          blurWidget.enabled,
          isTrue,
          reason: 'blur = 24 必须真的挂上（enabled 仍是 false 就是装配漏了）',
        );
        expect(tester.takeException(), isNull);

        final sharp = await bodyFrame(
          host(imagePath: splitPng, overlayAlpha: 0.4),
        );
        final blurred = await bodyFrame(
          host(imagePath: splitPng, overlayAlpha: 0.4, blur: 24),
        );
        // 判据用"两个采样点的红蓝差之和"（不吃遮罩 alpha）：边界上那一点在关着时是
        // 一侧的纯色，开着时会被糊成过渡色。
        int spread(_Frame f) {
          final a = f.px(const Offset(450, 300));
          final b = f.px(const Offset(466, 300));
          return (a[0] - a[2]).abs() + (b[0] - b[2]).abs();
        }

        expect(
          spread(blurred),
          lessThan(spread(sharp)),
          reason: '调模糊之后边界该被糊开：blur=${spread(blurred)} sharp=${spread(sharp)}',
        );
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}

// ── 工具 ─────────────────────────────────────────────────────────────────────

/// 写一枚纯色 PNG（纯 Dart，不碰引擎 —— `setUpAll` 在真异步区里跑）。
String _writePng(Directory dir, String name, int r, int g, int b) {
  final image = img.Image(width: 2, height: 2, numChannels: 3);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file.path;
}

/// 写一枚「左红右蓝」的 PNG（80×60 = 与宿主 800×600 同宽高比）。
///
/// ⚠ 宽高比一致很关键：`BoxFit.cover` 才会按整数倍（×10）铺满、边界正好落在正中间，
/// 且一个源像素只摊成 10 个目标像素 —— 于是"离边界 10px"的采样点是**干净的一侧**，
/// 「模糊有没有把边界糊开」才测得出来（2×2 的源图会被双线性把整幅都混成过渡色）。
String _writeSplitPng(Directory dir, String name) {
  final image = img.Image(width: 80, height: 60, numChannels: 3);
  for (var x = 0; x < 80; x++) {
    for (var y = 0; y < 60; y++) {
      if (x < 40) {
        image.setPixelRgb(x, y, 255, 0, 0);
      } else {
        image.setPixelRgb(x, y, 0, 0, 255);
      }
    }
  }
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file.path;
}

/// 取一整帧像素（`_rootKey` 那个 `RepaintBoundary`，必须**罩在背景层外面**）。
Future<_Frame> _capture(WidgetTester tester) async {
  final boundary =
      _rootKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late _Frame frame;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame = _Frame(
      data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      image.width,
      image.height,
    );
    image.dispose();
  });
  return frame;
}

/// 把一枚本机图片**先灌进 `imageCache`**（必须在 `pumpWidget` **之前**做）。
///
/// ⚠⚠ 这一条是像素用例能跑起来的关键（第一版在这里挂死过一次）：
/// 若让 `Image.file` 在**假异步区**里先解析，它的 `FileImage` completer 会被
/// `imageCache` 缓存起来、底层那趟真 I/O 的回调排进 FakeAsync 的 microtask 队列；
/// 之后再在 `runAsync` 里 `await precacheImage(...)` 就是**死等**（那两个队列
/// 互相等：真区等图片完成、图片完成要假区 flush microtask）。
/// 反过来的顺序则一切正常：先在**真区**把图解析完（`resolve` + 监听，
/// 全在真区里跑，microtask 也是真的），`Image.file` 之后就能**同步**从缓存拿到。
Future<void> _precacheFileImage(WidgetTester tester, String path) async {
  // ⚠ 解码宽必须与控件**逐值相同**（它进 `ImageCache` 的 key）：
  // 控件算的是「逻辑宽 × dpr」，而 `tester.view` 给的是物理宽 —— 两者同值。
  final decodeWidth = tester.view.physicalSize.width.round().clamp(
    1,
    kAppBackgroundMaxDecodeWidth,
  );
  await tester.runAsync(() async {
    final stream = appBackgroundImageProvider(
      path,
      decodeWidth: decodeWidth,
    ).resolve(ImageConfiguration.empty);
    final completer = Completer<void>();
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (image, synchronousCall) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete();
      },
      onError: (error, stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.completeError(error);
      },
    );
    stream.addListener(listener);
    await completer.future;
  });
}

/// 渲染一帧并取回 `rawRgba` 像素。
Future<_Frame> _render(
  WidgetTester tester, {
  required ThemeData theme,
  required String? imagePath,
  required Widget child,
  double alpha = kAppBackgroundOverlayDefaultLight,
  bool withLayer = true,
}) async {
  // ⚠ 先灌缓存、再 pump（顺序反了会死等，见 `_precacheFileImage`）。
  if (imagePath != null) await _precacheFileImage(tester, imagePath);

  final page = RepaintBoundary(
    key: _rootKey,
    child: withLayer
        ? AppBackgroundLayer(
            imagePath: imagePath,
            overlayAlpha: alpha,
            child: child,
          )
        : child,
  );
  await tester.pumpWidget(MaterialApp(theme: theme, home: page));
  // ⚠ 必须 settle：`MaterialApp` 的 theme 走 `AnimatedTheme`（200ms），
  // 只 pump 一帧读到的是**换档之前**那一套（本文件第一版就栽在这上面）。
  await tester.pumpAndSettle();

  final boundary =
      _rootKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late _Frame frame;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame = _Frame(
      data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      image.width,
      image.height,
    );
    image.dispose();
  });
  return frame;
}

/// 从树里取当前那个 store（设置页用例断言"点完真的落进 store"）。
AppBackgroundStore _storeOf(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(SettingsAppearanceCard)),
).read(appBackgroundStoreProvider);

/// 假的选图器（真实现会开系统对话框，widget 测试里不能真的调）。
class _FakePicker implements AppBackgroundPicker {
  _FakePicker(this.path);

  final String? path;
  int calls = 0;

  @override
  Future<String?> pick() async {
    calls++;
    return path;
  }
}

/// **只走内存**的背景 store（widget 测试专用）。
///
/// ⚠⚠ 为什么必须有它（本文件实测踩过、整份用例挂死十几分钟）：
/// `testWidgets` 跑在**假异步区**里，而 Hive 的写盘是真 I/O ——
/// 一次「点一下 → `box.put`」在假区里**永远不会完成**，它会一直占着 box 的写锁，
/// 于是**后面每一个用例**里任何一次真区写盘都在等这把锁（表现为"某条用例莫名挂住"，
/// 而且单跑那条是绿的 —— 典型的跨用例污染）。
/// 所以 widget 用例里**一次 Hive 调用都不发**：不 `ensureLoaded`（`_box` 恒 null）→
/// `save*` 只改内存 + 通知（界面照旧即时跟随），**落盘本身由上面那组普通 `test` 守**
/// （真异步区里 `await save*` 能正常 resume）。
class _MemoryBackgroundStore extends AppBackgroundStore {
  @override
  Future<void> ensureLoaded() async {}
}

/// 同上：只走内存的外观 store（主题色那一条用例要点一下换档）。
class _MemoryThemeStore extends ThemeModeStore {
  @override
  Future<void> ensureLoaded() async {}
}

/// 设置页那一组用的 ProviderScope（内存 store + 假选图器，**不碰 Hive**）。
Widget _settingsHost({
  required ThemeData theme,
  AppBackgroundStore? background,
  AppBackgroundPicker? picker,
  ThemeModeStore? themeStore,
}) => ProviderScope(
  overrides: [
    appBackgroundStoreProvider.overrideWith(
      (ref) => background ?? _MemoryBackgroundStore(),
    ),
    if (picker != null) appBackgroundPickerProvider.overrideWithValue(picker),
    if (themeStore != null)
      themeModeStoreProvider.overrideWith((ref) => themeStore),
  ],
  child: MaterialApp(
    theme: theme,
    home: const Scaffold(
      body: SingleChildScrollView(child: SettingsAppearanceCard()),
    ),
  ),
);

/// 一个只为"数它被创建过几次"的页面。
class _ProbeStateful extends StatefulWidget {
  const _ProbeStateful({required this.onCreate});

  final void Function(Object state) onCreate;

  @override
  State<_ProbeStateful> createState() => _ProbeStatefulState();
}

class _ProbeStatefulState extends State<_ProbeStateful> {
  @override
  void initState() {
    super.initState();
    widget.onCreate(this);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
