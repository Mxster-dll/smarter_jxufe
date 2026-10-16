/// **毛玻璃**（背景图模糊 / 卡片毛玻璃）的守卫（2026-10-11 · 用户 ⑥ 追加要求）。
///
/// 用户原话：「我希望**背景图本身**可以设置毛玻璃效果，然后**内容卡片还可以独立设置**
/// 毛玻璃效果」。当面拍板的三条：强度都用滑杆（0 = 关）· 侧栏卡片也给一个开关 ·
/// 卡片底的不透明度**有下限**（浅 0.65 / 深 0.70）。
///
/// 本文件守四件事：
/// 1. 常量与夹取（默认必须**关**，否则"默认逐像素一致"那条老口径就破了）；
/// 2. ★ **卡片底下限的对比度算账**（正文压在最坏背景上仍过 WCAG AA 4.5:1）；
/// 3. ★ **像素**：σ = 0 与"根本没有这层滤镜"逐字节一致；σ > 0 真的把图糊了；
///    卡片开毛玻璃后卡内**不再是纯白不透明**（说明背后真的糊进来了）；
/// 4. ★ **不许换子树**：切 σ 0 ↔ 12 时内嵌页 `State` 不许重挂（§44.4 ② 的教训）。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/card_frame.dart';
import 'package:smarter_jxufe/design/glass.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_glass.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_picker.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_prefs.dart';
import 'package:smarter_jxufe/features/settings/presentation/widgets/settings_cards_display.dart';

// ── 像素工具（与 `app_background_test.dart` 同一套写法）────────────────────────

final GlobalKey _rootKey = GlobalKey();

class _Frame {
  _Frame(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;

  List<int> px(Offset at) {
    final x = at.dx.round().clamp(0, width - 1);
    final y = at.dy.round().clamp(0, height - 1);
    final i = (y * width + x) * 4;
    return [bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]];
  }
}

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

