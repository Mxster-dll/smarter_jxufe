/// **主题强调色的预设色板**（唯一出处 · 2026-10-11 立）。
///
/// 用户 2026-10-11 拍板（`docs/待办细化-2026-10-11.md` ⑥）：
/// **只给预设色板**（校红 / 蓝 / 紫 / 石青 / 深灰），**不允许任意取色**。
/// 理由（原话口径）：任意取色很容易选出一个「看着像综测不及格」的主题，
/// 且语义色撞色没法自动兜。
///
/// ## 三条铁律（改这里之前先读）
/// 1. **只换主色 / 强调色**：`ColorScheme.primary`（按钮、节标题竖条、各种强调）
///    与它派生出来的那一族。**语义色一律不动** —— 五育五色（[ZongceTone]）、
///    等次色（[ZongceTone.gradeXxx]）、错误红（[AppColors.errorFill] 家族）、
///    及格 / 优秀绿（[TiceTone]）。**那些颜色是「意思」不是「装饰」**，
///    换了会让成绩页与综测页说谎。守卫 = `test/theme_accent_test.dart` 的
///    ★「换主题色后语义色逐个不变」。
/// 2. **派生仍走主题**：`app_theme.dart` 用这里的 `accentLight` 当
///    `ColorScheme.fromSeed` 的种子（与从校红 `#C3282E` 派生完全同一条路），
///    **页面里不许改值**（仓库守卫钉着「页面里不许出现 `Color(0x…)`」，
///    唯一白名单是课程色板 `schedule_tone.dart`）。
/// 3. **浅深两档各自定死**（照 `FeaturePalette.cardAccent` / `cardAccentDark`
///    的先例）：深色档**不是** `featureTone(浅色档)` —— 那会得到 `#D96368`
///    而非用户拍板的亮红 `#F2555A`（见 `feature_palette.dart` 的注释）。
///
/// ## 为什么两个值都登记在这里（而不是只登记种子）
/// `ColorScheme.fromSeed` 只吃一个种子色，深色下的 `primary` 由它按色调板取
/// —— 那会得到 M3 的浅色调（校红会变成 `#FFB4AB` 那种发白的粉，正是
/// 2026-09-16 用户否掉的那一版）。所以每档都给出**浅 / 深两个实色**，
/// `app_theme.dart` 在 `.copyWith(primary: …)` 里用它们覆写。
///
/// 对比度（WCAG，全部按 `test/theme_accent_test.dart` 实测口径）：
/// | 档 | 浅色 primary 压白底 | 深色 primary 压 `#121212` | 深色 onPrimary(#1A1A1A) 压 primary |
/// |---|---|---|---|
/// | 校红 | 6.35:1 | 5.55:1 | 5.16:1 |
/// | 蓝 | 5.74:1 | 8.43:1 | 7.77:1 |
/// | 紫 | 9.39:1 | 7.90:1 | 7.29:1 |
/// | 石青 | 6.60:1 | 7.74:1 | 7.13:1 |
/// | 深灰 | 9.65:1 | 7.29:1 | 6.72:1 |
library;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/features/settings/domain/theme_accent_names.dart';

export 'package:smarter_jxufe/features/settings/domain/theme_accent_names.dart'
    show kThemeAccentNames;

/// 主题强调色的五档预设（**顺序即设置页里的排列顺序**）。
///
/// ⚠ **不许加"任意取色"**（用户 2026-10-11 拍板）：枚举里加成员是「加一档预设」，
/// 加一个 `Color` 入参才是「任意取色」—— 后者会让语义色撞色没法兜。
enum ThemeAccent {
  /// 校红（默认档，= 校徽红 `#C3282E`；与改造前逐值一致）。
  campusRed('校红', Color(0xFFC3282E), Color(0xFFF2555A)),

  /// 蓝（Material Blue 800 / 300 档）。
  blue('蓝', Color(0xFF1565C0), Color(0xFF64B5F6)),

  /// 紫（Material Purple 800 / 200 档）。
  purple('紫', Color(0xFF6A1B9A), Color(0xFFCE93D8)),

  /// 石青（传统色名 · 深青，Material Teal 800 / 300 档）。
  stoneBlue('石青', Color(0xFF00695C), Color(0xFF4DB6AC)),

  /// 深灰（中性档：让强调色退到后面，界面只剩深浅灰）。
  graphite('深灰', Color(0xFF37474F), Color(0xFF90A4AE));

  const ThemeAccent(this.label, this.accentLight, this.accentDark);

  /// 设置页里显示的名字。
  final String label;

  /// 浅色主题的 `primary`（同时是 `ColorScheme.fromSeed` 的种子）。
  final Color accentLight;

  /// 深色主题的 `primary`（**单独定死**，不是 `featureTone` 的结果）。
  final Color accentDark;

  /// 按亮度取强调色。
  Color accentFor(Brightness brightness) =>
      brightness == Brightness.dark ? accentDark : accentLight;
}

/// 默认档 = **校红**（= 改造前那条唯一取值；`appLightTheme` / `appDarkTheme`
/// 就是这一档，逐值不变）。
const ThemeAccent kThemeAccentDefault = ThemeAccent.campusRed;

/// 盘上存的档名 → 枚举；空 / 认不出 → `null`（调用方回落默认档）。
///
/// ⚠ 与 `themeModeFromName` 同口径：**认不出返回 null、不回落到 `values.first`**
/// —— 盘上是脏值时，「保持默认」与「落到第一档」在这一版恰好同值（都是校红），
/// 但语义必须分开写（以后默认档换了才不会被脏值带走）。
ThemeAccent? themeAccentFromName(String? name) {
  if (name == null || !kThemeAccentNames.contains(name)) return null;
  for (final accent in ThemeAccent.values) {
    if (accent.name == name) return accent;
  }
  return null;
}
