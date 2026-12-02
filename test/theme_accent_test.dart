/// 自定义主题色（2026-10-11 · 用户 ⑥ 「只给预设色板」）的守卫。
///
/// 本文件里**最重要的一条**是 ★★「换主题色后语义色逐个不变」：
/// 五育五色（[ZongceTone]）、等次色（[ZongceTone.gradeXxx]）、错误红
/// （[AppColors.errorFill] 家族）、及格 / 优秀绿（[TiceTone]）——那些颜色是
/// **「意思」不是「装饰」**，换了会让成绩页与综测页说谎。
///
/// 背景图那一套的守卫在 `test/app_background_test.dart`。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/status_palette.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';
import 'package:smarter_jxufe/features/settings/domain/theme_accent_names.dart';

/// 一条「语义色」的取值快照（键 = 人读得懂的名字，值 = 色）。
///
/// ⚠ **逐个列出**（不是"抄一份色板对象"）：守卫要能在某一条被接到
/// `scheme.primary` / `scheme.error` 上时**指名道姓地报出是哪一条变了**。
Map<String, Color> semanticColorsOf(BuildContext context, ThemeData theme) {
  final scheme = theme.colorScheme;
  return <String, Color>{
    // ── 五育五色（综测）────────────────────────────────────────────────
    'ZongceTone.deyu': ZongceTone.deyu,
    'ZongceTone.zhiyu': ZongceTone.zhiyu,
    'ZongceTone.tiyu': ZongceTone.tiyu,
    'ZongceTone.meiyu': ZongceTone.meiyu,
    'ZongceTone.laoyu': ZongceTone.laoyu,
    // ── 等次色（单项达标档位）──────────────────────────────────────────
    'ZongceTone.gradeOk': ZongceTone.gradeOk,
    'ZongceTone.gradeGood': ZongceTone.gradeGood,
    'ZongceTone.gradePass': ZongceTone.gradePass,
    'ZongceTone.gradeFail': ZongceTone.gradeFail,
    // ── 及格 / 优秀绿（体测等级）───────────────────────────────────────
    'TiceTone.excellent': TiceTone.excellent,
    'TiceTone.good': TiceTone.good,
    'TiceTone.pass': TiceTone.pass,
    'TiceTone.fail': TiceTone.fail,
    'TiceTone.unknown': TiceTone.unknown,
    // ── 错误红（`AppColors.errorFill` 家族）────────────────────────────
    'AppColors.errorFill': AppColors.errorFill(context),
    'AppColors.onErrorFill': AppColors.onErrorFill(context),
    'AppColors.errorBorder': AppColors.errorBorder(context),
    'scheme.error': scheme.error,
    'scheme.onError': scheme.onError,
    // ── 其余语义色板（同一条纪律：一律不动）────────────────────────────
    'StatusPalette.success': StatusPalette.success,
    'StatusPalette.retake': StatusPalette.retake,
    'MaterialsTone.category1': MaterialsTone.category1,
    'MaterialsTone.awardGold': MaterialsTone.awardGold,
    'ReadCreditTone.classic': ReadCreditTone.classic,
    'PlatformEntryTone.volunteer': PlatformEntryTone.volunteer,
  };
}

