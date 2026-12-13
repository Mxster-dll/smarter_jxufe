/// 「页面跳转缝」的行为守卫（2026-09-20 立 · 架构审查 ⑦）。
///
/// 它替代了两条 feature → feature 的**反向导航边**（zongce → 材料库、student_info → 主页），
/// 那两条边各自与对方的数据依赖构成双向环。这里守三件事：
/// ① 注册 → 打开（push）真的到目标页；② **未注册时不抛、什么都不做**（单测常只 pump 一个
/// 页面、不走组装根）；③ `resetToServiceScreen` = 清栈换页，未注册时退化为 `popUntil(isFirst)`。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/navigation/desktop_history_request.dart';
import 'package:smarter_jxufe/core/navigation/route_history.dart';
import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/core/navigation/window_navigation.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';
import 'package:smarter_jxufe/features/settings/presentation/settings_screen.dart';
import 'package:smarter_jxufe/kernel/desktop_theme_host.dart' show DesktopThemeHost;
import 'package:smarter_jxufe/main.dart' as app;

Widget _host(void Function(BuildContext) onTap) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => onTap(context),
        child: const Text('go'),
      ),
    ),
  ),
);

void main() {
  setUp(clearServiceScreens);
  tearDown(clearServiceScreens);

  test('首页服务 ID 与桌面直达注册逐项对应，未开放页面不推断', () {
    app.installServiceScreens();
    final pages = homeDesktopPages();
    final registered = desktopServiceScreens();
    final expected = <String>{};
    for (final service in HomeServiceId.values) {
      if (service == HomeServiceId.ehall) {
        expect(service.desktopPageId, isNull);
        expect(registered, isNot(contains(kServiceEhall)));
        continue;
      }
      final id = service == HomeServiceId.grade ? kServiceGrades : service.name;
      expect(service.desktopPageId, id);
      expect(expected.add(id), isTrue);
      expect(pages[id]?.label, service.title);
      expect(registered, contains(id));
    }
    expect(pages.keys, unorderedEquals(expected));
  });

  test('主程序装配公开完整设置和独立分节，分节只构建指定内容', () {
    app.installServiceScreens();
    final history = RouteHistory();
    addTearDown(history.dispose);
    final navigation = WindowNavigation(history);
    final pages = navigation.snapshot()['pages'] as List;

    final expectedIds = {
      ...homeDesktopPages().keys,
      kServiceSettings,
      for (final section in SettingsSection.values) section.desktopPageId,
      kServiceIms,
      kServiceTeachingPlan,
      kServiceComprehensive,
      kServiceStudentInfo,
    };
    expect(pages.map((page) => page['id']), unorderedEquals(expectedIds));
    for (final id in expectedIds) {
      expect(DesktopThemeHost.validWindowPageId(id), isTrue, reason: id);
    }
    expect(pages, contains(equals({'id': kServiceSettings, 'label': '设置'})));
    final sectionPages = <String, SettingsSection>{};
    for (final page in pages.whereType<Map<String, Object?>>()) {
      final id = page['id'] as String;
      if (id == kServiceSettings || !id.startsWith(kServiceSettings)) continue;
      final screen = serviceScreenBuilder(id)!() as SettingsScreen;
      final section = screen.sections.single;
      expect(id, section.desktopPageId);
      expect(page['label'], '设置 · ${section.label}');
      sectionPages[id] = section;
    }
    expect(sectionPages['settingsCalendar'], SettingsSection.calendar);
    expect(sectionPages['settingsSchedule'], SettingsSection.schedule);
    expect(sectionPages.values, unorderedEquals(SettingsSection.values));
    expect(serviceScreenBuilder('settingsUnknown'), isNull);
    expect(navigation.dispatch(DesktopHistoryAction.open, 'settingsUnknown'), {
      'source': null,
    });
  });

  test('注册表：注册 / 查询 / 快照 / 清空', () {
    expect(hasServiceScreen(kServiceHome), isFalse);
    registerServiceScreen(kServiceHome, () => const Text('首页'));
    expect(hasServiceScreen(kServiceHome), isTrue);
    expect(registeredServiceScreens(), [kServiceHome]);
    clearServiceScreens();
    expect(registeredServiceScreens(), isEmpty);
  });

  testWidgets('已注册 → openServiceScreen 真的 push 到目标页', (tester) async {
    registerServiceScreen(kServiceMaterials, () => const Text('材料库'));
    await tester.pumpWidget(_host((c) => openServiceScreen(c, kServiceMaterials)));
    expect(find.text('材料库'), findsNothing);
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('材料库'), findsOneWidget);
  });

  testWidgets('未注册 → 不抛、什么也不做（返回 false）', (tester) async {
    var result = true;
    await tester.pumpWidget(
      _host((c) => result = openServiceScreen(c, 'nope')),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(find.text('go'), findsOneWidget, reason: '还在原页面上');
  });

  testWidgets('resetToServiceScreen（已注册）= 清栈换页', (tester) async {
    registerServiceScreen(kServiceHome, () => const Text('首页'));
    await tester.pumpWidget(
      _host(
        (c) => Navigator.of(c).push(
          MaterialPageRoute<void>(
            builder: (_) => TextButton(
              onPressed: () => resetToServiceScreen(c, kServiceHome),
              child: const Text('重置'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('go'), findsNothing, reason: '整栈被替换，旧页面不该还在');
  });

  testWidgets('resetToServiceScreen（未注册）退化为回根页', (tester) async {
    await tester.pumpWidget(
      _host(
        (c) => Navigator.of(c).push(
          MaterialPageRoute<void>(
            builder: (_) => TextButton(
              onPressed: () => resetToServiceScreen(c, 'nope'),
              child: const Text('重置'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(find.text('go'), findsOneWidget, reason: '回到根页面');
  });

  testWidgets('replaceServiceScreen（已注册）= 替换当前页，返回键不再回到旧页', (tester) async {
    registerServiceScreen(kServiceIms, () => const Text('教务'));
    await tester.pumpWidget(
      _host(
        (c) => Navigator.of(c).push(
          MaterialPageRoute<void>(
            builder: (_) => TextButton(
              onPressed: () => replaceServiceScreen(c, kServiceIms),
              child: const Text('换页'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('换页'));
    await tester.pumpAndSettle();
    expect(find.text('教务'), findsOneWidget);
    expect(find.text('换页'), findsNothing, reason: 'pushReplacement 不保留旧页');
  });

  testWidgets('replaceServiceScreen（未注册）不抛、返回 false', (tester) async {
    var result = true;
    await tester.pumpWidget(
      _host((c) {
        Navigator.of(c).push(
          MaterialPageRoute<void>(
            builder: (_) => TextButton(
              onPressed: () => result = replaceServiceScreen(c, 'nope'),
              child: const Text('换页'),
            ),
          ),
        );
      }),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('换页'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(find.text('换页'), findsOneWidget);
  });
}
