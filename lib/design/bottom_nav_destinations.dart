/// 底栏的 Flutter 图标与设置入口；可选目标的元数据由共享目录定义。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/core/navigation/bottom_nav_catalog.dart';
import 'package:smarter_jxufe/design/settings_section.dart';

export 'package:smarter_jxufe/core/navigation/bottom_nav_catalog.dart';

/// 真正的跳转由组装根注册；这里仅提供 Flutter 图标。
extension BottomNavDestinationAppearance on BottomNavDestination {
  IconData get icon => switch (this) {
    BottomNavDestination.home => Icons.home_outlined,
    BottomNavDestination.grades => Icons.grade_outlined,
    BottomNavDestination.ehall => Icons.apps_outlined,
    BottomNavDestination.schedule => Icons.calendar_today_outlined,
    BottomNavDestination.materials => Icons.folder_outlined,
    BottomNavDestination.studentInfo => Icons.person_outline,
    BottomNavDestination.ai => Icons.auto_awesome_outlined,
    BottomNavDestination.settings => Icons.settings_outlined,
  };
}

/// 底栏相关的页面声明哪一节设置（`paneAppBar(..., settingsSections: …)` 用）。
///
/// 唯一出处在这儿：主页（`home_screen.dart`）声明它，设置页的 `SettingsSection.bottomNav`
/// 与它同值 —— 两处写死字符串迟早会漂。
const List<SettingsSection> bottomNavSettingsSections = <SettingsSection>[
  SettingsSection.bottomNav,
];
