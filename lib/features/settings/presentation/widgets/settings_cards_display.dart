/// `settings_cards.dart` 的「display」一组（2026-10-08 架构审计第三轮 · 按类拆文件）。
///
/// 拆分自 `settings_cards.dart`（2297 行 / 20 个 widget 类）：调用方**不用改** —— 桶文件
/// `export` 了本文件。共用顶层件（`settingsClearSentinel` / `SettingsSubLabel`）留在桶里，
/// 故这里反向 import 桶文件（Dart 允许互相 import，见 AGENTS.md §33.4.4 ②）。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:smarter_jxufe/design/app_background.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/glass.dart';
import 'package:smarter_jxufe/shared/widgets/account_avatar.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/home/data/home_edit_mode.dart';
import 'package:smarter_jxufe/features/home/data/home_grid_prefs.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_gap.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_glass.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_radius.dart';
import 'package:smarter_jxufe/features/home/domain/home_card_style.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_picker.dart';
import 'package:smarter_jxufe/features/settings/data/app_background_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/theme_prefs.dart';
// ⚠ 反向 import 桶文件（Dart 允许互相 import，见文件头那段口径）：本件要用桶里
// 那个共用的 `SettingsSubLabel`。
import 'package:smarter_jxufe/features/settings/presentation/widgets/settings_cards.dart';
import 'package:smarter_jxufe/design/app_card.dart';

/// **置顶卡：「我的」**（2026-10-11 立 · 用户原话：
/// 「把"我的"移入设置页顶部置顶卡片，然后点击进入"我的"页」）。
///
/// 它替代了侧栏底部固定区原来那行**头像 +「我的」**（那一行连同头像一起撤掉，
/// 见 `home_sidebar.dart` 的 `HomeSidebarFooter` 说明）。
///
/// 三条口径：
/// - **置顶、且与分节无关**：由 `settings_screen` 放在列表**第一项**，不走
///   `SettingsSection` 过滤 —— 按节过滤时（如课表页只给 `liveClass`）它也在：
///   它不是"某一节"，而是这个页面的头部身份区。
/// - **点击的落点由调用方给**（[onOpen]）：设置页有两种上下文 —— 宫格视图是**整页**、
///   侧栏视图是**内嵌右栏** —— 由调用方按 `paneEmbedded` 决定整页 push 还是右栏换格。
///   本件**不自己导航**，免得在这个共享件里写一个只对一半上下文正确的跳转。
/// - **头像用 [AccountAvatar]**（与首页标题栏、原侧栏那行同一个件）：本地头像 →
///   姓名首字 → 通用图标，三级兜底。
class SettingsPinnedAccountCard extends StatelessWidget {
  /// 点它做什么（由调用方按上下文决定：整页 push / 右栏换格）。
  ///
  /// 为 null 时整张卡照画，只是不可点（`ListTile.onTap` 为 null 天然不响应）。
  final VoidCallback? onOpen;

