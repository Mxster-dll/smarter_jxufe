/// 移动端底部导航栏（悬浮毛玻璃胶囊）可放的目标条目 —— **id 与显示名的唯一出处**。
///
/// 2026-10-11 立 · 用户原话：「我希望复刻一个 vsc-ui 项目中同款移动端底部导航栏，
/// 包括动画效果」+「默认：左圆钮是 ai 功能；中间显示主页、成绩、智慧江财；右圆钮为设置。
/// 然后每一项都可以设置，但是加起来至多 6 项，左右圆钮无项时，隐藏不显示」。
///
/// ⚠ **分工**（与 `settings_section.dart` 同一套路）：
/// - 本文件只放**纯数据**（id / 显示名 / 图标 / 默认落在哪一格），`lib/core/` 与
///   `lib/features/` 都能引，不会造成 core → feature 的反向依赖；
/// - **真正的落地实现**（哪个 id 构造哪个页面）由组装根 `lib/main.dart` 的
///   `_installBottomNav()` 装进来 —— 那里本来就知道所有模块（见 `service_nav.dart`
///   开头的同一段理由）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/settings_section.dart';

/// 一条目标怎么落地。
enum BottomNavKind {
  /// 走跳转缝的服务页（`lib/core/navigation/service_nav.dart`）：点击 = `openServiceScreenById`。
  service('服务页'),

  /// 不走跳转缝的一次性动作（AI 对话页这类不在缝里注册的页面）：
  /// 实现由 `lib/main.dart` 注入（`openBottomNavAction`）。
  action('动作');

  const BottomNavKind(this.label);

  final String label;
}

/// 两侧圆钮的槽位（用户：「左圆钮是 ai 功能…右圆钮为设置…无项时隐藏不显示」）。
enum BottomNavSide {
  left('左侧圆钮'),
  right('右侧圆钮');

  const BottomNavSide(this.label);

  final String label;
}

/// 一条候选目标。
@immutable
class BottomNavDestination {
  const BottomNavDestination({
    required this.id,
    required this.label,
    required this.icon,
    this.kind = BottomNavKind.service,
    this.defaultSide,
  });

  /// 落盘用的稳定标识（**改名不许改它**，否则用户已选的配置会丢）。
  final String id;

  /// 胶囊里那一行小字 / 设置页选择器里的名字。
  final String label;

  /// 图标（Material Icons —— 本仓不用 emoji，见 AGENTS.md §3）。
  final IconData icon;

  final BottomNavKind kind;

  /// 默认落在哪颗圆钮上（null = 默认在中心导航条里）。
  ///
  /// 只影响**默认值**：用户改过之后以 `bottomNavPrefs` 里落盘的为准。
  final BottomNavSide? defaultSide;
}

/// all 候选目标（顺序 = 设置页选择器里的顺序）。
///
/// ⚠ 与 `features/home/presentation/home_service_catalog.dart`（32 条首页磁贴）**不是
/// 一张表**：那张表是「首页能进的所有服务」，这里是「够格放到底栏的少数几个」。
/// 判据 = 高频 + 能独立成页（底栏最多 6 项，塞满反而难用）。
const List<BottomNavDestination> kBottomNavDestinations = <BottomNavDestination>[
  BottomNavDestination(
    id: 'home',
    label: '主页',
    icon: Icons.home_outlined,
  ),
  BottomNavDestination(
    id: 'grades',
    label: '成绩',
    icon: Icons.grade_outlined,
  ),
  BottomNavDestination(
    id: 'ehall',
    label: '智慧江财',
    icon: Icons.apps_outlined,
  ),
  BottomNavDestination(
    id: 'schedule',
    label: '课表',
    icon: Icons.calendar_today_outlined,
  ),
  BottomNavDestination(
    id: 'materials',
    label: '材料库',
    icon: Icons.folder_outlined,
  ),
  BottomNavDestination(
    id: 'studentInfo',
    label: '我的',
    icon: Icons.person_outline,
  ),
  BottomNavDestination(
    id: 'ai',
    label: 'AI 助手',
    icon: Icons.auto_awesome_outlined,
    kind: BottomNavKind.action,
    defaultSide: BottomNavSide.left,
  ),
  BottomNavDestination(
    id: 'settings',
    label: '设置',
    icon: Icons.settings_outlined,
    defaultSide: BottomNavSide.right,
  ),
];

/// 中心导航条最多几项（用户：「加起来至多 6 项」）。
const int kBottomNavMaxItems = 6;

/// 底栏相关的页面声明哪一节设置（`paneAppBar(..., settingsSections: …)` 用）。
///
/// 唯一出处在这儿：主页（`home_screen.dart`）声明它，设置页的 `SettingsSection.bottomNav`
/// 与它同值 —— 两处写死字符串迟早会漂。
const List<SettingsSection> bottomNavSettingsSections = <SettingsSection>[
  SettingsSection.bottomNav,
];

/// 按 id 取一条（未登记返回 null）。
BottomNavDestination? bottomNavDestinationById(String id) {
  for (final d in kBottomNavDestinations) {
    if (d.id == id) return d;
  }
  return null;
}

/// 默认的中心导航条（用户 2026-10-11 指定：主页 / 成绩 / 智慧江财）。
List<String> get kBottomNavDefaultItems => const <String>[
  'home',
  'grades',
  'ehall',
];

/// 默认落在那颗圆钮上的 id（没有则 null = 默认不显示）。
String? kBottomNavDefaultSide(BottomNavSide side) {
  for (final d in kBottomNavDestinations) {
    if (d.defaultSide == side) return d.id;
  }
  return null;
}