/// 把一枚本机图先灌进 `imageCache`（**必须在 pumpWidget 之前**，否则假异步区里死等；
/// 详见 `test/app_background_test.dart` 的同名函数）。
Future<void> _precache(WidgetTester tester, String path) async {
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

// ── WCAG 对比度（与 `theme_dark_test.dart` 同实现）─────────────────────────────

double _lum(Color c) {
  double ch(int v) {
    final x = v / 255;
    return x <= 0.03928
        ? x / 12.92
        : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
  }

  final argb = c.toARGB32();
  return 0.2126 * ch((argb >> 16) & 0xFF) +
      0.7152 * ch((argb >> 8) & 0xFF) +
      0.0722 * ch(argb & 0xFF);
}

double _contrast(Color a, Color b) {
  final la = _lum(a);
  final lb = _lum(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// 把 `top @ alpha` 叠在 `bottom`（不透明）上。
Color _over(Color top, double alpha, Color bottom) {
  int mix(int t, int b) => (t * alpha + b * (1 - alpha)).round();
  final ta = top.toARGB32();
  final ba = bottom.toARGB32();
  return Color.fromARGB(
    255,
    mix((ta >> 16) & 0xFF, (ba >> 16) & 0xFF),
    mix((ta >> 8) & 0xFF, (ba >> 8) & 0xFF),
    mix(ta & 0xFF, ba & 0xFF),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDir;
  late Directory imageDir;
  late String splitPng;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync('glass_test');
    Hive.init(hiveDir.path);
    // ⚠ box 必须在**真异步区**里先开（见 `theme_dark_test.dart` 的长注释）。
    await Hive.openBox<String>(homePrefsBoxName);
    await Hive.openBox<String>(appBackgroundPrefsBoxName);

    // 左红右蓝的一张（用于"看模糊有没有把硬边界糊开"）。
    //
    // ⚠ 尺寸必须与宿主同**宽高比**（800×600 = 4:3，这里 80×60）：`BoxFit.cover` 会按
    // 比例铺满，宽高比一致时映射就是"×10"，边界正好落在 x = 400，而**一个源像素
    // 只摊成 10 个目标像素** —— 于是离边界 10px 处的采样点是"干净的一侧"。
    // （第一版用了 2×2：源只有两个像素宽 → 双线性把整幅都混成过渡色，测不出来。）
    imageDir = Directory.systemTemp.createTempSync('glass_test_images');
    final image = img.Image(width: 80, height: 60, numChannels: 3);
    for (var x = 0; x < 80; x++) {
      final isLeft = x < 40;
      for (var y = 0; y < 60; y++) {
        if (isLeft) {
          image.setPixelRgb(x, y, 255, 0, 0);
        } else {
          image.setPixelRgb(x, y, 0, 0, 255);
        }
      }
    }
    final file = File(p.join(imageDir.path, 'split.png'));
    file.writeAsBytesSync(img.encodePng(image));
    splitPng = file.path;
  });

  tearDownAll(() {
    Hive.close();
    try {
      hiveDir.deleteSync(recursive: true);
      imageDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    await Hive.box<String>(homePrefsBoxName).clear();
    await Hive.box<String>(appBackgroundPrefsBoxName).clear();
  });

  // ===========================================================================
  // ① 常量与夹取（默认必须"关"）
  // ===========================================================================
  group('① 强度口径：默认关、可调 0~30', () {
    test('上限 30、步长 1；背景默认 0（关）、卡片默认 12', () {
      expect(kGlassBlurMax, 30);
      expect(kGlassBlurStep, 1);
      expect(kBackgroundBlurDefault, 0, reason: '背景模糊默认必须关（默认逐像素一致）');
      expect(kCardGlassBlurDefault, 12);
      expect(kCardGlassBlurDefault, lessThanOrEqualTo(kGlassBlurMax));
    });

    test('夹取：NaN / 无穷 → 0；越界夹回', () {
      expect(clampGlassBlur(double.nan), 0);
      expect(clampGlassBlur(double.infinity), 0);
      expect(clampGlassBlur(-5), 0);
      expect(clampGlassBlur(99), kGlassBlurMax);
      expect(clampGlassBlur(12.4), 12.4);
      expect(snapGlassBlur(12.4), 12);
      expect(snapGlassBlur(12.6), 13);
    });

    test('落盘文本 / 读数：0 读作「关闭」', () {
      expect(formatGlassBlur(0), '0');
      expect(formatGlassBlur(12.6), '13');
      expect(glassBlurLabel(0), '关闭');
      expect(glassBlurLabel(12), '12');
      expect(parseGlassBlur(null), isNull);
      expect(parseGlassBlur('abc'), isNull);
      expect(parseGlassBlur(''), isNull);
      expect(parseGlassBlur('12'), 12);
      expect(parseGlassBlur('99'), kGlassBlurMax);
      expect(parseGlassBlur('-3'), 0);
    });

    test('卡片底不透明度下限：浅 0.65 / 深 0.70', () {
      expect(kCardGlassFillAlphaLight, 0.65);
      expect(kCardGlassFillAlphaDark, 0.70);
      expect(cardGlassFillAlpha(Brightness.light), 0.65);
      expect(cardGlassFillAlpha(Brightness.dark), 0.70);
    });

    test('卡片毛玻璃开关默认关（两块都是）', () {
      expect(kCardGlassDefault, isFalse);
      expect(HomeCardGlassTarget.values.length, 2);
      expect(HomeCardGlassTarget.sidebar.label, '侧栏卡片毛玻璃');
      expect(HomeCardGlassTarget.content.label, '内容卡片毛玻璃');
    });
  });

  // ===========================================================================
  // ② ★ 下限的对比度算账（正文压在最坏背景上仍要过 AA）
  // ===========================================================================
  group('② ★ 卡片底半透明也不许读不清（这是下限存在的理由）', () {
    test('浅色：白卡 65% 叠纯黑图 → 正文仍 ≥ 4.5:1', () {
      final fill = _over(
        const Color(0xFFFFFFFF),
        kCardGlassFillAlphaLight,
        const Color(0xFF000000),
      );
      final ratio = _contrast(appLightScheme.onSurface, fill);
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason: '浅色毛玻璃卡上的正文掉到 ${ratio.toStringAsFixed(2)}:1',
      );
    });

    test('深色：深卡 70% 叠纯白图 → 正文仍 ≥ 4.5:1', () {
      final fill = _over(
        kAppCardColorDark,
        kCardGlassFillAlphaDark,
        const Color(0xFFFFFFFF),
      );
      final ratio = _contrast(appDarkScheme.onSurface, fill);
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason: '深色毛玻璃卡上的正文掉到 ${ratio.toStringAsFixed(2)}:1',
      );
    });

    test('⚠ 下限不许被调到 AA 阈值以下（浅 0.537 / 深 0.624 是解出来的）', () {
      // 算式（详见 `lib/design/glass.dart` 文件头）：
      // 浅色：`255a ≥ 137` → a ≥ 0.537；深色：`26a + 255(1−a) ≤ 107` → a ≥ 0.624。
      expect(
        kCardGlassFillAlphaLight,
        greaterThanOrEqualTo(0.537),
        reason: '浅色卡片底下限被调低了 → 毛玻璃卡上的正文会掉到 AA 以下',
      );
      expect(
        kCardGlassFillAlphaDark,
        greaterThanOrEqualTo(0.624),
        reason: '深色卡片底下限被调低了 → 毛玻璃卡上的正文会掉到 AA 以下',
      );
      // 现取值就压在那两个阈值之上一点点（不是随手写个 0.9 了事）。
      expect(kCardGlassFillAlphaLight, lessThan(0.70));
      expect(kCardGlassFillAlphaDark, lessThan(0.75));
    });
  });

  // ===========================================================================
  // ③ ★ 像素：σ = 0 与"没有这层"逐字节一致；σ > 0 真的糊了
  // ===========================================================================
  group('③ 像素：模糊关着时零影响，开着时真糊', () {
    testWidgets('★ blurSelf(σ=0) 与"根本不加这层滤镜"逐字节一致', (tester) async {
      Future<_Frame> render({required bool wrapped}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: appLightTheme,
            home: RepaintBoundary(
              key: _rootKey,
              child: ColoredBox(
                color: const Color(0xFF808080),
                child: wrapped
                    ? blurSelf(
                        sigma: 0,
                        child: const Center(
                          child: SizedBox(
                            width: 100,
                            height: 100,
                            child: ColoredBox(color: Color(0xFFC3282E)),
                          ),
                        ),
                      )
                    : const Center(
                        child: SizedBox(
                          width: 100,
                          height: 100,
                          child: ColoredBox(color: Color(0xFFC3282E)),
                        ),
                      ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return _capture(tester);
      }

      final withFilter = await render(wrapped: true);
      final without = await render(wrapped: false);
      _expectSamePixels(
        withFilter,
        without,
        reason: 'σ = 0 必须是"不施加"，不能改变任何一个像素',
      );
    });

    testWidgets('★ 背景模糊：默认（0）边界是硬的；调大之后被糊开', (tester) async {
      Future<List<int>> sampleAt(double blur, double x) async {
        await _precache(tester, splitPng);
        await tester.pumpWidget(
          MaterialApp(
            theme: appThemeWithTransparentScaffold(appLightTheme),
            home: RepaintBoundary(
              key: _rootKey,
              child: AppBackgroundArea(
                imagePath: splitPng,
                // 遮罩调淡一点，好让红/蓝的差别露出来（判据是相对变化，不是绝对值）。
                overlayAlpha: 0.4,
                blur: blur,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return (await _capture(tester)).px(Offset(x, 300));
      }

      // 图是"左红右蓝"拼的，宽高比与宿主一致 → `cover` 之后边界在 x = 400，
      // 采样点离边界 10px（= 1 个源像素），不 blur 时是"干净的一侧"。
      final offNear = await sampleAt(0, 390);
      final offFar = await sampleAt(0, 410);
      final onNear = await sampleAt(24, 390);
      final onFar = await sampleAt(24, 410);
      final offSpread =
          (offNear[0] - offNear[2]).abs() + (offFar[0] - offFar[2]).abs();
      final onSpread =
          (onNear[0] - onNear[2]).abs() + (onFar[0] - onFar[2]).abs();

      // 关着：边界两侧"红/蓝"是相反且明确的。
      expect(
        offNear[0] - offNear[2],
        greaterThan(0),
        reason: '边界左侧应当偏红：$offNear',
      );
      expect(
        offFar[0] - offFar[2],
        lessThan(0),
        reason: '边界右侧应当偏蓝：$offFar',
      );
      // 开着：两侧都被糊成过渡带 → "红蓝差"明显变小（判据用相对量，不吃遮罩 alpha）。
      expect(
        onSpread,
        lessThan(offSpread),
        reason: 'σ=24 之后边界没有被糊开：开着 $onNear/$onFar，关着 $offNear/$offFar',
      );
    });
  });

  // ===========================================================================
  // ④ ★ 卡片毛玻璃：半透明底 + 阴影让位 + 子树不换
  // ===========================================================================
  group('④ 卡片毛玻璃', () {
    Color? cardFill(WidgetTester tester) {
      final container = tester.widget<Container>(
        find.byKey(cardFrameContainerKey),
      );
      return (container.decoration as BoxDecoration?)?.color;
    }

    List<BoxShadow>? cardShadows(WidgetTester tester) {
      final container = tester.widget<Container>(
        find.byKey(cardFrameContainerKey),
      );
      return (container.decoration as BoxDecoration?)?.boxShadow;
    }

    Future<void> pumpCard(
      WidgetTester tester, {
      required double glass,
      bool card = true,
      bool shadow = false,
      Brightness brightness = Brightness.light,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: brightness == Brightness.dark ? appDarkTheme : appLightTheme,
          home: Scaffold(
            body: CardFrame(
              card: card,
              shadow: shadow,
              glass: glass,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('★ 关着（σ=0）：底色仍是不透明卡片色、阴影照旧、滤镜不施加', (tester) async {
      await pumpCard(tester, glass: 0, shadow: true);
      expect(cardFill(tester), appCardColorOf(appLightScheme));
      expect(cardFill(tester)!.a, 1.0, reason: '默认口径：卡片不透明');
      expect(cardShadows(tester), isNotNull, reason: '没开毛玻璃时阴影照旧');
      final filter = tester.widget<BackdropFilter>(
        find.byType(BackdropFilter),
      );
      expect(
        filter.enabled,
        isFalse,
        reason: 'σ = 0 应当是"不施加"，而不是"不画这一层"（换组件类型会重挂子树）',
      );
    });

    testWidgets('★ 开着（σ=12）：底色换成半透明那一档 + 阴影主动让位 + 滤镜生效', (
      tester,
    ) async {
      await pumpCard(tester, glass: 12, shadow: true);
      expect(
        cardFill(tester)!.a,
        kCardGlassFillAlphaLight,
        reason: '卡片底必须变半透明，否则背后的模糊根本看不见',
      );
      expect(
        cardShadows(tester),
        isNull,
        reason: '毛玻璃时不画阴影（阴影会从半透明卡底里透进来）',
      );
      final filter = tester.widget<BackdropFilter>(
        find.byType(BackdropFilter),
      );
      expect(filter.enabled, isTrue);
      expect(filter.filter.toString(), isNotEmpty);
    });

    testWidgets('★ 深色下换的是深色那一档下限（0.70）', (tester) async {
      await pumpCard(
        tester,
        glass: 12,
        brightness: Brightness.dark,
      );
      expect(cardFill(tester)!.a, kCardGlassFillAlphaDark);
    });

    testWidgets('★ 「不是卡片」时毛玻璃整条不生效（没有卡片边界可裁）', (tester) async {
      await pumpCard(tester, glass: 12, card: false, shadow: true);
      final filter = tester.widget<BackdropFilter>(
        find.byType(BackdropFilter),
      );
      expect(
        filter.enabled,
        isFalse,
        reason: 'card = false 时糊出来的是"整个区域一片糊"，必须不生效',
      );
      expect(
        cardFill(tester),
        isNull,
        reason: '不是卡片时那层 decoration 是透明占位（原口径）',
      );
    });

    testWidgets('★ 切 σ 0 ↔ 12：内嵌页 State 不许重挂', (tester) async {
      final created = <Object>[];
      Widget host(double glass) => MaterialApp(
        theme: appLightTheme,
        home: Scaffold(
          body: CardFrame(
            card: true,
            glass: glass,
            child: _ProbeStateful(onCreate: (state) => created.add(state)),
          ),
        ),
      );

      await tester.pumpWidget(host(0));
      await tester.pumpWidget(host(12));
      await tester.pumpWidget(host(0));
      expect(
        created.length,
        1,
        reason: '毛玻璃层必须恒在（只切 enabled）—— 增删组件会把内嵌页整个重挂、滚动归零',
      );
    });

    testWidgets('★ 像素：开了毛玻璃之后，卡内不再是不透明白（背后真的糊进来了）', (
      tester,
    ) async {
      Future<List<int>> cardCentre(double glass) async {
        await _precache(tester, splitPng);
        await tester.pumpWidget(
          MaterialApp(
            theme: appThemeWithTransparentScaffold(appLightTheme),
            home: RepaintBoundary(
              key: _rootKey,
              child: AppBackgroundArea(
                imagePath: splitPng,
                overlayAlpha: 0.4,
                child: Center(
                  child: SizedBox(
                    width: 240,
                    height: 160,
                    child: CardFrame(
                      card: true,
                      glass: glass,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return (await _capture(tester)).px(const Offset(400, 300));
      }

      final off = await cardCentre(0);
      final on = await cardCentre(24);
      expect(off, [255, 255, 255, 255], reason: '没开毛玻璃时卡内就是纯白卡底');
      expect(
        on,
        isNot(off),
        reason: '开了毛玻璃之后卡内应当透出被糊过的背景（而不是纯白）',
      );
      expect(on[3], 255, reason: '半透明卡底仍不透明到"看得清字"那一档');
    });
  });

  // ===========================================================================
  // ⑤ 偏好落盘（homePrefs 三个 key + appBackgroundPrefs 一个 key）
  // ===========================================================================
  group('⑤ 落盘与容错', () {
    test('背景模糊：默认 0；落盘 / 读回 / 越界夹回', () async {
      final store = AppBackgroundStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      expect(store.blur, kBackgroundBlurDefault, reason: '默认必须是关');
      expect(store.prefs.blursImage, isFalse);

      await store.saveBlur(18);
      expect(store.blur, 18);
      expect(
        Hive.box<String>(appBackgroundPrefsBoxName).get(backgroundBlurKey),
        '18',
      );
      await store.saveBlur(999);
      expect(store.blur, kGlassBlurMax, reason: '越界夹回');

      final again = AppBackgroundStore();
      addTearDown(again.dispose);
      await again.ensureLoaded();
      expect(again.blur, kGlassBlurMax);
    });

    test('卡片毛玻璃：两个开关默认关；强度默认 12；落盘 / 读回', () async {
      final store = HomeLayoutStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      expect(store.sidebarCardGlass, kCardGlassDefault);
      expect(store.contentCardGlass, kCardGlassDefault);
      expect(store.cardGlassBlur, kCardGlassBlurDefault);
      // 开关关着 → 实际生效强度是 0（渲染侧只看这个）。
      expect(store.effectiveSidebarGlassBlur, 0);
      expect(store.effectiveContentGlassBlur, 0);

      await store.saveSidebarCardGlass(true);
      await store.saveCardGlassBlur(20);
      expect(store.effectiveSidebarGlassBlur, 20);
      expect(
        store.effectiveContentGlassBlur,
        0,
        reason: '两块各自独立：侧栏开了不影响内容区',
      );

      final box = Hive.box<String>(homePrefsBoxName);
      expect(box.get(homeSidebarCardGlassKey), 'true');
      expect(box.get(homeContentCardGlassKey), isNull);
      expect(box.get(homeCardGlassBlurKey), '20');

      final again = HomeLayoutStore();
      addTearDown(again.dispose);
      await again.ensureLoaded();
      expect(again.sidebarCardGlass, isTrue);
      expect(again.cardGlassBlur, 20);
    });

    test('盘上脏值：强度认不出 → 回落 12；开关只认 true', () async {
      final box = Hive.box<String>(homePrefsBoxName);
      await box.put(homeCardGlassBlurKey, 'abc');
      await box.put(homeContentCardGlassKey, 'yes');
      final store = HomeLayoutStore();
      addTearDown(store.dispose);
      await store.ensureLoaded();
      expect(store.cardGlassBlur, kCardGlassBlurDefault);
      expect(store.contentCardGlass, isFalse, reason: "只有 'true' 才算开");
    });
  });

  // ===========================================================================
  // ⑥ 设置页入口
  // ===========================================================================
  group('⑥ 设置页：背景模糊 + 卡片毛玻璃', () {
    Widget settingsHost({HomeLayoutStore? home}) => ProviderScope(
      overrides: [
        appBackgroundStoreProvider.overrideWith(
          (ref) => _MemoryBackgroundStore(),
        ),
        if (home != null) homeLayoutStoreProvider.overrideWith((ref) => home),
        appBackgroundPickerProvider.overrideWithValue(_FakePicker(null)),
      ],
      child: MaterialApp(
        theme: appLightTheme,
        home: const Scaffold(body: SingleChildScrollView(child: _Cards())),
      ),
    );

    testWidgets('背景模糊滑杆 / 卡片毛玻璃两个开关 + 强度滑杆都在，且默认关', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(settingsHost());
      await tester.pumpAndSettle();

      expect(find.text('背景模糊'), findsOneWidget);
      expect(find.byKey(const Key('backgroundBlurSlider')), findsOneWidget);
      expect(find.byKey(const Key('backgroundBlurSummary')), findsOneWidget);
      expect(find.text('卡片毛玻璃'), findsWidgets);
      expect(
        find.byKey(const Key('homeSidebarCardGlassSwitch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('homeContentCardGlassSwitch')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('homeCardGlassBlurSlider')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('backgroundBlurSummary')))
            .data,
        '关闭',
        reason: '背景模糊默认关',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('homeCardGlassBlurSummary')))
            .data,
        '12',
      );
      // 默认：一个图都没设 → 背景模糊禁用；卡片样式默认「都不显示」→ 两个开关都禁用。
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('backgroundBlurSlider')))
            .onChanged,
        isNull,
      );
      expect(
        tester
            .widget<Switch>(
              find.descendant(
                of: find.byKey(const Key('homeContentCardGlassSwitch')),
                matching: find.byType(Switch),
              ),
            )
            .onChanged,
        isNull,
        reason: '这一块还不是卡片 → 毛玻璃无从谈起（先选卡片样式）',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('★ 卡片样式选中之后开关可用，点一下写进 store', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final home = _MemoryHomeStore();
      await home.ensureLoaded();
      await home.saveCardStyle(HomeCardStyle.content);

      await tester.pumpWidget(settingsHost(home: home));
      await tester.pumpAndSettle();

      final switchFinder = find.descendant(
        of: find.byKey(const Key('homeContentCardGlassSwitch')),
        matching: find.byType(Switch),
      );
      expect(
        tester.widget<Switch>(switchFinder).onChanged,
        isNotNull,
        reason: '内容区已经是卡片 → 开关必须可用',
      );
      await tester.tap(find.byKey(const Key('homeContentCardGlassSwitch')));
      await tester.pumpAndSettle();
      expect(home.contentCardGlass, isTrue);
      // 打开之后：强度滑杆可用了。
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('homeCardGlassBlurSlider')))
            .onChanged,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

/// 设置页那两张卡的合体（**只走内存**，不碰 Hive —— 假异步区里写盘会挂住写锁）。
class _Cards extends StatelessWidget {
  const _Cards();

  @override
  Widget build(BuildContext context) => const Column(
    children: [SettingsHomeLayoutCard(), SettingsAppearanceCard()],
  );
}

class _MemoryBackgroundStore extends AppBackgroundStore {
  @override
  Future<void> ensureLoaded() async {}
}

class _MemoryHomeStore extends HomeLayoutStore {
  @override
  Future<void> ensureLoaded() async {}
}

class _FakePicker implements AppBackgroundPicker {
  _FakePicker(this.path);

  final String? path;

  @override
  Future<String?> pick() async => path;
}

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
