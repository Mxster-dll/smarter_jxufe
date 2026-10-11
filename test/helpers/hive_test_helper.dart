/// 测试时把「底栏偏好」的落盘关掉（2026-10-11 立）。
///
/// **为什么需要它**：`Hive.openBox` 在**没有 `Hive.init`** 时不是抛异常，而是返回一条
/// **永不完成**的 future（`hive_impl.dart:_openBox` → `_manager.open(name, null, …)` 挂住）。
/// 于是偏好 store 里那种「`.timeout(5s)` 兜底」的写法，在**假异步**的 `testWidgets`
/// 里会留下一个 **Pending timer** → 用例收尾判红，而失败信息指向的是**完全不相干的
/// 用例**（实测一次全量跑连累 8 例：`widget_test` / `settings_calendar_section_test` /
/// `settings_entry_test` / `theme_dark_test` / `ims_session_card_test` …，
/// 报的全是「Pending timers」，只有堆栈才指到真凶）。
///
/// 用法：在 `main()` 里调一次（放 `setUpAll` 里也行）——
///
/// ```dart
/// void main() {
///   disableBottomNavPersistence();
///   ...
/// }
/// ```
///
/// 已经自己 `Hive.init` 过的测试文件调这一条就够；这也意味着**没有任何测试**需要
/// 底栏偏好真的落盘（要验证解析 / 兜底逻辑的用例直接构造 `BottomNavPrefsStore`
/// 或走 `BottomNavConfig.decode`，见 `test/bottom_nav_test.dart`）。
library;

import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs.dart';

/// 把底栏偏好的落盘**全局关掉**（一个 Hive 调用都不发 → 一个定时器都不挂）。
void disableBottomNavPersistence() {
  BottomNavPrefsStore.disablePersistence = true;
}
