/// 「系统托盘」设置卡的 widget 测试 —— 口径见 `docs/agents/57-系统托盘.md`。
///
/// ⚠ **本文件刻意不碰 Hive**（也不 `Hive.init`）：`saveCloseToTray` 会经由
/// `ensureLoaded()` 去开 box，而没初始化时 `Hive.openBox` 抛的错会让这条用例判红；
/// 初始化了更糟 —— `testWidgets` 的假异步区里那次 `box.put` 永远不会完成，
/// 收尾的 `Hive.close()` 会一直等它（2026-11-07 实测：整条用例卡死在 tearDownAll）。
/// 所以这里只验「卡片画不画 / 文案对不对」；拨开关的**接线**（落盘 + 推给原生）
/// 由 `desktop_tray_test.dart` 的源码守卫逐字断言，落盘语义由那边的普通 `test()` 覆盖。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/settings/data/window_bar_prefs.dart';
import 'package:smarter_jxufe/features/settings/presentation/widgets/settings_cards_window.dart';

Widget _host({
  required WindowBarPrefsStore store,
  required TargetPlatform platform,
}) => ProviderScope(
  overrides: [windowBarPrefsProvider.overrideWith((ref) => store)],
  child: MaterialApp(
    theme: ThemeData(platform: platform),
    home: const Scaffold(body: SettingsWindowBarCard()),
  ),
);

void main() {
  testWidgets('Windows 上画「系统托盘」小节；默认是「收进托盘」', (tester) async {
    final store = WindowBarPrefsStore();
    await tester.pumpWidget(
      _host(store: store, platform: TargetPlatform.windows),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('系统托盘'), findsOneWidget);
    expect(find.byKey(const Key('windowBarCloseToTray')), findsOneWidget);
    expect(find.text('关闭窗口时收进托盘'), findsOneWidget);
    expect(store.closeToTray, isTrue);
    // 默认值下副标题要说明「藏起来之后还在后台跑」，别让人以为是退出了。
    expect(find.textContaining('应用继续在后台跑'), findsOneWidget);
  });

  testWidgets('窄屏（手机）上整卡不画：没有窗口 chrome 就没有托盘设置', (tester) async {
    await tester.pumpWidget(
      _host(store: WindowBarPrefsStore(), platform: TargetPlatform.android),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('windowBarCloseToTray')), findsNothing);
    expect(find.text('系统托盘'), findsNothing);
  });
}