  const SettingsPinnedAccountCard({super.key, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = fp(context).cardAccent;
    return AppCard(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: geCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: SettingsSubLabel(
              icon: Icons.person_outline,
              title: '我的',
              subtitle: '学籍个人信息 · 账号与登录',
              accent: accent,
            ),
          ),
          ListTile(
            key: const Key('settingsOpenProfile'),
            onTap: onOpen,
            contentPadding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            leading: const AccountAvatar(radius: 15),
            title: const Text(
              '进入「我的」',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '学号 / 姓名 / 学院专业 / 培养方案等',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            trailing: Icon(
              Icons.chevron_right,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 「生效范围」说明卡：把设置后的三处影响讲清楚。
class SettingsEffectCard extends StatelessWidget {
  final MyCampus? mine;

  const SettingsEffectCard({
      super.key,
      required this.mine});

  @override
  Widget build(BuildContext context) {
    // 先落到局部变量：公开字段无法参与空提升（non-promo public field）。
    final mine = this.mine;
    final lines = <String>[
      if (mine == null) ...[
        '电费绑定：进入更换面板时自动预选该校区，仍可手动更改',
        '学校地址：该校区条目置顶',
        '校区地图：该校区相关地图置顶',
      ] else ...[
        mine.supportsElectricity
            ? '电费绑定：自动预选「${mine.shortLabel}」，仍可手动更改'
            : '电费绑定：青山园校区无宿舍电费服务，绑定需手动选校区',
        '学校地址：「${mine.label}」已置顶',
        mine.mapEntryNames.isEmpty
            ? '校区地图：无对应地图条目'
            : '校区地图：「${mine.mapEntryNames.join('、')}」已置顶',
      ],
    ];

    return AppCard(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: geCardShape(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              mine == null ? '设置后将在三处生效：' : '当前已生效：',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: fp(context).cardAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        line,
                        style: const TextStyle(fontSize: 13, height: 19 / 13),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 「主页布局」卡：宫格视图 / 左侧导航栏（用户 2026-09-15 裁定）。
///
/// 切换入口**只在这里**（不往顶栏加按钮），选择落 Hive `homePrefs`
/// （`HomeLayoutStore`，改动即时通知 → 主页无需重进即跟随）；
/// 手机端恒为宫格，判定集中在 `features/home/domain/home_layout.dart`。
/// 「外观」节：跟随系统 / 浅色 / 深色（用户 2026-09-16 拍板，默认跟随系统）。
///
/// - 选择存 Hive（`features/settings/data/theme_prefs.dart`），`MaterialApp.themeMode`
///   直接 `watch` 同一个 store → 点一下立即整树重建，中间没有「先闪一次旧值」的空窗。
/// - 深色配色 = **A 中性深灰** + 亮红强调（`lib/design/app_ladder.dart` /
///   `lib/design/app_theme.dart`），取值来自用户过目过的
///   `design_preview/dark_mode_preview.html`。
/// - **2026-10-11 同卡再加三件**（用户 ⑥ 拍板，口径见
///   `docs/agents/51-自定义背景与主题色.md`）：
///   ① 主题色（五档预设，只换主色 / 强调色）；② 两张背景图（全应用 + 开屏，各带清除）；
///   ③ 遮罩不透明度滑杆。
class SettingsAppearanceCard extends ConsumerWidget {
  const SettingsAppearanceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final store = ref.watch(themeModeStoreProvider);
    final background = ref.watch(appBackgroundStoreProvider);
    final accent = fp(context).cardAccent;
    return AppCard(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: geCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final mode in ThemeMode.values)
            InkWell(
              key: Key('themeModeOption-${mode.name}'),
              onTap: () => store.save(mode),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      mode == store.mode
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: mode == store.mode
                          ? accent
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            themeModeLabel(mode),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            themeModeDescription(mode),
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.25,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 1),
          _accentSection(context, scheme, store),
          const Divider(height: 1),
          _backgroundSection(context, ref, scheme, background),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Text(
              '深色外观为中性深灰底 + 亮红强调色，卡片、文字、分隔线会一并切换；'
              '首次安装默认跟随系统。主题色只换主色 / 强调色 —— '
              '五育色、等次色、错误红、体测绿这些**语义色一律不动**'
              '（换了会让成绩页与综测页说谎）。',
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// **主题色**：五档预设（校红 / 蓝 / 紫 / 石青 / 深灰），横排一行。
  ///
  /// 用户 2026-10-11 拍板：「只换主色 / 强调色」「只给预设色板，不允许任意取色」。
  /// 一行摆开比五行列表好扫（与「侧栏位置」那四个方向按钮同一套排版语言）。
  /// ⚠ 色点是**当前亮度下那一档的实际取值**（浅色 `#C3282E` / 深色 `#F2555A`），
  /// 所以深色下点出来的圈就是用户接下来会看到的那个颜色。
  Widget _accentSection(
    BuildContext context,
    ColorScheme scheme,
    ThemeModeStore store,
  ) {
    final brightness = Theme.of(context).brightness;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '主题色',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '只换主色 / 强调色（按钮、节标题竖条、卡片图标底、各种强调）。'
            '五育色、等次色、错误红、及格 / 优秀绿是**语义色**，不会跟着变。',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final accent in ThemeAccent.values) ...[
                if (accent != ThemeAccent.values.first) const SizedBox(width: 8),
                Expanded(
                  child: _accentButton(
                    context,
                    scheme,
                    store,
                    accent,
                    brightness,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _accentButton(
    BuildContext context,
    ColorScheme scheme,
    ThemeModeStore store,
    ThemeAccent accent,
    Brightness brightness,
  ) {
    final selected = store.accent == accent;
    final swatch = accent.accentFor(brightness);
    // 选中态照本仓「胶囊高亮」那套（`sidebarPillDecoration` 的口径）：
    // 淡底 + 同色描边 + 加粗；未选中只留一圈发丝线。
    return InkWell(
      key: Key('themeAccentOption-${accent.name}'),
      onTap: () => store.saveAccent(accent),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.tint(context, swatch, 0.12) : null,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? swatch : AppColors.hairline(context, 0.4),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(color: swatch, shape: BoxShape.circle),
            ),
            const SizedBox(height: 4),
            Text(
              accent.label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? swatch : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// **背景图**：全应用一张 + 开屏一张（各带「清除」）+ 遮罩不透明度。
  ///
  /// 用户 2026-10-11 拍板的优先级（原话口径）：
  /// **单独设了开屏图 → 用开屏图；开屏留空 → 跟随应用背景；
  /// 两张都没设 → 回落到现有图书馆插画。**
  Widget _backgroundSection(
    BuildContext context,
    WidgetRef ref,
    ColorScheme scheme,
    AppBackgroundStore store,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '背景图',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '图片垫在卡片下、上面盖一层可调不透明度的遮罩（浅色白 / 深色黑灰）。'
          '卡片本身不透明，所以文字对比度与没铺背景时一致 —— 背景只在卡片缝里与'
          '页面边缘露出来。图片只记在本机（不复制、不进仓库）。',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.3,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        _backgroundImageRow(
          context,
          ref,
          scheme,
          title: '应用背景图',
          hint: '铺在所有页面上',
          valueKey: const Key('appBackgroundValue'),
          pickKey: const Key('appBackgroundPick'),
          clearKey: const Key('appBackgroundClear'),
          path: store.appImagePath,
          onPick: () => _pickBackground(context, ref, splash: false),
          onClear: () => unawaited(store.saveAppImage(null)),
        ),
        const Divider(height: 16),
        _backgroundImageRow(
          context,
          ref,
          scheme,
          title: '开屏背景图',
          hint: '留空 = 跟随应用背景；两张都留空就是现有的图书馆插画',
          valueKey: const Key('splashBackgroundValue'),
          pickKey: const Key('splashBackgroundPick'),
          clearKey: const Key('splashBackgroundClear'),
          path: store.splashImagePath,
          onPick: () => _pickBackground(context, ref, splash: true),
          onClear: () => unawaited(store.saveSplashImage(null)),
        ),
        const SizedBox(height: 6),
        _overlayRow(context, scheme, store),
        const SizedBox(height: 2),
        // 背景图自身的毛玻璃（用户 2026-10-11：「我希望背景图本身可以设置毛玻璃效果」）。
        _backgroundBlurRow(context, scheme, store),
      ],
    ),
  );

  /// 「背景模糊」那一行（滑杆 + 读数 + 恢复默认）。
  ///
  /// ⚠ 它糊的是**背景图自己**（不是卡片背后那种毛玻璃，卡片那部分在
  /// 「主页布局 → 卡片毛玻璃」）；`0` = 关，**默认就是关**。
  Widget _backgroundBlurRow(
    BuildContext context,
    ColorScheme scheme,
    AppBackgroundStore store,
  ) {
    final enabled = store.hasAnyImage;
    final label = TextStyle(
      fontSize: 12.5,
      height: 1.3,
      color: enabled ? scheme.onSurfaceVariant : scheme.outline,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '背景模糊',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: enabled ? scheme.onSurface : scheme.outline,
                  ),
                ),
              ),
              Text(
                glassBlurLabel(store.blur),
                key: const Key('backgroundBlurSummary'),
                style: label,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '把背景图自己糊掉（毛玻璃）。0 = 关闭；越大越糊，'
            '配上调淡的遮罩就是"磨砂墙纸"那种观感。',
            style: label,
          ),
          Slider(
            key: const Key('backgroundBlurSlider'),
            value: clampGlassBlur(store.blur),
            min: 0,
            max: kGlassBlurMax,
            // `divisions` 是**段数**（30 段 → 31 个刻度 0..30），与
            // `kGlassBlurStep`（1）同口径 —— 别只改一处。
            divisions: (kGlassBlurMax / kGlassBlurStep).round(),
            label: glassBlurLabel(store.blur),
            onChanged: enabled
                ? (next) => unawaited(store.saveBlur(snapGlassBlur(next)))
                : null,
          ),
          Row(
            children: [
              Text('0 = 关闭（默认）', style: label),
              const Spacer(),
              TextButton(
                key: const Key('backgroundBlurReset'),
                onPressed: enabled
                    ? () => unawaited(store.saveBlur(kBackgroundBlurDefault))
                    : null,
                child: const Text('恢复默认'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 一张图的选择行（标题 + 当前值 + 「选择图片」/「清除」）。
  Widget _backgroundImageRow(
    BuildContext context,
    WidgetRef ref,
    ColorScheme scheme, {
    required String title,
    required String hint,
    required Key valueKey,
    required Key pickKey,
    required Key clearKey,
    required String? path,
    required Future<void> Function() onPick,
    required VoidCallback onClear,
  }) {
    final chosen = (path ?? '').isNotEmpty;
    // ⚠ 「选过一张图但读不到」要**说出来**（2026-10-11 真机踩过）：文件被移走 / 删掉，
    // 或者进程本身没权限读那个目录时，背景层只会**静默不画** —— 用户看到的是
    // 「背景图没生效」，而界面上一个字都没有。这里用一个 stat 把它标出来。
    final unreadable = chosen && !File(path!).existsSync();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              TextButton.icon(
                key: pickKey,
                onPressed: () => unawaited(onPick()),
                icon: const Icon(Icons.image_outlined, size: 18),
                label: Text(chosen ? '更换图片' : '选择图片'),
              ),
              TextButton(
                key: clearKey,
                // 「清除」只在真的设了图时可用（否则按了没反应，像坏了）。
                onPressed: chosen ? onClear : null,
                child: const Text('清除'),
              ),
            ],
          ),
          Text(
            hint,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            // 只显示文件名：整条本机路径又长又含用户名（隐私），要全路径可看提示。
            chosen
                ? '当前：${p.basename(path!)}${
                    unreadable ? '  ⚠ 读不到这个文件' : ''
                  }'
                : '当前：未设置',
            key: valueKey,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              fontWeight: chosen ? FontWeight.w600 : FontWeight.w400,
              color: unreadable
                  ? scheme.error
                  : (chosen ? fp(context).cardAccent : scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  /// 「遮罩不透明度」那一行（滑杆 + 读数 + 恢复默认）。
  ///
  /// 用户 2026-10-11：「遮罩不透明度可调，深色下默认值单独一档」。
  /// 浅色默认 85%、深色默认 88%（两个常量，见 `lib/design/app_background.dart`）；
  /// 没动过滑杆时这里显示的是"默认"档，动过之后就是用户自己的值。
  Widget _overlayRow(
    BuildContext context,
    ColorScheme scheme,
    AppBackgroundStore store,
  ) {
    final brightness = Theme.of(context).brightness;
    final value = store.overlayAlphaFor(brightness);
    final isDefault = store.overlayAlpha == null;
    // 一张图都没设的时候遮罩无从谈起 → 压暗并禁用（照 `_cardGapRow` 的口径：
    // 藏起来用户会以为这功能不存在）。
    final enabled = store.hasAnyImage;
    final label = TextStyle(
      fontSize: 12.5,
      height: 1.3,
      color: enabled ? scheme.onSurfaceVariant : scheme.outline,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '遮罩不透明度',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: enabled ? scheme.onSurface : scheme.outline,
                  ),
                ),
              ),
              Text(
                '${(value * 100).round()}%${isDefault ? '（默认）' : ''}',
                key: const Key('backgroundOverlaySummary'),
                style: label,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '数字越大背景图越淡（100% = 完全看不见图）。'
            '深色下的默认档与浅色不同（更沉一点）。',
            style: label,
          ),
          Slider(
            key: const Key('backgroundOverlaySlider'),
            value: value,
            min: kAppBackgroundOverlayMin,
            max: kAppBackgroundOverlayMax,
            // `divisions` 是**段数**（35 段 → 36 个刻度），与
            // `kAppBackgroundOverlayStep`（0.01）同口径 —— 别只改一处。
            divisions:
                ((kAppBackgroundOverlayMax - kAppBackgroundOverlayMin) /
                        kAppBackgroundOverlayStep)
                    .round(),
            label: '${(value * 100).round()}%',
            onChanged: enabled
                ? (next) => unawaited(
                    store.saveOverlayAlpha(
                      // 滑杆自己会按 divisions 取整，这里再取一次两位小数：
                      // 落盘文本是两位小数，免得盘上与界面差半个刻度。
                      (next * 100).round() / 100,
                    ),
                  )
                : null,
          ),
          Row(
            children: [
              Text('越往右越淡', style: label),
              const Spacer(),
              TextButton(
                key: const Key('backgroundOverlayReset'),
                onPressed: enabled
                    ? () => unawaited(store.saveOverlayAlpha(null))
                    : null,
                child: const Text('恢复默认'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 选一张背景图并落盘（取消 → **给一句提示**；失败 → 提示原因，绝不改已有值）。
  ///
  /// ⚠ 「取消」也要说话（2026-10-11 真机踩过）：从前这里是 `if (path == null) return;`
  /// 的**静默返回** —— 文件对话框没弹出 / 弹出后被取消 / 平台选择器不可用时，
  /// 界面**一个字都没有**，用户看到的就是「背景图没生效」（查了半天才发现盘上那个
  /// box 一直是 0 字节 = 路径从没进过 store）。提示本身也是这两类故障的分界线：
  /// 点完**有**这句 = 选择器返回了空；点完**什么都没有** = 点没走到这里。
  Future<void> _pickBackground(
    BuildContext context,
    WidgetRef ref, {
    required bool splash,
  }) async {
    // ⚠ 先取 messenger（`await` 之后 `context` 可能已经不能用了）。
    final messenger = ScaffoldMessenger.maybeOf(context);
    final picker = ref.read(appBackgroundPickerProvider);
    final store = ref.read(appBackgroundStoreProvider);
    String? path;
    try {
      path = await picker.pick();
    } catch (error) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('选择图片失败：$error')));
      return;
    }
    if (path == null) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('没有拿到图片路径（对话框被取消，或系统选择器不可用）'),
          ),
        );
      return;
    }
    if (splash) {
      await store.saveSplashImage(path);
    } else {
      await store.saveAppImage(path);
    }
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            splash ? '已设为开屏背景（留空则跟随应用背景）' : '已设为全应用背景',
          ),
        ),
      );
  }
}

class SettingsHomeLayoutCard extends ConsumerWidget {
  const SettingsHomeLayoutCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final store = ref.watch(homeLayoutStoreProvider);
    final gridStore = ref.watch(homeGridStoreProvider);
    return AppCard(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: geCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // 「窄窗口自动收起侧栏」（用户 2026-10-10：「加一个在 900 时，侧边栏自动收起的
          // 设置项，默认开启」）。⚠ 只在选了**侧栏布局**时才显示 —— 宫格视图下这条线
          // 本来就不生效，摆一个按不动的开关只会让人困惑。
          if (store.layout == HomeLayout.sidebar)
            SwitchListTile(
              key: const Key('homeAutoCollapseSidebarSwitch'),
              value: store.autoCollapseSidebar,
              onChanged: (next) =>
                  unawaited(store.saveAutoCollapseSidebar(next)),
              title: const Text(
                '窄窗口自动收起侧栏',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '窗口宽度小于 900 时侧栏自动收成窄轨（之后仍可手动展开）',
                style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
              contentPadding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
            ),          for (final value in HomeLayout.values)
            InkWell(
              key: Key('homeLayoutOption-${value.name}'),
              onTap: () => store.save(value),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      value == store.layout
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: value == store.layout
                          ? fp(context).cardAccent
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            value.label,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            value.description,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.25,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Text(
              '侧栏视图只在电脑端生效（窗口宽度 ≥ '
              '${homeSidebarMinWidth.toInt()}px）；手机端始终是宫格视图。',
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const Divider(height: 1),
          // 卡片形态（用户 2026-10-09 二轮：「我希望 内容区一个卡片、侧栏一个卡片，
          // 然后都是在设置了可选的。可以都不显示为卡片样式」+「要阴影」）。
          // 四档 = 两块区域「选 / 不选」的全部组合；默认「都不显示」，
          // 与改造前逐像素一致（见 `HomeCardStyle` 与 `lib/design/card_frame.dart`）。
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '卡片样式',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              '把侧栏 / 内容区框成浮起的圆角卡片（带阴影），与窗口边缘留一道缝；'
              '只在侧栏视图（电脑端）下可见。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final value in HomeCardStyle.values)
            InkWell(
              key: Key('homeCardOption-${value.name}'),
              onTap: () => store.saveCardStyle(value),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      value == store.cardStyle
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: value == store.cardStyle
                          ? fp(context).cardAccent
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            value.label,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            value.description,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.25,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Divider(height: 1),
          // 卡片阴影（用户 2026-10-10 三十六轮：「我希望侧边栏内容卡片的阴影是可选的」；
          // 当面选定：**两块各自一个开关**、**默认没有阴影**）。
          // ⚠ 这两行只在**至少有一块是卡片**时才有意义（没有卡片就没有阴影可关）；
          // 但那样写会让设置页的分节随选择跳动，所以照旧常驻、只是把说明写清楚。
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '卡片阴影',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              '给上面对应的那张卡加一圈投影；关掉只影响阴影，'
              '圆角与描边照旧（卡片仍然分得出来）。默认关。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _cardShadowSwitch(
            context,
            scheme,
            key: const Key('homeSidebarCardShadowSwitch'),
            title: '侧栏卡片阴影',
            subtitle: '左侧导航栏那张卡的投影',
            value: store.sidebarCardShadow,
            onChanged: store.saveSidebarCardShadow,
          ),
          _cardShadowSwitch(
            context,
            scheme,
            key: const Key('homeContentCardShadowSwitch'),
            title: '内容卡片阴影',
            subtitle: '右侧内容区那张卡的投影',
            value: store.contentCardShadow,
            onChanged: store.saveContentCardShadow,
          ),
          const Divider(height: 1),
          // ── 卡片毛玻璃（用户 2026-10-11 追加：「内容卡片还可以独立设置毛玻璃效果」）──
          //
          // 当面拍板：① 两块**各自一个开关**（与上面的阴影成对）；② 强度**共用一条滑杆**
          // （只有"哪张卡磨砂"是各自独立的）；③ ⚠ 卡片底因此**变半透明**，所以
          // 不透明度有**下限**（浅 0.65 / 深 0.70，正文仍过 WCAG AA，算账见
          // `lib/design/glass.dart`）——这是本轮唯一一处**故意偏离**「卡片保持不透明」
          // 既有口径的地方，且**只在开关打开时生效**（默认关 = 逐像素一致）。
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '卡片毛玻璃',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              '把上面对应的那张卡**磨砂化**（糊掉卡片背后的东西）。'
              '要看得见效果得先铺背景图（卡片背后得有东西可糊），'
              '而且毛玻璃时**不画阴影**（阴影会从半透明卡底里透进来，糊成一圈脏边）。'
              '卡片底会变成半透明 —— 不透明度有下限，保证卡上的字仍然读得清。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _cardGlassSwitch(
            context,
            scheme,
            key: const Key('homeSidebarCardGlassSwitch'),
            title: HomeCardGlassTarget.sidebar.label,
            subtitle: HomeCardGlassTarget.sidebar.description,
            value: store.sidebarCardGlass,
            enabled: store.cardStyle.sidebarIsCard,
            onChanged: store.saveSidebarCardGlass,
          ),
          _cardGlassSwitch(
            context,
            scheme,
            key: const Key('homeContentCardGlassSwitch'),
            title: HomeCardGlassTarget.content.label,
            subtitle: HomeCardGlassTarget.content.description,
            value: store.contentCardGlass,
            enabled: store.cardStyle.contentIsCard,
            onChanged: store.saveContentCardGlass,
          ),
          _cardGlassBlurRow(context, scheme, store),
          const Divider(height: 1),
          // **侧栏贴哪一边**（用户 2026-10-11：「我希望可以设置侧边栏的位置在上下左右，
          // 其中在上下时，文本改成竖向显示」）。
          //
          // ⚠ **只在选了侧栏视图时显示**：宫格视图下压根没有侧栏，摆一排按不动的方向
          // 只会让人困惑（与上面那个「窄窗口自动收起侧栏」同一条口径）。
          if (store.layout == HomeLayout.sidebar)
            _sidebarSideRow(context, scheme, store),
          if (store.layout == HomeLayout.sidebar) const Divider(height: 1),
          // 卡片间距（用户 2026-10-09 三轮原话：「我希望卡片与卡片之间的距离为 2a、
          // 卡片与窗口之间（卡片与标题栏之间的距离不受此限制）的距离为 a；
          // 然后 a 可以通过设置调」）。滑杆按 `kCardGapStops` 吸附，落盘整数文本。
          _cardGapRow(context, scheme, store),
          const Divider(height: 1),
          // 宫格聚合（用户 2026-09-21 需求）：拖动说明 + 恢复默认布局。
          // 拖动/合并发生在**主页宫格**上，这里只放口径说明与兜底按钮
          // （用户 2026-09-11 裁定「偏好入口一律收在设置页」）。
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '宫格聚合',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  '长按功能本身（图标 / 文字那一块）只拖动这一个功能；长按卡片其余部分'
                  '（功能四周的空白与格与格之间的缝）拖动整张卡片。'
                  '拖到另一张卡片的边缘（最外侧约三分之一）'
                  '松手即合并成一张卡片，拖到卡片中间不会合并、而是把压到的卡片挤开让位。'
                  '聚合卡片可以是不规则形状，互补的形状能相互嵌合。'
                  '下面打开「编辑模式」后回到主页：卡片里出现分割线，点分割线断开这一处，'
                  '退出时仍然连着的会自动接回去；该模式下拖动不必长按（按下即可拖，'
                  '也可以点一下拿起、再点一下放下），点空白处可把拿起的卡片放下。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                // 编辑模式开关（用户 2026-09-21 十三轮原话：「我希望标题栏不显示编辑模式按钮和
                // 重置按钮，这两个都放到设置里」）—— 原来这枚剪刀按钮在主页顶栏，位置太显眼、
                // 也容易误触；开关本身是跨页面的一次性状态，见 [homeEditModeProvider]。
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '编辑模式',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    Switch(
                      key: const Key('homeEditModeSwitch'),
                      value: ref.watch(homeEditModeProvider),
                      onChanged: (next) => _setEditMode(context, ref, next),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _gridSummary(gridStore),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      key: const Key('homeGridReset'),
                      // 先退出编辑模式再重置：那些「断开」是临时状态，退出时会结算落盘
                      // （见 §17.10），留着会让「恢复默认布局」看起来没生效。
                      onPressed: () {
                        _setEditMode(context, ref, false);
                        unawaited(gridStore.reset());
                      },
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('恢复默认布局'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// **侧栏贴哪一边**：四选一（上 / 下 / 左 / 右）。
  ///
  /// 用户 2026-10-11：「我希望可以设置侧边栏的位置在上下左右，其中在上下时，
  /// 文本改成竖向显示」。
  ///
  /// 四个选项**横排**（一行四个按钮）而不是竖排四行：这一节是"方向"，
  /// 一行摆开正好对应"上/下/左/右"这个空间概念，比四行文字列表好扫。
  /// 每个按钮带一个指向该边的箭头图标 —— 用户全局偏好里写过「界面优先用 icon」。
  Widget _sidebarSideRow(
    BuildContext context,
    ColorScheme scheme,
    HomeLayoutStore store,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '侧栏位置',
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '选「上 / 下」时侧栏横在内容上方或下方，文字改成**逐字竖排**'
          '（「课程」→ 课在上、程在下），收起时缩成一条细横轨。',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.3,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final side in HomeSidebarSide.values) ...[
              if (side != HomeSidebarSide.values.first) const SizedBox(width: 8),
              Expanded(
                child: _sidebarSideButton(context, scheme, store, side),
              ),
            ],
          ],
        ),
      ],
    ),
  );

  Widget _sidebarSideButton(
    BuildContext context,
    ColorScheme scheme,
    HomeLayoutStore store,
    HomeSidebarSide side,
  ) {
    final selected = store.sidebarSide == side;
    final accent = fp(context).cardAccent;
    return InkWell(
      key: Key('homeSidebarSide-${side.name}'),
      onTap: () => store.saveSidebarSide(side),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        // 选中态照本仓"胶囊高亮"那套（`sidebarPillDecoration` 的口径）：
        // 淡底 + 发丝描边 + 加粗 —— 与侧栏里选中一行是同一个语言。
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.tint(context, accent, 0.12) : null,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accent : AppColors.hairline(context, 0.4),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              switch (side) {
                HomeSidebarSide.top => Icons.vertical_align_top,
                HomeSidebarSide.bottom => Icons.vertical_align_bottom,
                HomeSidebarSide.left => Icons.align_horizontal_left,
                HomeSidebarSide.right => Icons.align_horizontal_right,
              },
              size: 20,
              color: selected ? accent : scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 4),
            Text(
              side.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? accent : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 「卡片阴影」那一行（一行开关）。  ///
  /// 用户 2026-10-10 三十六轮：「我希望侧边栏内容卡片的阴影是可选的」——
  /// 两块**各自的**开关、**默认关**（口径见 `features/home/domain/home_card_shadow.dart`）。
  ///
  /// ⚠ 与 [_cardGapRow] 不同，这里**不**按"有没有卡片"禁用：给一张暂时不是卡片的区域
  /// 先开好阴影是合理的（回头把卡片样式选上就生效），禁用反而要多解释一句。
  Widget _cardShadowSwitch(
    BuildContext context,
    ColorScheme scheme, {
    required Key key,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => InkWell(
    key: key,
    onTap: () => onChanged(!value),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.25,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    ),
  );

  /// 「卡片毛玻璃」那一行开关（与 [_cardShadowSwitch] 同一套排版）。
  ///
  /// ⚠ 与阴影开关**不同**：毛玻璃只在**那一块真的是卡片**时才有意义
  /// （没有卡片边界可裁，糊出来的是"整个区域一片糊"）—— 所以按
  /// `cardStyle` 判据压暗禁用（照 [_cardGapRow] 的口径：禁用而不是藏起来），
  /// 并说明"先去上面把这一块选成卡片"。
  Widget _cardGlassSwitch(
    BuildContext context,
    ColorScheme scheme, {
    required Key key,
    required String title,
    required String subtitle,
    required bool value,
    required bool enabled,
    required ValueChanged<bool> onChanged,
  }) => InkWell(
    key: key,
    onTap: enabled ? () => onChanged(!value) : null,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: enabled ? scheme.onSurface : scheme.outline,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  enabled
                      ? subtitle
                      : '$subtitle（先把上面「卡片样式」里的这一块选成卡片）',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.25,
                    color: enabled ? scheme.onSurfaceVariant : scheme.outline,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            value: value,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    ),
  );

  /// 「毛玻璃强度」那一行（滑杆 + 读数 + 恢复默认）。
  ///
  /// 两块卡片**共用**这一条强度；两个开关都关着时压暗并禁用（照 [_cardGapRow] 口径）。
  Widget _cardGlassBlurRow(
    BuildContext context,
    ColorScheme scheme,
    HomeLayoutStore store,
  ) {
    final enabled = store.sidebarCardGlass || store.contentCardGlass;
    final label = TextStyle(
      fontSize: 12.5,
      height: 1.3,
      color: enabled ? scheme.onSurfaceVariant : scheme.outline,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '毛玻璃强度',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: enabled ? scheme.onSurface : scheme.outline,
                  ),
                ),
              ),
              Text(
                glassBlurLabel(store.cardGlassBlur),
                key: const Key('homeCardGlassBlurSummary'),
                style: label,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '两块卡片共用的模糊强度（σ）；越大越糊。',
            style: label,
          ),
          Slider(
            key: const Key('homeCardGlassBlurSlider'),
            value: clampGlassBlur(store.cardGlassBlur),
            min: 0,
            max: kGlassBlurMax,
            divisions: (kGlassBlurMax / kGlassBlurStep).round(),
            label: glassBlurLabel(store.cardGlassBlur),
            onChanged: enabled
                ? (next) =>
                      unawaited(store.saveCardGlassBlur(snapGlassBlur(next)))
                : null,
          ),
          Row(
            children: [
              Text('默认 ${glassBlurLabel(kCardGlassBlurDefault)}', style: label),
              const Spacer(),
              TextButton(
                key: const Key('homeCardGlassBlurReset'),
                onPressed: enabled
                    ? () => unawaited(
                        store.saveCardGlassBlur(kCardGlassBlurDefault),
                      )
                    : null,
                child: const Text('恢复默认'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 「卡片间距」那一行（滑杆 + 当前派生量）。只在**有卡片**时才有意义，所以
  /// 「都不显示」时压暗并禁用（不是藏起来：藏了用户会以为这功能不存在）。
  Widget _cardGapRow(
    BuildContext context,
    ColorScheme scheme,
    HomeLayoutStore store,
  ) {
    final enabled = store.cardStyle.anyCard;
    final gap = cardGapMetricsOf(store.cardGap);
    final label = TextStyle(
      fontSize: 12.5,
      height: 1.3,
      color: enabled ? scheme.onSurfaceVariant : scheme.outline,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '卡片间距',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: enabled ? scheme.onSurface : scheme.outline,
                  ),
                ),
              ),
              Text(
                '卡片之间 ${_num(gap.between)} · 距窗口 ${_num(gap.edge)}',
                key: const Key('homeCardGapSummary'),
                style: label,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '设定值 a = ${_num(store.cardGap)}：卡片与卡片之间、卡片与窗口左 / 右 / 底边'
            '的距离都是 a（与标题栏之间不留缝，不受此限）。',
            style: label,
          ),
          Slider(
            key: const Key('homeCardGapSlider'),
            value: store.cardGap,
            min: kCardGapMin,
            max: kCardGapMax,
            // **每 1 像素一档**（用户 2026-10-09 十四轮：「我希望卡片间距可以调整的最小
            // 步长应该是 1，现在是 2」）。`divisions` = 22 **段** → 23 个刻度
            // （2, 3, …, 24，每段正好 1），与 `kCardGapStops`（2..24 全部整数，23 格）
            // 同口径；`snapCardGap` 在现行档位表下是恒等映射，留着当"落盘值必在允许
            // 集合内"的保险。
            // ⚠ **别只改这里不改 `kCardGapStops`**：上一版的 bug 就是"滑杆每格 1、
            // 档位表却很稀"，拖到 5 被吸附回 4/6，看起来像步长 2。
            divisions: (kCardGapMax - kCardGapMin).round(),
            label: _num(store.cardGap),
            onChanged: enabled
                ? (next) => unawaited(store.saveCardGap(snapCardGap(next)))
                : null,
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text('a 越小越紧凑', style: label),
              const Spacer(),
              TextButton(
                key: const Key('homeCardGapReset'),
                onPressed: enabled
                    ? () => unawaited(store.saveCardGap(kCardGapDefault))
                    : null,
                child: const Text('恢复默认'),
              ),
            ],
          ),
          const Divider(height: 20),
          // 卡片圆角：用户 2026-10-09 十五轮「我希望卡片圆角大小也是可控的」。
          Row(
            children: [
              Expanded(
                child: Text(
                  '卡片圆角',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: enabled ? scheme.onSurface : scheme.outline,
                  ),
                ),
              ),
              Text(
                '${_num(store.cardRadius)} px',
                key: const Key('homeCardRadiusSummary'),
                style: label,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '区域卡片的圆角大小；0 = 直角（纯色块 + 投影）。'
            '只影响侧栏 / 内容区这两张区域卡片，不影响页面里的小卡。',
            style: label,
          ),
          Slider(
            key: const Key('homeCardRadiusSlider'),
            value: store.cardRadius,
            min: kCardRadiusMin,
            max: kCardRadiusMax,
            // 每 1 像素一档：`divisions` 是**段数**（28 段 → 29 个刻度 0..28），
            // 与 `kCardRadiusStops`（0..28 每个整数，29 格）同口径 ——
            // 与间距那条同一教训（十四轮），别让两处口径不一致。
            divisions: (kCardRadiusMax - kCardRadiusMin).round(),
            label: _num(store.cardRadius),
            onChanged: enabled
                ? (next) => unawaited(store.saveCardRadius(snapCardRadius(next)))
                : null,
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text('0 = 直角，越大越圆', style: label),
              const Spacer(),
              TextButton(
                key: const Key('homeCardRadiusReset'),
                onPressed: enabled
                    ? () => unawaited(store.saveCardRadius(kCardRadiusDefault))
                    : null,
                child: const Text('恢复默认'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 去掉小数的整数写法（档位都是整数，`6.0` 读起来别扭）。
  String _num(double value) =>
      value == value.roundToDouble() ? value.round().toString() : '$value';

  /// 拨「编辑模式」开关（原主页顶栏的剪刀按钮）。
  ///
  /// 提示给在**这里**：用户拨开关时人在设置页，而模式生效在主页 —— 不说明一句，
  /// 回到主页前完全看不到反馈（宫格此时多半还在屏幕外）。
  void _setEditMode(BuildContext context, WidgetRef ref, bool next) {
    ref.read(homeEditModeProvider.notifier).state = next;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('homeGridEditHint'),
          duration: const Duration(seconds: 4),
          content: Text(
            next
                ? '编辑模式已打开：回到主页，卡片里会出现分割线（点分割线断开 / 接回），'
                      '拖动也不必长按'
                : '已退出编辑模式：真的分成两块的才保留',
          ),
        ),
      );
  }

  /// 聚合布局现状（给用户一句「现在是什么状态」）。
  String _gridSummary(HomeGridStore store) {
    final layout = store.layout;
    if (layout == null) return '当前为默认布局（未自定义）。';
    final groups = layout.groupCount;
    return '已自定义：${layout.tiles.length} 张卡片'
        '${groups > 0 ? '，其中 $groups 张是聚合卡片' : ''}。';
  }
}