/// 在**某档主题**下读一遍语义色（必须真的进到 widget 树里 ——
/// `AppColors.errorFill` 这类是"取 context"的，测试要跟页面同一条路）。
Future<Map<String, Color>> semanticColorsUnder(
  WidgetTester tester,
  ThemeData theme,
) async {
  late Map<String, Color> captured;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) {
          captured = semanticColorsOf(context, theme);
          return const SizedBox();
        },
      ),
    ),
  );
  // ⚠ **必须 settle**：`MaterialApp` 内部是 `AnimatedTheme`（200ms），只 pump 一帧
  // 读到的是**换档之前**那一套 —— 那样"语义色不变"会靠"主题根本还没换"假绿。
  await tester.pumpAndSettle();
  return captured;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Directory? hiveDir;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync('theme_accent_test');
    Hive.init(hiveDir!.path);
    // ⚠ 与 `theme_dark_test.dart` 同因：box 必须在**真实异步区**里先开。
    // `Hive.openBox` 对同一个 box 名是"单飞"的 —— 第一次若发生 `testWidgets`
    // 的假异步区里，那条 future 永远不完成，后面任何一次 `openBox` 都会一直等它。
    await Hive.openBox<String>(themePrefsBoxName);
  });

  tearDownAll(() async {
    await Hive.close().timeout(
      const Duration(seconds: 2),
      onTimeout: () => <void>[],
    );
    try {
      hiveDir?.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('① 预设色板：五档、只有五档', () {
    test('五档且顺序 / 名字固定（校红 / 蓝 / 紫 / 石青 / 深灰）', () {
      expect(ThemeAccent.values.length, 5, reason: '用户 2026-10-11 拍板：只给预设色板');
      expect(ThemeAccent.values.map((a) => a.name).toList(), kThemeAccentNames);
      expect(ThemeAccent.values.map((a) => a.name).toList(), [
        'campusRed',
        'blue',
        'purple',
        'stoneBlue',
        'graphite',
      ]);
      expect(ThemeAccent.values.map((a) => a.label).toList(), [
        '校红',
        '蓝',
        '紫',
        '石青',
        '深灰',
      ]);
      expect(kThemeAccentDefault, ThemeAccent.campusRed);
    });

    test('默认档的浅 / 深两个实色 == 改造前那两个常量（逐值）', () {
      expect(ThemeAccent.campusRed.accentLight, kBrandRed);
      expect(ThemeAccent.campusRed.accentLight, const Color(0xFFC3282E));
      expect(ThemeAccent.campusRed.accentDark, kBrandRedDark);
      expect(ThemeAccent.campusRed.accentDark, const Color(0xFFF2555A));
      expect(ThemeAccent.campusRed.accentFor(Brightness.light), kBrandRed);
      expect(ThemeAccent.campusRed.accentFor(Brightness.dark), kBrandRedDark);
    });

    test('每档浅 / 深**是两个不同的值**（深色档不是浅色档）', () {
      for (final accent in ThemeAccent.values) {
        expect(
          accent.accentLight,
          isNot(accent.accentDark),
          reason: '${accent.name}：深色档要单独定死（照 cardAccent / cardAccentDark 的先例）',
        );
      }
    });

    test('五档的浅色实色互不相同（设置页五个色点分得开）', () {
      final lights = ThemeAccent.values.map((a) => a.accentLight).toSet();
      expect(lights.length, ThemeAccent.values.length);
      final darks = ThemeAccent.values.map((a) => a.accentDark).toSet();
      expect(darks.length, ThemeAccent.values.length);
    });

    test('themeAccentFromName：认得出 / 空 / 脏值 → null（回落默认档）', () {
      expect(themeAccentFromName('campusRed'), ThemeAccent.campusRed);
      expect(themeAccentFromName('graphite'), ThemeAccent.graphite);
      expect(themeAccentFromName(null), isNull);
      expect(themeAccentFromName(''), isNull);
      expect(themeAccentFromName('CAMPUSRED'), isNull);
      expect(themeAccentFromName('0xFF1565C0'), isNull, reason: '不许从盘上塞任意色值进来');
    });

    test('源码守卫：不许出现"任意取色"的入口（没有 Color 入参的 save）', () {
      final src = File('lib/features/settings/data/theme_prefs.dart')
          .readAsStringSync();
      expect(
        src.contains('saveAccent(ThemeAccent'),
        isTrue,
        reason: '主题色只接受预设档（ThemeAccent），不许收 Color',
      );
      expect(
        RegExp(r'saveAccent\(\s*Color').hasMatch(src),
        isFalse,
        reason: '用户 2026-10-11 拍板：不允许任意取色',
      );
    });
  });

  group('② 默认档 = 改造前逐值不变', () {
    test('appLightThemeOf / appDarkThemeOf 的默认档就是那两个常量', () {
      expect(identical(appLightThemeOf(kThemeAccentDefault), appLightTheme), isTrue);
      expect(identical(appDarkThemeOf(kThemeAccentDefault), appDarkTheme), isTrue);
      expect(appLightSchemeOf(kThemeAccentDefault), appLightScheme);
      expect(appDarkSchemeOf(kThemeAccentDefault), appDarkScheme);
    });

    test('默认档的浅色逐值（含 §3「纯白」口径：白系 R=G=B、surfaceTint = 白）', () {
      final s = appLightSchemeOf(kThemeAccentDefault);
      expect(s.primary, const Color(0xFFC3282E));
      expect(s.surface, const Color(0xFFFFFFFF));
      expect(s.surfaceContainerLowest, const Color(0xFFFFFFFF));
      expect(s.surfaceContainerLow, const Color(0xFFFAFAFA));
      expect(s.surfaceContainer, const Color(0xFFF5F5F5));
      expect(s.surfaceContainerHigh, const Color(0xFFF0F0F0));
      expect(s.surfaceContainerHighest, const Color(0xFFEBEBEB));
      expect(s.surfaceTint, const Color(0xFFFFFFFF));
    });

    test('派生结果缓存：同一档两次调用拿到同一个 ColorScheme 实例', () {
      expect(
        identical(
          appLightSchemeOf(ThemeAccent.blue),
          appLightSchemeOf(ThemeAccent.blue),
        ),
        isTrue,
        reason: 'fromSeed 每次都要现算整条色调板，别在每帧重建里重算',
      );
    });
  });

  group('③ 每档的主题本身（白系中性 / 强调色 = 该档）', () {
    test('★ 每档 × 明暗：白系一律 R=G=B、surfaceTint 就是底色本身', () {
      for (final accent in ThemeAccent.values) {
        for (final scheme in [
          appLightSchemeOf(accent),
          appDarkSchemeOf(accent),
        ]) {
          final dark = scheme.brightness == Brightness.dark;
          for (final c in [
            scheme.surface,
            scheme.surfaceContainerLowest,
            scheme.surfaceContainerLow,
            scheme.surfaceContainer,
            scheme.surfaceContainerHigh,
            scheme.surfaceContainerHighest,
            scheme.surfaceTint,
          ]) {
            final argb = c.toARGB32();
            final r = (argb >> 16) & 0xFF;
            final g = (argb >> 8) & 0xFF;
            final b = argb & 0xFF;
            expect(
              r == g && g == b,
              isTrue,
              reason: '${accent.name}（${dark ? '深' : '浅'}）：$c 不是中性灰白（§3「纯白」口径）',
            );
          }
          expect(
            scheme.surfaceTint,
            scheme.surface,
            reason: '${accent.name}：surfaceTint 必须 = 底色本身（否则 AppBar / Card 抬起时再染一层）',
          );
        }
      }
    });

    test('★ 每档 × 明暗：primary 就是该档登记的那两个实色', () {
      for (final accent in ThemeAccent.values) {
        expect(appLightSchemeOf(accent).primary, accent.accentLight);
        expect(appDarkSchemeOf(accent).primary, accent.accentDark);
      }
    });
  });

  group('④ ★★ 换主题色后语义色逐个不变（最重要的一条守卫）', () {
    for (final dark in [false, true]) {
      testWidgets('${dark ? '深色' : '浅色'}：五档主题色下的语义色都与默认档逐值相同', (
        tester,
      ) async {
        final baseline = await semanticColorsUnder(
          tester,
          dark ? appDarkTheme : appLightTheme,
        );
        expect(baseline.length, greaterThanOrEqualTo(24));

        for (final accent in ThemeAccent.values) {
          final theme = dark
              ? appDarkThemeOf(accent)
              : appLightThemeOf(accent);
          final actual = await semanticColorsUnder(tester, theme);
          for (final entry in baseline.entries) {
            expect(
              actual[entry.key],
              entry.value,
              reason:
                  '${accent.name}（${dark ? '深' : '浅'}）把语义色 ${entry.key} '
                  '改成了 ${actual[entry.key]} —— 那是「意思」不是「装饰」，'
                  '换了会让成绩页 / 综测页说谎',
            );
          }
        }
      });
    }

    testWidgets('★ 换档确实换了主色 / 强调色（不然上面那条"不变"可以靠"什么都不换"假绿）', (
      tester,
    ) async {
      final probe = <String, Color>{};
      Future<void> pumpWith(ThemeData theme, String tag) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Builder(
              builder: (context) {
                probe['$tag/scheme.primary'] = Theme.of(context)
                    .colorScheme
                    .primary;
                probe['$tag/fp.cardAccent'] = fp(context).cardAccent;
                probe['$tag/appCardAccent'] = appCardAccent(context);
                return const SizedBox();
              },
            ),
          ),
        );
        // ⚠ `MaterialApp` 的 theme 是 `AnimatedTheme`（200ms）：不 settle 就读到旧档。
        await tester.pumpAndSettle();
      }

      await pumpWith(appLightTheme, 'default');
      for (final accent in ThemeAccent.values) {
        await pumpWith(appLightThemeOf(accent), accent.name);
      }

      // 默认档 = 校红。
      expect(probe['default/scheme.primary'], const Color(0xFFC3282E));
      expect(probe['default/fp.cardAccent'], const Color(0xFFC3282E));
      expect(probe['default/appCardAccent'], const Color(0xFFC3282E));
      // 每档三个取值都一致，且**互不相同**（宫格的强调色就是它）。
      for (final accent in ThemeAccent.values) {
        expect(probe['${accent.name}/scheme.primary'], accent.accentLight);
        expect(probe['${accent.name}/fp.cardAccent'], accent.accentLight);
        expect(probe['${accent.name}/appCardAccent'], accent.accentLight);
      }
      expect(
        probe['blue/scheme.primary'],
        isNot(probe['default/scheme.primary']),
      );
      expect(probe['graphite/fp.cardAccent'], isNot(probe['blue/fp.cardAccent']));
    });

    testWidgets('★ 按钮底色跟着主题色走（FilledButton = primary）', (tester) async {
      Future<Color?> buttonColor(ThemeData theme) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {},
                  child: const Text('按钮'),
                ),
              ),
            ),
          ),
        );
        // 同上：theme 走 `AnimatedTheme`，不 settle 会读到换档前那一套。
        await tester.pumpAndSettle();
        final material = tester.widget<Material>(
          find
              .descendant(
                of: find.byType(FilledButton),
                matching: find.byType(Material),
              )
              .first,
        );
        return material.color;
      }

      expect(await buttonColor(appLightTheme), const Color(0xFFC3282E));
      expect(
        await buttonColor(appLightThemeOf(ThemeAccent.blue)),
        ThemeAccent.blue.accentLight,
      );
      expect(
        await buttonColor(appLightThemeOf(ThemeAccent.stoneBlue)),
        ThemeAccent.stoneBlue.accentLight,
      );
    });

    testWidgets('深色下按钮底色是**深色档**那一档（不是浅色实色）', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: appDarkThemeOf(ThemeAccent.purple),
          home: Scaffold(
            body: Center(
              child: FilledButton(onPressed: () {}, child: const Text('按钮')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(FilledButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, ThemeAccent.purple.accentDark);
    });
  });

  group('⑤ 偏好落盘：ThemeModeStore.accent', () {
    test('默认 = 校红；saveAccent 落盘且可被新实例读回', () async {
      final box = Hive.box<String>(themePrefsBoxName);
      await box.delete(themeAccentPrefsKey);

      final store = ThemeModeStore();
      expect(store.accent, kThemeAccentDefault, reason: '首装必须默认校红（= 改造前）');
      await store.ensureLoaded();
      expect(store.accent, kThemeAccentDefault);

      await store.saveAccent(ThemeAccent.blue);
      expect(store.accent, ThemeAccent.blue);
      expect(box.get(themeAccentPrefsKey), 'blue');

      final again = ThemeModeStore();
      await again.ensureLoaded();
      expect(again.accent, ThemeAccent.blue, reason: '下次启动要读回同一档');

      // 复位，免得影响同进程里别的用例。
      await again.saveAccent(kThemeAccentDefault);
      await box.delete(themeAccentPrefsKey);
    });

    test('saveAccent 同值不重复通知', () async {
      final store = ThemeModeStore();
      await store.ensureLoaded();
      var notifications = 0;
      store.addListener(() => notifications++);
      await store.saveAccent(ThemeAccent.graphite);
      expect(notifications, 1);
      await store.saveAccent(ThemeAccent.graphite);
      expect(notifications, 1);
      await store.saveAccent(kThemeAccentDefault);
      expect(notifications, 2);
    });

    test('盘上是脏值时回落默认档（不崩、不改盘）', () async {
      final box = Hive.box<String>(themePrefsBoxName);
      await box.put(themeAccentPrefsKey, 'octarine');
      final store = ThemeModeStore();
      await store.ensureLoaded();
      expect(store.accent, kThemeAccentDefault);
      expect(box.get(themeAccentPrefsKey), 'octarine', reason: '只读不写：脏值不许被"顺手"改写');
      await box.delete(themeAccentPrefsKey);
    });

    test('★ 深浅模式与主题色互不干扰（各自一个 key）', () async {
      final box = Hive.box<String>(themePrefsBoxName);
      await box.delete(themeAccentPrefsKey);
      final store = ThemeModeStore();
      await store.ensureLoaded();
      await store.save(ThemeMode.dark);
      await store.saveAccent(ThemeAccent.blue);
      expect(store.mode, ThemeMode.dark);
      expect(store.accent, ThemeAccent.blue);
      expect(box.get('themeMode'), 'dark');
      expect(box.get(themeAccentPrefsKey), 'blue');
      await store.save(ThemeMode.system);
      expect(store.accent, ThemeAccent.blue, reason: '改模式不许把主题色带回默认');
      await box.delete(themeAccentPrefsKey);
      await box.delete('themeMode');
    });

    test('★ 只读不写：ensureLoaded 在一个空 box 上不留任何 key（不许迁移写盘）', () async {
      final box = Hive.box<String>(themePrefsBoxName);
      final before = box.keys.toList();
      final store = ThemeModeStore();
      await store.ensureLoaded();
      expect(box.keys.toList(), before, reason: '§44.1.10：_load 里写盘会把每个建 store 的用例挂到超时');
    });
  });
}
