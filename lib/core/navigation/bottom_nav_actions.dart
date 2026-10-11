/// 底栏「动作型」条目的注册表（不在跳转缝里注册的那些页面）。
///
/// 2026-10-11 立。绝大多数底栏条目都是**服务页**（`service_nav.dart` 注册、按 id 打开）；
/// 只有 AI 助手这类「不属于任何服务目录」的页面走这里 —— 它挂在同一个 id 空间下，
/// 由组装根 `lib/main.dart` 注入实现（**组装根职责**：它本来就知道所有模块）。
///
/// ⚠ 未注册时静默返回 false（与 `openServiceScreenById` 同口径）：单测常常不起组装根，
/// 抛异常会把无关用例打红；底栏那边也会因此**根本不画这一格**。
library;

import 'package:flutter/material.dart';

/// id → 打开动作（不返回 Widget：动作自己决定怎么开）。
typedef BottomNavAction = void Function();

/// AI 助手（左圆钮的默认项，2026-10-11）。
///
/// 它不在服务目录的服务页集合里 —— 是「能查所有服务」的对话页，没有自己的注册 id，
/// 所以走这里而不是 [registerServiceScreen]。
const String kBottomNavAi = 'ai';

final Map<String, BottomNavAction> bottomNavActionBuilders =
    <String, BottomNavAction>{};

/// 组装根用：注册一个动作型条目（重复注册覆盖，便于测试替换）。
void registerBottomNavAction(String id, BottomNavAction action) {
  bottomNavActionBuilders[id] = action;
}

/// 是否已注册。
bool hasBottomNavAction(String id) => bottomNavActionBuilders.containsKey(id);

/// 执行；未注册什么都不做并返回 false。
bool openBottomNavAction(String id) {
  final action = bottomNavActionBuilders[id];
  if (action == null) return false;
  action();
  return true;
}

/// 清空注册表（**只给测试用**：注册表是全局单例，用例之间要隔离）。
@visibleForTesting
void clearBottomNavActions() => bottomNavActionBuilders.clear();
