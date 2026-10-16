/// 侧栏底部固定区（设置 / 我的）在**右侧内容区**显示的口径。
///
/// 用户 2026-10-09 五轮原话：「我们目前『侧边栏』模式下，设置和我的页都不是在右侧
/// 内容区显示，而是进入一个子页面，我希望与其他功能页统一」。
///
/// 这里守三件事：
/// 1. **装配**：`home_screen.dart` 那两行的 onTap 走 `_selectFooter`（选中右栏），
///    不再 `openSettings` / `push`；页面经跳转缝取（`home` 不许 import 别家页面）。
/// 2. **内嵌 chrome**：设置页 / 我的页走 `paneAppBar` —— 内嵌首路由时整条导航栏不画
///    （与别的内嵌功能页同口径，见 §19）。
/// 3. **行为**：`HomeDetailPane` 把设置页当面板首路由时，注入 `PaneScope(embedded: true)`
///    且页面**没有** AppBar；底部固定区的行有选中态（与目录行同一套观感）。
library;

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/breakpoints.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/home/presentation/home_detail_pane.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';
import 'package:smarter_jxufe/features/home/presentation/home_sidebar.dart';
import 'package:smarter_jxufe/features/settings/presentation/settings_screen.dart';

import 'helpers/hive_test_helper.dart';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('装配守卫（源码）', () {
    test('侧栏底部两行改成「选中右栏」，不再 push 子页面', () {
      final src = _read('lib/features/home/presentation/home_screen.dart');
      // ⚠ 2026-10-11 起底部两行是「AI 助手 / 设置」：「我的」整行撤掉（连同头像搬进
      // 设置页顶部置顶卡），AI 从**顶部固定项**移到这里（用户当轮两条口径）。
      expect(src, contains('_selectFooter(HomeSidebarFooter.ai)'));
      expect(src, contains('_selectFooter(HomeSidebarFooter.settings)'));
      expect(
        src.contains('openSettings(context)'),
        isFalse,
        reason: '侧栏底部不再是「打开设置页」的跳转入口（宫格标题栏那颗还在用 openSettings）',
      );
      expect(src, contains('_selectedFooter'));
      // 两行都要显示选中态（侧栏底部也是右栏内容来源之一）。
      expect(src, contains('selected: footer == HomeSidebarFooter.ai'));
      expect(src, contains('selected: footer == HomeSidebarFooter.settings'));
    });

    test('页面一律经跳转缝取：home 不 import 别家 presentation 页面', () {
      final src = _read('lib/features/home/presentation/home_screen.dart');
      expect(src, contains('serviceScreenBuilder('));
      expect(src, contains('kServiceSettings'));
      expect(src, contains('kServiceStudentInfo'));
      expect(
        src.contains('features/settings/presentation/settings_screen.dart'),
        isFalse,
        reason: 'home → 设置页 这条边 2026-09-20 已收口到跳转缝',
      );
      expect(
        src.contains('features/ims/student_info/presentation'),
        isFalse,
        reason: '「我的」也改走跳转缝（原先直接 import 页面）',
      );
    });

    test('跳转缝提供了「取 builder 不 push」的入口，组装根注册了「我的」', () {
      final seam = _read('lib/core/navigation/service_nav.dart');
      expect(seam, contains('ServiceScreenBuilder? serviceScreenBuilder'));
      expect(seam, contains("const String kServiceStudentInfo"));
      final main = _read('lib/main.dart');
      expect(
        main,
        contains('registerServiceScreen(kServiceStudentInfo'),
        reason: '组装根必须注册「我的」——侧栏右栏要嵌它',
      );
      expect(main, contains('SettingsScreen()'));
    });

    test('设置页 / 我的页的导航栏走 paneAppBar（内嵌时整条不画）', () {
      final settings = _read(
        'lib/features/settings/presentation/settings_screen.dart',
      );
      expect(settings, contains('paneAppBar('));
      expect(
        settings.contains('appBar: AppBar('),
        isFalse,
        reason: '裸 AppBar 在内嵌模式下也会画出来（就是「进了一个子页面」的观感）',
      );
      final mine = _read(
        'lib/features/ims/student_info/presentation/student_info_screen.dart',
      );
      expect(mine, contains('paneAppBar('));
      expect(mine.contains("AppBar(title: const Text('我的')"), isFalse);
    });
  });

  group('行为：内嵌面板', () {
    setUp(() async {
      final dir = Directory.systemTemp.createTempSync('home_pane_test');
      Hive.init(dir.path);
      // ⚠ 下面那条用例把**完整设置页**当面板首路由（`SettingsScreen()`）——
      // 它现在也含「底部导航」卡（2026-10-16 补挂），那个 store 有自己的 Hive
      // 兜底（5 秒超时 + runZonedGuarded），必须按它作者的说明关掉落盘，
      // 否则会多出一条 Pending timer / zone 异常把用例判红。
      disableBottomNavPersistence();
      for (final name in const [
        'myCampusPrefs',
        'schoolCalendarPrefs',
        'tsgxsPrefs',
        'homeLayoutPrefs',
        'windowBarPrefs',
      ]) {
        await Hive.openBox<String>(name);
      }
      addTearDown(() async {
        await Hive.close();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
    });

    testWidgets('设置页当面板首路由：有 PaneScope(embedded) 且整条导航栏不画', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: HomeDetailPane(
                paneKey: 'settings',
                builder: () => const SettingsScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(
        find.byType(AppBar),
        findsNothing,
        reason: '内嵌首路由不画导航栏（§19：侧栏已高亮「设置」，再写一遍是重复信息）',
      );
      // PaneScope 在页面上方，页面自己也能查到（paneIsRoot 才成立）。
      expect(
        paneIsRoot(tester.element(find.byType(SettingsScreen))),
        isTrue,
      );
    });

    testWidgets('面板 id 换人 = 换 Navigator（路由栈天然重置）', (tester) async {
      expect(
        HomeDetailPane.navKeyOfId('settings'),
        isNot(HomeDetailPane.navKeyOfId('profile')),
      );
      expect(
        HomeDetailPane.navKeyOfId('settings').toString(),
        contains('settings'),
      );
    });

    testWidgets('底部固定区的行有选中态（胶囊底色 + 淡描边 + 字重）', (tester) async {
      // ⚠ 2026-10-09 十轮起侧栏选中态改成**圆角胶囊**（`sidebarPillDecoration`）：
      // 不再有左侧指示条 —— 判据 = 胶囊那层的 `color` / `border` 有没有，别再看
      // `border.left`（未选中时 `border` 是 null）。
      Widget row({required bool selected}) => MaterialApp(
        home: Scaffold(
          body: HomeSidebarFooterRow(
            leading: const Icon(Icons.settings_outlined, size: 18),
            label: '设置',
            selected: selected,
            onTap: () {},
          ),
        ),
      );

      BoxDecoration pill() {
        final decorated = tester
            .widgetList<Container>(
              find.ancestor(
                of: find.text('设置'),
                matching: find.byType(Container),
              ),
            )
            .where((c) => c.decoration != null);
        return decorated.first.decoration! as BoxDecoration;
      }

      await tester.pumpWidget(row(selected: false));
      // ⚠ 胶囊是 `AnimatedContainer`（`HomeSidebar.pillDuration` = 200ms）：
      // 同一次用例里连续 `pumpWidget` 会**复用同一个 State**，于是换选中态的那一刻
      // 动画才在 t=0 起步 —— 不把时间推过去，量到的还是**上一档**的装饰
      //（2026-10-16 修：从前这两条断言在「选中」那一步读到 color=null 而红）。
      await tester.pump(HomeSidebar.pillDuration);
      expect(pill().color, isNull, reason: '未选中：没有底色');
      expect(pill().border, isNull, reason: '未选中：没有描边');

      await tester.pumpWidget(row(selected: true));
      await tester.pump(HomeSidebar.pillDuration);
      expect(pill().color, isNotNull, reason: '选中：有胶囊底色');
      expect(pill().border, isNotNull, reason: '选中：有一圈淡描边');
      expect(pill().borderRadius, isNotNull);
      final text = tester.widget<Text>(find.text('设置'));
      expect(text.style!.fontWeight, FontWeight.w600);
    });

    testWidgets('底部行选中时「数据一览」不再高亮（用户 2026-10-09 五轮报的 bug）', (tester) async {
      // 判据：`selectedTitle == null` 不足以说明「概览被选中」—— 底部固定区的两行
      // 不是目录条目，选中它们时 selectedTitle 也是 null。传 `overviewSelected: false`
      // 之后，侧栏上下一同高亮的情况必须消失。
      //
      // ⚠⚠ 探针在 2026-10-16 换成「**那块会飞的高亮框落在哪一行**」：
      // 2026-10-10 三十一轮起，目录行 / 概览行**不再各自画胶囊**（`_rowShell` 只留几何，
      // 注释写明「高亮本身由侧栏那一层唯一一个会飞的框负责」）—— 于是从前那条
      // 「取文本之上第一个带 decoration 的 Container，看它的 color 有没有」
      // 会先撞上**侧栏底色那层**（`surfaceContainerLow`，恒定有色）→ 每一行都被判成高亮。
      // 新判据与 `home_sidebar_test.dart` 的飞行框断言同源，而且更直接：
      // 框的**中心**落在哪一行的中心上，就是哪一行在亮（`pillVerticalInset` 那类
      // 内缩对中心不产生影响，所以不用记账）。
      const footerSettingsKey = Key('probeFooterSettings');
      Widget sidebar({
        required String? selectedTitle,
        required bool overviewSelected,
        bool footerSelected = false,
        bool settingsSelected = false,
      }) => MaterialApp(
        home: Scaffold(
          body: HomeSidebar(
            entries: [
              HomeServiceEntry(
                icon: Icons.book_outlined,
                title: '课程',
                subtitle: '',
                group: HomeServiceGroup.ims,
                accent: const Color(0xFFC3282E),
                builder: () => const SizedBox.shrink(),
                onTap: () {},
              ),
            ],
            selectedTitle: selectedTitle,
            overviewSelected: overviewSelected,
            footerSelected: footerSelected,
            settingsSelected: settingsSelected,
            onOverview: () {},
            onSelect: (_) {},
            // 真实底部固定区的一行（② 要选中它，看框会不会留在概览上）。
            footer: HomeSidebarFooterRow(
              key: footerSettingsKey,
              leading: const Icon(Icons.settings_outlined, size: 18),
              label: '设置',
              selected: settingsSelected,
              onTap: () {},
            ),
          ),
        ),
      );

      Key rowKeyOf(String label) => switch (label) {
        homeSidebarOverviewTitle => const Key('homeSidebarOverview'),
        '设置' => footerSettingsKey,
        _ => Key('homeSidebarItem-$label'),
      };

      /// 那一行此刻是不是被高亮框盖着。
      ///
      /// 找不到框 = 谁都没高亮（例如底部行选中时框会先消失 / 落到底部行）。
      bool isHighlighted(String label) {
        final pill = find.byKey(const Key('homeSidebarFlyingPill'));
        if (pill.evaluate().isEmpty) return false;
        final dy = tester.getCenter(pill.first).dy;
        final rowDy = tester.getCenter(find.byKey(rowKeyOf(label)).first).dy;
        return (dy - rowDy).abs() <= 2;
      }

      /// 换一档选中态：⚠ 必须把胶囊的动画时间推过去。
      ///
      /// 胶囊是 `AnimatedContainer`（`HomeSidebar.pillDuration` = 200ms），而连续
      /// `pumpWidget` 复用同一个 State → 刚换档时量到的还是**上一档**的装饰
      ///（2026-10-16 修：从前第 ② 步会读到「数据一览」仍高亮而红，判据本身没错）。
      Future<void> pumpSidebar({
        required String? selectedTitle,
        required bool overviewSelected,
        bool footerSelected = false,
        bool settingsSelected = false,
      }) async {
        await tester.pumpWidget(
          sidebar(
            selectedTitle: selectedTitle,
            overviewSelected: overviewSelected,
            footerSelected: footerSelected,
            settingsSelected: settingsSelected,
          ),
        );
        await tester.pump(HomeSidebar.pillDuration);
        await tester.pump();
      }

      // ① 概览态：概览高亮、服务行与底部行都不高亮。
      await pumpSidebar(selectedTitle: null, overviewSelected: true);
      expect(isHighlighted('数据一览'), isTrue);
      expect(isHighlighted('课程'), isFalse);
      expect(isHighlighted('设置'), isFalse);

      // ② 底部「设置」选中（selectedTitle 仍是 null）：那块飞行的框**退回不画**
      //    ——底部固定区那两行不是滚动区里的条目，它们画**自己的**胶囊
      //    （见上一条用例）；关键是上方「数据一览」与目录行都不许留着高亮
      //    （这正是用户 2026-10-09 五轮报的那个 bug）。
      await pumpSidebar(
        selectedTitle: null,
        overviewSelected: false,
        footerSelected: true,
        settingsSelected: true,
      );
      expect(
        find.byKey(const Key('homeSidebarFlyingPill')),
        findsNothing,
        reason: '飞行框只服务滚动区里的条目；底部两行的胶囊自己画',
      );
      expect(
        isHighlighted('数据一览'),
        isFalse,
        reason: '底部「设置 / 我的」选中时，上方「数据一览」不许留着高亮',
      );
      expect(isHighlighted('课程'), isFalse);

      // ③ 选中某个服务：只有那一行亮。
      await pumpSidebar(selectedTitle: '课程', overviewSelected: false);
      expect(isHighlighted('数据一览'), isFalse);
      expect(isHighlighted('课程'), isTrue);
      expect(isHighlighted('设置'), isFalse);
    });
  });

  group('窄屏阈值唯一（2026-10-10 方案 B）', () {
    test('★ 页面侧栏阈值 == 顶栏窄屏阈值 == 600（两处必须同值）', () {
      // 用户先看到「两个阈值各变一次」的怪象：页面 900 换宫格、顶栏 600 换排布。
      // 方案 B 把两条合成一条 —— 这条守卫就是钉住「合成」这件事。
      final layout = File(
        'lib/features/home/domain/home_layout.dart',
      ).readAsStringSync();
      expect(layout, contains('const double homeSidebarMinWidth = 600;'));
      expect(Breakpoints.narrow, 600);
      // 自动收起那条线另有其人（900），别混用。
      expect(layout, contains('const double homeSidebarAutoCollapseWidth = 900;'));
    });

    test('设置页「主页布局」卡有「窄窗口自动收起侧栏」开关（默认开）', () {
      final card = File(
        'lib/features/settings/presentation/widgets/settings_cards_display.dart',
      ).readAsStringSync();
      expect(card, contains('homeAutoCollapseSidebarSwitch'));
      expect(card, contains('saveAutoCollapseSidebar'));
      final prefs = File(
        'lib/features/home/data/home_layout_prefs.dart',
      ).readAsStringSync();
      expect(
        prefs,
        contains('bool _autoCollapseSidebar = true;'),
        reason: '用户 2026-10-10：默认开启',
      );
    });
  });
}