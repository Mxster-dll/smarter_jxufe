/// 移动端底部导航栏的行为守卫（2026-10-11 立）。
///
/// 守四件事：
/// ① **纯逻辑**：条目注册表、指示器定位公式、显示判据；
/// ② **偏好**：`bottomNavPrefs` 的容错解析（缺字段 / 坏 JSON / 未登记 id / 超上限）；
/// ③ **高亮记账**：`BottomNavController` 按路由栈取最上面那条声明 + `BottomNavClaim`
///    真的声明得到（底栏在 Navigator 之上，这层记账是唯一的高亮来源）；
/// ④ **渲染**：胶囊条目 / 滑动指示器 / 圆钮「无项时收成 0 宽」/ 点击回调。
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/core/navigation/bottom_nav_actions.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_claim.dart';
import 'package:smarter_jxufe/core/navigation/bottom_nav_controller.dart';
import 'package:smarter_jxufe/core/navigation/navigator_key.dart';
import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/design/bottom_nav_bar.dart';
import 'package:smarter_jxufe/design/bottom_nav_destinations.dart';
import 'package:smarter_jxufe/design/bottom_nav_host.dart';
import 'package:smarter_jxufe/design/bottom_nav_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/home/data/home_layout_prefs.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs.dart';
import 'package:smarter_jxufe/features/settings/presentation/widgets/settings_cards_bottom_nav.dart';
import 'package:smarter_jxufe/main.dart';

/// 宿主接线那组用的 Navigator（跳转缝要 `attachServiceNavigator` 才开得了页面）。
final navigatorKeyForTest = GlobalKey<NavigatorState>();

/// 动作型条目被点了几次。
int aiOpened = 0;

/// 宿主那组会连带建起 `homeLayoutStoreProvider`（它自己 `ensureLoaded()` 读 Hive）
/// —— 不初始化 Hive 会当场抛 `You need to initialize Hive or provide a path`。
late Directory _hiveDir;

BottomNavItem _item(String id, String label) =>
    BottomNavItem(id: id, label: label, icon: Icons.circle_outlined);

Widget _bar({
  List<BottomNavItem> center = const <BottomNavItem>[],
  BottomNavItem? left,
  BottomNavItem? right,
  String? activeId,
  String? activeSlot,
  void Function(String id)? onTap,
  BottomNavMaterial material = BottomNavMaterial.glass,
}) => MaterialApp(
  home: Scaffold(
    body: Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: BottomNavBar(
            centerItems: center,
            leftItem: left,
            rightItem: right,
            activeId: activeId,
            activeSlot: activeSlot,
            material: material,
            onTap: onTap,
          ),
        ),
      ],
    ),
  ),
);

/// WCAG 相对亮度 / 对比度（守卫用：官方《应用UX体验标准》要求
/// 图标与标题文字对背景 > 3:1、正文 > 4.5:1 —— 这是**上架硬性项**）。
double _srgb(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _srgb(c.r) + 0.7152 * _srgb(c.g) + 0.0722 * _srgb(c.b);

/// [fg] 压在 [bg] 上的对比度（两者都可带 α，先合成）。
double _contrast(Color fg, Color bg) {
  final a = fg.a;
  final composited = Color.from(
    alpha: 1,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
  final l1 = _luminance(composited), l2 = _luminance(bg);
  final hi = l1 > l2 ? l1 : l2, lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

/// 「底栏容器色压在最糟的页面色上」——深色最糟是纯黑、浅色最糟是纯白。
Color _barSurface(BottomNavGlass glass, Color pageColor) {
  final a = glass.background.a;
  return Color.from(
    alpha: 1,
    red: glass.background.r * a + pageColor.r * (1 - a),
    green: glass.background.g * a + pageColor.g * (1 - a),
    blue: glass.background.b * a + pageColor.b * (1 - a),
  );
}

void main() {
  setUpAll(() async {
    // 宿主那组会连带建 `homeLayoutStoreProvider`（它自己读 Hive 偏好）。
    _hiveDir = Directory.systemTemp.createTempSync('bottom_nav_test');
    Hive.init(_hiveDir.path);
    // 底栏偏好 box **提前开好**：`_openBoxQuietly` 只有在 `isBoxOpen` 为真时才走
    // 「同步取、不挂定时器」那条路；首次 `openBox` 会带上 5 秒超时定时器，
    // 而 `testWidgets` 收尾会因「Pending timers」判红。
    await Hive.openBox<String>(bottomNavPrefsBoxName);
    // 主页布局偏好：真实组装根那例会经 `homeLayoutStoreProvider` 读它（box 名 `homePrefs`）。
    await Hive.openBox<String>(homePrefsBoxName);
  });  tearDownAll(() async {
    // 不用 `Hive.close()`：本文件里几个 store 还挂在内存里，close 在测试收尾阶段
    // 容易卡住（实测 `tearDownAll` 挂了 12 分钟才失败）。删临时目录即可。
    try {
      _hiveDir.deleteSync(recursive: true);
    } catch (_) {
      // 临时目录删不掉不影响结论。
    }
  });

  group('① 条目注册表', () {
    test('id 唯一、标签非空、默认项都在表里', () {
      final ids = kBottomNavDestinations.map((d) => d.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'id 不许重复');
      for (final d in kBottomNavDestinations) {
        expect(d.label, isNotEmpty, reason: '${d.id} 缺标签');
      }
      for (final id in kBottomNavDefaultItems) {
        expect(
          bottomNavDestinationById(id),
          isNotNull,
          reason: '默认项 $id 不在注册表里',
        );
      }
    });

    test('用户 2026-10-11 指定的默认：主页 / 成绩 / 智慧江财 + 左 AI + 右 设置', () {
      expect(kBottomNavDefaultItems, ['home', 'grades', 'ehall']);
      expect(kBottomNavDefaultSide(BottomNavSide.left), 'ai');
      expect(kBottomNavDefaultSide(BottomNavSide.right), 'settings');
      expect(kBottomNavMaxItems, 6);
    });

    test('默认配置就是那一套（未落盘时底栏画什么）', () {
      final c = BottomNavConfig.defaults;
      expect(c.items, ['home', 'grades', 'ehall']);
      expect(c.left, 'ai');
      expect(c.right, 'settings');
    });

    test('「底部导航」节声明唯一出处', () {
      expect(bottomNavSettingsSections, [SettingsSection.bottomNav]);
    });

    test('★ id 不许漂：注册表 id 与跳转缝 / 动作注册表的常量同值', () {
      // 漂开的后果是「设置页勾得上、底栏却什么都不发生」（`_resolveOne` 找不到
      // builder 就静默不画那一格）—— 而注册表是 `const`、没法直接引用那些常量
      // （跨文件 `const` 不能拼进 `const` 字符串），只能在这里钉死。
      final ids = kBottomNavDestinations.map((d) => d.id).toSet();
      for (final service in <String>[
        kServiceHome,
        kServiceGrades,
        kServiceEhall,
        kServiceMaterials,
        kServiceStudentInfo,
        kServiceSettings,
      ]) {
        expect(ids, contains(service), reason: '服务 id $service 不在底栏注册表里');
      }
      expect(ids, contains(kBottomNavAi), reason: 'AI 动作 id 不在底栏注册表里');
      // 课表那条走的是 ImsTab 的 schedule 入口（`kServiceIms` 只到菜单页）。
      expect(ids, contains('schedule'));
    });
  });

  group('① 指示器定位公式（与 Row 的 flex:1 排布同一套）', () {
    test('第 0 项贴左缘、末项右缘对齐、等距', () {
      const inner = 400.0;
      const gap = kBottomNavItemGap;
      const each = (inner - gap * 3) / 4; // 4 项 3 条缝
      double at(int i) => bottomNavItemOffset(
        innerWidth: inner,
        count: 4,
        index: i,
      );
      expect(at(0), 0);
      expect(at(1), closeTo(each + gap, 0.01));
      expect(at(2), closeTo((each + gap) * 2, 0.01));
      expect(at(3) + each, closeTo(inner, 0.01), reason: '末项右缘要贴条内右缘');
    });

    test('单条目 / 空表不炸', () {
      expect(bottomNavItemOffset(innerWidth: 300, count: 1, index: 0), 0);
      expect(bottomNavItemOffset(innerWidth: 300, count: 0, index: 0), 0);
    });
  });

  // ⚠⚠ **本组 2026-10-11 起 `skip`**（用户裁定：移动端先不显示底栏、改用侧栏菜单）。
  //
  // 用户原话：「我希望移动端先**不显示底部导航栏**，改为显示**菜单栏**」→
  // 定稿 = 直接复用电脑端侧边栏（贴左右 = 抽屉盖在内容上、贴上下 = 与 PC 同款内联）。
  // 于是 `bottomNavVisibleFor` 现在**恒返回 false**（见那里的注释）。
  //
  // **为什么不删**：底栏实现与这 40 例守卫全部保留 —— 用户说的是"先不显示"，
  // 恢复只需把那一行改回来。这里 `skip` 而不是改断言，是为了**不制造假绿**：
  // 这些用例测的行为现在确实不存在，哪天恢复底栏时把 `skip` 去掉即可。
  group('① 显示判据（窄屏 + 主页不是侧栏）', skip: '底栏 2026-10-11 起暂时不显示（改用侧栏菜单）', () {
    test('窄屏出、宽屏不出', () {
      expect(
        bottomNavVisibleFor(desktop: false, width: 390, homeUsesSidebar: false),
        isTrue,
        reason: '手机形态',
      );
      expect(
        bottomNavVisibleFor(desktop: true, width: 700, homeUsesSidebar: false),
        isTrue,
        reason: '电脑把窗口拖窄到 900 以下',
      );
      expect(
        bottomNavVisibleFor(desktop: true, width: 1280, homeUsesSidebar: false),
        isFalse,
        reason: '宽屏（宫格视图）也不出 —— 底栏只在窄屏',
      );
    });

    test('主页在用侧栏视图时不出（两套导航不该同屏）', () {
      expect(
        bottomNavVisibleFor(desktop: true, width: 700, homeUsesSidebar: true),
        isFalse,
      );
    });
  });

  group('② 偏好容错解析', () {
    test('往返一致', () {
      final c = BottomNavConfig(
        items: const ['grades', 'home'],
        left: 'settings',
        right: null,
      );
      expect(BottomNavConfig.decode(c.encode()), c);
    });

    test('坏 JSON / 空串 → 默认', () {
      expect(BottomNavConfig.decode(null), BottomNavConfig.defaults);
      expect(BottomNavConfig.decode(''), BottomNavConfig.defaults);
      expect(BottomNavConfig.decode('{ 不是 json'), BottomNavConfig.defaults);
      expect(BottomNavConfig.decode('[1,2,3]'), BottomNavConfig.defaults);
    });

    test('未登记的 id 直接丢掉（条目下线不会让底栏崩）', () {
      final c = BottomNavConfig.decode(
        '{"items":["home","nonexistent","grades"],'
        '"sides":{"left":"ghost","right":"settings"}}',
      );
      expect(c.items, ['home', 'grades']);
      expect(c.left, isNull, reason: '未登记的圆钮项等于不显示');
      expect(c.right, 'settings');
    });

    test('超过上限截断到 6 条', () {
      final c = BottomNavConfig.decode(
        '{"items":["home","grades","ehall","schedule","materials",'
        '"studentInfo","settings","home"]}',
      );
      expect(c.items.length, kBottomNavMaxItems);
      expect(c.items, ['home', 'grades', 'ehall', 'schedule', 'materials', 'studentInfo']);
    });

    test('缺 sides 字段 → 用默认圆钮；显式 null → 真的不显示', () {
      expect(
        BottomNavConfig.decode('{"items":["home"]}').left,
        'ai',
        reason: '没写过这一项 = 还没设置过',
      );
      expect(
        BottomNavConfig.decode('{"items":["home"],"sides":{"left":null}}').left,
        isNull,
        reason: '用户明确选了「不显示」',
      );
    });

    test('save 会再兜一次（超上限 / 重复 / 未登记都进不去）', () async {
      // ⚠ 纯 `test()` 跑在假异步 zone 里：这里必须关掉落盘（Hive 未初始化时
      // `openBox` 是条永不完成的 future，定时器也不推进 → 用例会挂到超时）。
      final store = BottomNavPrefsStore(skipPersistence: true);
      await store.saveItems(
        const ['home', 'home', 'ghost', 'grades', 'ehall', 'schedule'],
      );
      expect(store.config.items, ['home', 'grades', 'ehall', 'schedule']);
      await store.saveSide(BottomNavSide.left, 'ghost');
      expect(store.config.left, isNull, reason: '未登记的 id 存不进去');
      await store.saveSide(BottomNavSide.left, 'settings');
      expect(store.config.left, 'settings');
    });
  });

  group('③ 高亮记账', () {
    test('没声明 → null；声明 → 那一条', () {
      final c = BottomNavController();
      expect(c.activeId, isNull);
      final route = Object();
      c.didPush(route);
      c.claim(BottomNavClaimEntry(owner: route, id: 'grades'));
      expect(c.activeId, 'grades');
      expect(c.activeSlot, isNull);
    });

    test('栈顶那条说了算；pop 之后回到下面那条', () {
      final c = BottomNavController();
      final home = Object();
      final grades = Object();
      c.didPush(home);
      c.claim(BottomNavClaimEntry(owner: home, id: 'home'));
      c.didPush(grades);
      c.claim(BottomNavClaimEntry(owner: grades, id: 'grades'));
      expect(c.activeId, 'grades');
      c.didPop(grades);
      expect(c.activeId, 'home', reason: 'pop 掉上层声明后要回落到下面那一页');
    });

    test('圆钮槽位：报上来时中心条不点亮', () {
      final c = BottomNavController();
      final route = Object();
      c.didPush(route);
      c.claim(
        BottomNavClaimEntry(owner: route, id: 'ai', slot: 'left'),
      );
      expect(c.activeSlot, 'left');
      expect(c.activeId, 'ai');
    });

    test('没有声明的页面（课程详情这类）不夺取高亮', () {
      final c = BottomNavController();
      final grades = Object();
      final detail = Object();
      c.didPush(grades);
      c.claim(BottomNavClaimEntry(owner: grades, id: 'grades'));
      c.didPush(detail); // 二级页：没有任何声明
      expect(c.activeId, 'grades', reason: '退回最近一次有内容的声明');
      c.didPop(detail);
      expect(c.activeId, 'grades');
    });

    test('空声明 = 撤回', () {
      final c = BottomNavController();
      final route = Object();
      c.didPush(route);
      c.claim(BottomNavClaimEntry(owner: route, id: 'grades'));
      c.claim(BottomNavClaimEntry(owner: route, id: null));
      expect(c.activeId, isNull);
    });

    test('可见性与遮挡高度只在变化时通知', () {
      final c = BottomNavController();
      var ticks = 0;
      c.addListener(() => ticks++);
      c.setVisible(true);
      c.setVisible(true);
      c.setBottomInset(86);
      c.setBottomInset(86);
      expect(ticks, 2);
      expect(c.visible, isTrue);
      expect(c.bottomInset, 86);
    });

    test('round-trip：换页时确实通知了监听者', () {
      final c = BottomNavController();
      var ticks = 0;
      c.addListener(() => ticks++);
      final a = Object();
      final b = Object();
      c.didPush(a);
      c.claim(BottomNavClaimEntry(owner: a, id: 'home'));
      expect(ticks, 1);
      c.didPush(b);
      c.claim(BottomNavClaimEntry(owner: b, id: 'grades'));
      expect(ticks, 2);
      c.didPop(b);
      expect(ticks, 3);
    });

    test('originSlot 取一次就清（点圆钮进的动作页声明时用）', () {
      final c = BottomNavController();
      c.setOriginSlot('left');
      expect(c.takeOriginSlot(), 'left');
      expect(c.takeOriginSlot(), isNull);
    });
  });

  group('③ BottomNavClaim 真的把声明送进 controller', () {
    testWidgets('push 一页 → 高亮跟着走；pop → 回落', (tester) async {
      final controller = BottomNavController();
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            navigatorKey: navigatorKey,
            home: BottomNavScope(
              controller: controller,
              child: const Scaffold(
                body: BottomNavClaim(id: 'home', child: Text('主页')),
              ),
            ),
          ),
        ),
      );
      expect(controller.activeId, 'home');

      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => BottomNavScope(
            controller: controller,
            child: const Scaffold(
              body: BottomNavClaim(id: 'grades', child: Text('成绩')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.activeId, 'grades', reason: '上层页面说了算');

      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(controller.activeId, 'home', reason: 'pop 之后回到上一页的高亮');
    });

    testWidgets('originSlot：点圆钮进的页面报 slot，中心条不点亮', (tester) async {
      final controller = BottomNavController()..setOriginSlot('left');
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: BottomNavScope(
              controller: controller,
              child: const Scaffold(
                body: BottomNavClaim(id: 'ai', child: Text('AI')),
              ),
            ),
          ),
        ),
      );
      expect(controller.activeId, 'ai');
      expect(controller.activeSlot, 'left');
    });

    testWidgets('没套 BottomNavScope → 静默退化（单测常只 pump 一个页面）', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BottomNavClaim(id: 'home', child: Text('主页')),
          ),
        ),
      );
      expect(find.text('主页'), findsOneWidget);
    });
  });

  group('④ 渲染', () {
    testWidgets('中心条目都画出来，高度 = 胶囊 58 + 距底 14', (tester) async {
      await tester.pumpWidget(
        _bar(
          center: [_item('home', '主页'), _item('grades', '成绩')],
          activeId: 'grades',
        ),
      );
      expect(find.text('主页'), findsOneWidget);
      expect(find.text('成绩'), findsOneWidget);
      expect(
        tester.getSize(find.byType(BottomNavBar)).height,
        kBottomNavBarHeight + kBottomNavInset,
        reason: '胶囊 58 + 距屏幕底边 14（vshell 的 .vshell-nav-dock）',
      );
    });

    testWidgets('点条目回调拿到 id', (tester) async {
      final tapped = <String>[];
      await tester.pumpWidget(
        _bar(
          center: [_item('home', '主页'), _item('grades', '成绩')],
          onTap: tapped.add,
        ),
      );
      await tester.tap(find.text('成绩'));
      await tester.pump();
      expect(tapped, ['grades']);
    });

    testWidgets('圆钮「无项时隐藏不显示」：两颗都没有 → 都收成 0 宽', (tester) async {
      await tester.pumpWidget(
        _bar(center: [_item('home', '主页'), _item('grades', '成绩')]),
      );
      await tester.pumpAndSettle();
      for (final slot in const ['left', 'right']) {
        final size = tester.getSize(
          find.byKey(Key('bottomNavSideButton-$slot')),
        );
        expect(size.width, 0, reason: '$slot 圆钮无项时该收成 0 宽（不占位）');
        expect(size.height, kBottomNavBarHeight);
      }
    });

    testWidgets('★ 材质回到 vshell 原值（学鸿蒙那轮已整轮回滚 · 2026-10-11 用户裁定）', (
      tester,
    ) async {
      // ⚠ 经过（**动这里之前先读**）：用户先嫌「圆钮与长条容易融入背景」→ 我照着
      // 鸿蒙 NEXT 悬浮页签那套材质改了三轮（底色 .90、顶光、内部受光面、渐变蒙层、
      // 模糊 14、图标 24、文字 12、强调色选中、选中加粗）→ 用户看了真机说
      // 「很奇怪，样式不好看」「而且跟鸿蒙的看起来不一样」→ **裁定整轮回滚**。
      //
      // 回滚的理由（记下来，别再犯）：那套是**半跟随**——
      // 结构还是 vshell 的三段式 + 滑动指示器，却套上了鸿蒙的材质与强调色，
      // 结果是「三段式 + 一个大号强调色滑块」，**既不是 vshell 也不是鸿蒙**。
      // 形态不同就不能照搬手段：鸿蒙是**一条贴底整栏**，靠材质+蒙层+分割线建层级；
      // 我们是**一块块浮起来**，每块需要自己的边界与投影。
      //
      // 所以本用例现在钉的是「**原值**」—— 谁想把那套搬回来，先在这里说明为什么。
      //
      // ⚠ 2026-10-11 二轮：用户在此基础上又提了三条（**下面 3 条是「有意偏离原值」**）：
      //   ① 「取消底部变色，只图标和文本变色」→ `indicator` 置为**全透明**
      //      （滑块**仍在**、260ms 补间与几何没动，只是没有颜色）；
      //   ② 「左右圆也可以变色」→ 圆钮选中时也取**它自己的特征色**；
      //   ③ 「加白色半透明模拟光的框线」→ 新增 `borderLight`（发丝线 `border` 同时
      //      从 .08 提到 .12，因为光框线在**浅色下白压白看不出来**，轮廓得靠发丝线兜住）。
      expect(BottomNavGlass.dark.background, const Color(0xA8202020)); // .66
      expect(BottomNavGlass.light.background, const Color(0xADFFFFFF)); // .68
      expect(BottomNavGlass.dark.border, const Color(0x1FFFFFFF)); // ① 兜轮廓的发丝线
      expect(BottomNavGlass.light.border, const Color(0x1F000000));
      // ① 「取消底部变色」——两条都必须是**完全透明**（α == 0）。
      expect(
        BottomNavGlass.dark.indicator.a,
        0,
        reason: '用户裁定「取消底部变色」→ 指示器必须全透明（不是调淡）',
      );
      expect(
        BottomNavGlass.light.indicator.a,
        0,
        reason: '用户裁定「取消底部变色」→ 指示器必须全透明（不是调淡）',
      );
      // ③ 「白色半透明模拟光的框线」——两个主题都要有，且必须**是白色系**。
      for (final g in [BottomNavGlass.dark, BottomNavGlass.light]) {
        expect(g.borderLight.a, greaterThan(0.1), reason: '光框线太淡 → 看不出来');
        expect(g.borderLight.r, 1.0, reason: '光框线必须是白色（模拟光）');
        expect(g.borderLight.g, 1.0);
        expect(g.borderLight.b, 1.0);
      }
      // 深色侧的光要比浅色侧亮：浅色是白压白，只起「润边」作用；
      // 深色才是真正读出「受光」的那一侧。别把两档写成同一个值。
      expect(
        BottomNavGlass.dark.borderLight.a,
        greaterThan(BottomNavGlass.light.borderLight.a),
        reason: '深色侧光框线必须比浅色侧更亮，否则深色下读不出受光',
      );
      expect(BottomNavGlass.dark.idleForeground, const Color(0xFFB8B8B8));
      expect(BottomNavGlass.light.idleForeground, const Color(0xFF6B6B6B));
      expect(BottomNavGlass.blurSigma, 18);
      expect(kBottomNavBarHeight, 58);
      expect(kBottomNavItemIconSize, 19);
      expect(kBottomNavItemFontSize, 10);
      expect(kBottomNavLabelMinWidth, 44);

      // ⚠ 但**对比度这条不撤**（官方《应用UX体验标准》的硬性项，与用哪套皮无关）：
      // 图标/标题文字 : 背景 > 3:1；正文 > 4.5:1。按「容器色压在最糟页面色上」算。
      final darkSurface = _barSurface(
        BottomNavGlass.dark,
        const Color(0xFF000000),
      );
      final lightSurface = _barSurface(
        BottomNavGlass.light,
        const Color(0xFFFFFFFF),
      );
      expect(
        _contrast(BottomNavGlass.dark.idleForeground, darkSurface),
        greaterThan(4.5),
        reason: '深色未选中文字对比度不达标（官方下限 4.5:1）',
      );
      expect(
        _contrast(BottomNavGlass.light.idleForeground, lightSurface),
        greaterThan(4.5),
        reason: '浅色未选中文字对比度不达标（官方下限 4.5:1）',
      );
    });

    testWidgets('★ 选中态用「每个功能的特征色」（用户 2026-10-11 定）', (tester) async {
      // 出处 = 首页服务目录的 `HomeServiceEntry.accent`（本仓「功能入口色」的唯一口径），
      // 按**条目标签**对目录标题取；对不上兜底主题强调色。
      // 选这个而不是鸿蒙那支蓝：整站是校徽红体系，底栏单独一支蓝会跟全应用打架；
      // 而「每个功能一个色」本来就是宫格与侧栏的既有语言，底栏认同一套观感才连续。
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final f = FeatureColors.forBrightness(brightness);
        // 「成绩」= `ImsTab.grade.title`，目录里那条入口的 accent 是 f.grade。
        expect(
          bottomNavAccentFor(
            id: 'grades',
            label: '成绩',
            brightness: brightness,
          ),
          f.grade,
          reason: '成绩那格必须取到目录里「成绩」入口的特征色',
        );
        expect(
          bottomNavAccentFor(
            id: 'ai',
            label: 'AI助手',
            brightness: brightness,
          ),
          f.cardAccent,
          reason: 'AI 那格取目录里「AI 助手」入口的特征色',
        );
        // 对不上 → 兜底主题强调色（**绝不允许返回 null 或灰**）。
        expect(
          bottomNavAccentFor(
            id: 'nope',
            label: '这个标题目录里没有',
            brightness: brightness,
          ),
          f.cardAccent,
          reason: '对不上时必须兜底成强调色，否则条目会掉成灰的',
        );
      }
      // 深色档必须与浅色档不同（`FeatureColors` 会自动提亮）——
      // 否则深色下特征色会暗到看不见。
      expect(
        bottomNavAccentFor(id: 'grades', label: '成绩', brightness: Brightness.dark),
        isNot(
          bottomNavAccentFor(
            id: 'grades',
            label: '成绩',
            brightness: Brightness.light,
          ),
        ),
        reason: '深色档没提亮 → 深色主题下特征色会看不清',
      );

      // ⚠⚠ **特征色写在玻璃上必须仍然达 4.5:1**（官方硬性项）。
      // 这是「选中态换成特征色」这个决定**新引入**的风险面：目录里谁改一个更深的颜色、
      // 或者哪天真把默认项加进来，就可能悄悄跌破。所以这里**逐个默认项**算一遍。
      // 实测（2026-10-11）：浅色最紧 `grade` 5.13:1、深色最紧 `curriculum` 4.58:1。
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final surface = _barSurface(
          BottomNavGlass.of(brightness),
          // 最糟页面色：深色最糟纯黑、浅色最糟纯白。
          brightness == Brightness.dark
              ? const Color(0xFF000000)
              : const Color(0xFFFFFFFF),
        );
        for (final id in kBottomNavDefaultItems) {
          final d = bottomNavDestinationById(id);
          if (d == null) continue;
          final accent = bottomNavAccentFor(
            id: id,
            label: d.label,
            brightness: brightness,
          );
          expect(
            _contrast(accent, surface),
            greaterThan(4.5),
            reason:
                '${brightness.name} 下「${d.label}」的特征色 $accent 对比度不达标 —— '
                '换色时要用 `FeatureColors`（深色自动提亮），别写死色值',
          );
        }
      }
    });


    testWidgets('★ 平台视图页：材质必须切成 solid（不放 BackdropFilter）', (tester) async {
      // ⚠⚠ 守的是用户 2026-10-11 报的「**智慧江财内嵌网页底部看起来是黑的**」。
      // 根因：`InAppWebView` 是**平台视图**（WebView2 / 原生 WebView），
      // 它不在 Flutter 的光栅管线里 → `BackdropFilter` 取样取到的是**空**，
      // 那一层渲染成**黑**，再叠上半透明深色底就是「底部发黑」。
      // 修法 = 页面用 `BottomNavMaterialScope` 把材质切成 `solid`：不透明底 + **完全不放**模糊。
      //
      // 判据分两层，缺一不可：
      // ① **真的没有 `BackdropFilter`**（不是「放了但看不见」——那在平台视图上照样出黑块）；
      // ② 底色是**不透明**的（α == 1）。
      final items = [_item('home', '主页')];

      // 毛玻璃模式：必须有模糊。
      await tester.pumpWidget(_bar(center: items));
      await tester.pumpAndSettle();
      expect(
        find.byType(BackdropFilter),
        findsWidgets,
        reason: '默认（毛玻璃）模式下必须有 BackdropFilter',
      );

      // solid 模式：**一个都不能有**。
      await tester.pumpWidget(
        _bar(center: items, material: BottomNavMaterial.solid),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(BackdropFilter),
        findsNothing,
        reason: '平台视图页上不能放 BackdropFilter —— 它会渲染成黑块（用户实测）',
      );

      // 底色不透明：找 `_Glass` 那层 DecoratedBox 的量法太脆，直接断言常量本身
      // （模式与色值是同一个决定的两半，一起钉住）。
      expect(
        BottomNavGlass.dark.solidBackground.a,
        1.0,
        reason: 'solid 模式的底色必须完全不透明，否则黑块会透出来',
      );
      expect(BottomNavGlass.light.solidBackground.a, 1.0);
      // ⚠ 它必须**逐值等于「玻璃底压在最黑内容上」的结果** —— 这样切换时不会「突然变一块」。
      // 深色：0xA8/255 × 0x20 = 0x15；浅色：0xAD/255 × 0xFF = 0xAD。
      expect(BottomNavGlass.dark.solidBackground, const Color(0xFF151515));
      expect(BottomNavGlass.light.solidBackground, const Color(0xFFADADAD));
      // 不透明模式下那根发丝线不该画（没有模糊层压着，它会看着像嵌了一圈灰边）。
      // —— 这条由 `_Glass` 里 `border: solid ? null : …` 保证，此处只钉意图。
    });

    testWidgets('圆钮有项时点得到；撤掉后是 220ms 补间收到 0 宽（不是瞬变）', (
      tester,
    ) async {
      final tapped = <String>[];
      await tester.pumpWidget(
        _bar(
          center: [_item('home', '主页')],
          left: _item('ai', 'AI助手'),
          onTap: tapped.add,
        ),
      );
      await tester.pumpAndSettle();
      final leftButton = find.byKey(const Key('bottomNavSideButton-left'));
      await tester.tap(leftButton);
      await tester.pump();
      expect(tapped, ['ai']);

      // 换成「没有圆钮」→ 收放走 220ms 补间：中途宽度应当在 (0, 58) 之间。
      await tester.pumpWidget(
        _bar(center: [_item('home', '主页')], onTap: tapped.add),
      );
      await tester.pump(const Duration(milliseconds: 110));
      final side = find.byKey(const Key('bottomNavSideButton-left'));
      final mid = tester.getSize(side).width;
      expect(mid, greaterThan(0), reason: '中途不该已经 0');
      expect(mid, lessThan(kBottomNavBarHeight), reason: '也不该还是 58');
      await tester.pumpAndSettle();
      expect(
        tester.getSize(side).width,
        0,
        reason: '收完必须真的 0 宽（否则左右留空档）',
      );
    });

    testWidgets('中心条一格都没选 → 条不画，但圆钮照旧', (tester) async {
      await tester.pumpWidget(_bar(left: _item('ai', 'AI助手')));
      expect(find.text('AI助手'), findsNothing, reason: '圆钮只画图标不画文字');
      // `getSize` 含 margin：左圆钮 = 圆 58 + 与胶囊之间的 8；右圆钮无项 → 0。
      expect(
        tester.getSize(find.byKey(const Key('bottomNavSideButton-left'))).width,
        kBottomNavBarHeight + kBottomNavButtonGap,
        reason: '有项的圆钮是满宽 58 的圆 + 8 的间距',
      );
      expect(
        tester.getSize(find.byKey(const Key('bottomNavSideButton-right'))).width,
        0,
      );
      expect(find.byType(AnimatedPositioned), findsNothing, reason: '条不画');
    });

    testWidgets('圆钮上的页面：中心条一格都不亮', (tester) async {
      await tester.pumpWidget(
        _bar(
          center: [_item('home', '主页'), _item('grades', '成绩')],
          left: _item('ai', 'AI助手'),
          activeId: 'home',
          activeSlot: 'left',
        ),
      );
      // 指示器不画 → 条内只有条目的底（透明）。
      expect(find.byType(AnimatedPositioned), findsNothing);
    });
  });

  group('④ 设置页那张卡', () {
    testWidgets('列出可勾的条目 + 两颗圆钮当前值', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: SettingsBottomNavCard()),
            ),
          ),
        ),
      );
      expect(find.text('底部导航栏'), findsOneWidget);
      expect(find.textContaining('导航条 · 已选 3/6'), findsOneWidget);
      expect(find.byKey(const Key('bottomNavPick-schedule')), findsOneWidget);
      expect(find.byKey(const Key('bottomNavSide-left')), findsOneWidget);
      expect(find.byKey(const Key('bottomNavSide-right')), findsOneWidget);
      // 默认中心三项各有一行（可上下调序）。
      expect(find.byKey(const Key('bottomNavMoveUp-home')), findsOneWidget);
      expect(find.byKey(const Key('bottomNavMoveDown-ehall')), findsOneWidget);
    });

    testWidgets('勾选一格 → 立刻进配置', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: SettingsBottomNavCard()),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('bottomNavPick-schedule')));
      await tester.pump();
      expect(find.textContaining('导航条 · 已选 4/6'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bottomNavPick-home')));
      await tester.pump();
      expect(find.textContaining('导航条 · 已选 3/6'), findsOneWidget);
      expect(find.byKey(const Key('bottomNavMoveDown-ehall')), findsOneWidget);
    });
  });

  // ⚠⚠ **本组 2026-10-11 起 `skip`** —— 同上：底栏暂时不显示，所以"端到端"那几条
  // （窄屏画出来 / 点条目真的 push / 圆钮认领槽位 / bottomInset 同步…）现在**测的是
  // 不存在的行为**。实现与用例都留着，恢复底栏时把 `skip` 去掉即可。
  group('④ 宿主接线（BottomNavHost，端到端）', skip: '底栏 2026-10-11 起暂时不显示（改用侧栏菜单）', () {
    setUp(() {
      clearServiceScreens();
      clearBottomNavActions();
      // ⚠ 路由观察者是**进程级单例**（`BottomNavRouteObserver.forRoot`）。不重置的话，
      // 它会继续绑在**上一个用例的容器**上 → 本用例的路由事件喂给了已经废弃的
      // controller，`_stack` 恒空 → `activeIsRoot` 恒真、「点主页」被误吞（实测踩过）。
      BottomNavRouteObserver.resetInstanceForTest();
      // ⚠ 注册的 id 必须与 `kBottomNavDestinations` 里的字面量一致（`'home'` / `'grades'`
      // …）—— 本文件另有一条**钉死两者同值**的守卫（「★ id 不许漂」）。
      registerServiceScreen('home', () => const Scaffold(body: Text('假主页')));
      registerServiceScreen('grades', () => const Scaffold(body: Text('假成绩页')));
      registerServiceScreen('ehall', () => const Scaffold(body: Text('假门户页')));
      registerServiceScreen('settings', () => const Scaffold(body: Text('假设置页')));
      // ⚠ 目标页**刻意都不声明** `BottomNavClaim` —— 真实应用里它们是声明的，
      // 而「点主页被吞」这个 bug 恰好只在**没有声明**的页面上显形（见对应用例）。
      // 这样本组才既覆盖「有声明」的路径（`真Home` 那例），又覆盖「没声明」的路径。
      registerBottomNavAction('ai', () => aiOpened += 1);
    });
    tearDown(() {
      clearServiceScreens();
      clearBottomNavActions();
      attachServiceNavigator(null);
      aiOpened = 0;
    });

    /// 起一个「窄屏 + 走组装根那套 builder」的 app。
    ///
    /// ⚠ 两件清理，都是实测踩出来的：
    /// 1. 塞一个**全新的 `BottomNavPrefsStore`**（Hive 是同一个临时目录，
    ///    前面「设置页那张卡」那组把配置改成过 3 格 → 会读到那份脏配置）；
    /// 2. **同步删掉** `homePrefs` 里的布局 key —— 读到脏值（侧栏视图）时底栏整条不显示。
    ///    ⚠ 只能是 `box.delete(key)` 这种**同步**调用：`await box.clear()` 在
    ///    widget 测试的假异步区里不返回（实测挂到 10 分钟超时）。
    Future<void> pumpNarrow(WidgetTester tester, {double width = 390}) async {
      Hive.box<String>(homePrefsBoxName).delete(homeLayoutPrefsKey);
      Hive.box<String>(bottomNavPrefsBoxName).delete(bottomNavItemsKey);
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // ⚠ 用 `UncontrolledProviderScope` + 自建容器：路由观察者要拿到**同一个**容器
      // 才喂得进 controller（生产里 `main.dart` 就是这么接的）。
      final container = ProviderContainer(
        overrides: [
          bottomNavPrefsProvider.overrideWith((ref) => BottomNavPrefsStore()),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navigatorKeyForTest,
            home: const Scaffold(body: Text('主页内容')),
            // 生产装配里的第二位观察者（高亮记账 + 路由栈）。
            navigatorObservers: [
              BottomNavRouteObserver(
                () => container.read(bottomNavControllerProvider),
              ),
            ],
            builder: (context, child) =>
                BottomNavHost(child: child ?? const SizedBox.shrink()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // ⚠ 声明件是**延时**补报的（post-frame + 微任务，见 `bottom_nav_claim.dart`），
      // `pumpAndSettle` 回来时它可能还没落进 controller —— 再泵一帧让那一发微任务跑完。
      await tester.pump();
      await tester.pump();
      attachServiceNavigator(navigatorKeyForTest.currentState);
    }

    testWidgets('窄屏：条画出来，默认三格 + 两颗圆钮都在', (tester) async {
      await pumpNarrow(tester);
      expect(find.text('主页'), findsOneWidget);
      expect(find.text('成绩'), findsOneWidget);
      expect(find.text('智慧江财'), findsOneWidget);
      expect(find.text('主页内容'), findsOneWidget, reason: '页面照旧');
      for (final slot in const ['left', 'right']) {
        expect(
          tester
              .getSize(find.byKey(Key('bottomNavSideButton-$slot')))
              .width,
          kBottomNavBarHeight + kBottomNavButtonGap,
          reason: '$slot 圆钮默认有项（AI 助手 / 设置）',
        );
      }
    });

    testWidgets('宽屏：整条底栏不画（只留页面）', (tester) async {
      await pumpNarrow(tester, width: 1400);
      expect(find.byType(BottomNavBar), findsNothing);
      expect(find.text('主页内容'), findsOneWidget);
    });

    testWidgets('点已注册的服务条目 → 真的 push 到那一页', (tester) async {
      await pumpNarrow(tester);
      await tester.tap(find.text('成绩'));
      await tester.pumpAndSettle();
      expect(find.text('假成绩页'), findsOneWidget);
    });

    testWidgets('★ 没有声明的页面上：点「主页」仍然回得去（曾被吞掉）', (tester) async {
      // ⚠ 守的是一个实测踩到的 bug：底栏的「点已选中的格子 = 空操作」原来按
      // `activeId == id` 判，而 `activeId` 会**回落到「最近一次有内容的声明」** ——
      // 站在任何一个**没有声明**的页面（IMS 菜单 / 校历 / 课程详情…）上时它仍然是
      // `'home'` → 点「主页」被判成「已经在这一格上」而整个吞掉（实测：成绩 → 智慧江财
      // → 主页，最后那一下毫无反应）。
      // 现在按 `activeIsRoot`（栈里只有一条）判，本用例就是那个场景：这里注册的三个
      // 目标页**都不声明**（真实应用里它们会声明，这正是为什么真实场景更难发现）。
      await pumpNarrow(tester);
      await tester.tap(find.text('成绩'));
      await tester.pumpAndSettle();
      expect(find.text('假成绩页'), findsOneWidget);

      await tester.tap(find.text('主页'));
      await tester.pumpAndSettle();
      expect(find.text('假主页'), findsOneWidget, reason: '点主页必须能回主页');
      expect(find.text('假成绩页'), findsNothing, reason: '回主页是**清栈**，不是再压一层');
    });

    testWidgets('已经在主页上：点「主页」不会把人带到别处', (tester) async {
      await pumpNarrow(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(BottomNavBar),
          matching: find.text('主页'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump();
      // 这一条**只**断言用户可感知的结果：点完还在「主页」这一类页面上。
      // ⚠ 不去分辨「被吞掉」与「清栈重开首页」——两者对用户是同一件事，
      // 而分辨它们要依赖声明件那一发延时补报的精确时序（测试里很脆）。
      // 真正必须守死的是「**不能把人带到别处**」与上面那条「在别的页面上点主页回得去」。
      expect(
        find.textContaining('主页'),
        findsWidgets,
        reason: '点完必须还在主页这一格上（条上的「主页」标签也在，故用 findsWidgets）',
      );
      expect(find.text('假成绩页'), findsNothing);
      expect(find.text('假门户页'), findsNothing);
    });

    testWidgets('★ 点左圆钮 → 打开 AI → 左圆钮认领槽位（曾被整条链路漏掉）', (
      tester,
    ) async {
      // ⚠⚠ 守的是用户 2026-10-11 报的「**左右圆没有正常变色**」。
      // 根因：圆钮的高亮靠「打开的那一页**声明槽位**」，而 AI 页原来一个
      // `BottomNavClaim` 都没有 → 它那条路由上永远是空的 → `activeSlot` 恒 null →
      // **左圆钮永远不亮**（中间三格能亮是因为它们各自 `claim(id: …)`）。
      // 修法：`AiChatScreen(slot: 'left')` + 组装根注册动作时传它。
      // 本用例用「会认领槽位的假目标页」替身，把 `_open → setOriginSlot →
      // 页面 takeOriginSlot → 声明 slot` 这条链整条验一遍。
      clearBottomNavActions();
      clearServiceScreens();
      // 替身**照生产装配来**：
      // - AI 走 action，生产里 `main.dart` 会 push `AiChatScreen(slot: 'left')`
      //   （那页内部自己 `BottomNavClaim(slot: 'left')`）；
      // - 设置走 seam，生产里注册的是
      //   `BottomNavClaim(consumeOriginSlot: true, child: SettingsScreen())`。
      registerBottomNavAction('ai', () {
        aiOpened += 1;
        registerServiceScreen(
          'aiPage',
          () => const BottomNavClaim(
            slot: 'left',
            consumeOriginSlot: false,
            child: Scaffold(body: Text('假 AI 页')),
          ),
        );
        openServiceScreenById('aiPage');
      });
      final page = Scaffold(body: Text('假设置页'));
      registerServiceScreen('grades', () => const Scaffold(body: Text('假成绩页')));
      registerServiceScreen(
        'settings',
        () => BottomNavClaim(consumeOriginSlot: true, child: page),
      );
      await pumpNarrow(tester);
      final ctrl = ProviderScope.containerOf(
        tester.element(find.byType(BottomNavBar)),
        listen: false,
      ).read(bottomNavControllerProvider);
      expect(ctrl.activeSlot, isNull, reason: '起始没人声明槽位');

      // 左圆钮：`_open` 记下来源槽位 → push AI 页 → 那页声明 `slot: 'left'`。
      await tester.tap(find.byKey(const Key('bottomNavSideButton-left')));
      await tester.pumpAndSettle();
      await tester.pump();
      await tester.pump();
      expect(aiOpened, 1, reason: '左圆钮必须触发注册的动作');
      expect(
        ctrl.activeSlot,
        'left',
        reason: 'AI 页声明了 slot，左圆钮必须点亮（这就是用户报的那条）',
      );

      // 右圆钮：设置页是「**认领**来源槽位」式（`consumeOriginSlot`）——
      // 底栏点它才亮，从首页齿轮进来不亮。
      await tester.tap(find.byKey(const Key('bottomNavSideButton-right')));
      await tester.pumpAndSettle();
      await tester.pump();
      await tester.pump();
      expect(ctrl.activeSlot, 'right', reason: '认领之后必须点亮右圆钮');
    });

    testWidgets('点未注册的服务条目 → 静默什么都不做（条目本身也不会画）', (tester) async {
      clearServiceScreens();
      await pumpNarrow(tester);
      // 主页 / 成绩 / 智慧江财都没注册 → 三格直接不画，条是空的（只剩两颗圆钮）。
      expect(find.text('成绩'), findsNothing);
      expect(find.text('智慧江财'), findsNothing);
      expect(find.text('主页'), findsNothing);
      expect(find.byType(BottomNavBar), findsOneWidget);
    });

    testWidgets('点圆钮上的动作条目 → 执行动作', (tester) async {
      await pumpNarrow(tester);
      await tester.tap(find.byKey(const Key('bottomNavSideButton-left')));
      await tester.pump();
      expect(aiOpened, 1);
    });

    testWidgets('窄屏时把「我遮住多高」同步给 controller（页面据此留白）', (
      tester,
    ) async {
      final controller = BottomNavController();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bottomNavControllerProvider.overrideWith((ref) => controller),
          ],
          child: MaterialApp(
            home: const Scaffold(body: Text('主页内容')),
            builder: (context, child) =>
                BottomNavHost(child: child ?? const SizedBox.shrink()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.visible, isTrue);
      expect(controller.bottomInset, bottomNavOverlapHeight(0));
    });

    testWidgets('★ 真实组装根（SmarterJxUFE）：窄屏起得来、底栏在、全程零异常', (
      tester,
    ) async {
      // ⚠ 这一例守的是一个**只在真实组装根下才出现**的 bug（2026-10-11 实测踩到）：
      // `RouteObserver.subscribe()` 会**同步**回调 `didPush`，而那一刻
      // `BottomNavClaim` 正处在 `didChangeDependencies`（页面 mount 期间）→
      // 直接 `claim()` = 在 build 里改 Riverpod provider →
      // `Tried to modify a provider while the widget tree was building`。
      // 后果不是「高亮慢一拍」而是**整个底栏不画**（异常打断了那一帧的构建）。
      // 只 pump 底栏 / 只 pump 一个 `BottomNavClaim` 都**照不出来**，
      // 必须走组装根那套（含真实路由栈）。
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Hive.box<String>(homePrefsBoxName).delete(homeLayoutPrefsKey);
      Hive.box<String>(bottomNavPrefsBoxName).delete(bottomNavItemsKey);

      // ⚠ 本用例守的是「真实组装根下能起来 + 底栏在 + 全程零异常」。
      //
      // 踩过的坑（2026-10-11）：`BottomNavClaim` 最初在 `didChangeDependencies` 里
      // **同步**声明，而 `RouteObserver.subscribe()` 会同步回调 `didPush` → 等于在
      // 页面 mount 期间改 Riverpod provider。真实应用里那条守卫会抛
      // `Tried to modify a provider while the widget tree was building`，
      // **整条底栏不画**（异常打断了那一帧的构建）。
      //
      // ⚠ 诚实说明：本仓的 flutter_riverpod **2.6.1** 里那条守卫是 `markNeedsBuild()`
      // 的副作用（`framework.dart:344`），只在特定时序才抛 —— 我把修复退回去试过，
      // 本用例**照不出来**（所以别以为它在守那个 bug）。它守的是「组装根这套接线
      // 不炸、底栏在」，至于「声明必须延到本帧之后」这条不变量由
      // `bottom_nav_claim.dart` 的注释与这次实测的日志钉着，不靠断言。
      await tester.pumpWidget(const ProviderScope(child: SmarterJxUFE()));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.takeException(), isNull, reason: '第 $i 帧不该抛异常');
      }
      // 启动页会 await 真实 Hive I/O（假异步区里不会完成）→ 这里只要求
      // 「底栏已经在了」与「没有任何异常」，不要求已进入主页。
      expect(find.byType(BottomNavBar), findsOneWidget, reason: '窄屏必须画底栏');
      expect(find.text('主页'), findsOneWidget);
    });
    testWidgets('★ 真实组装根：点底栏真的能打开注册过的页（曾被静默吞掉）', (tester) async {
      // ⚠⚠ 守的是**用户报的「点了完全没反应」的真凶**（2026-10-11 真机探针实测）：
      // 组装根原来在 `SmarterJxUFE.build` 里读 `navigatorKey.currentState` 注进跳转缝 ——
      // 首次 build 时 Navigator **还没建** → 拿到 null → `openServiceScreenById` 长期
      // 静默返回 false。页面里自己 push 的入口看不见这个毛病（走 `Navigator.of(context)`），
      // **只有跳转缝这条路会中招**，而底栏正是只走缝。
      // 真机日志原话：`[缝] open(grades): 有构造器=true 有Navigator=false`。
      // 修法 = ① `main.dart` 改成 post-frame 注入；② `service_nav._resolveNavigator`
      // 回读全局 key 兜底。本用例把注册表 + 真实组装根 + 真 Navigator 串起来验一遍。
      clearServiceScreens();
      registerServiceScreen('grades', () => const Scaffold(body: Text('假成绩页')));
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Hive.box<String>(homePrefsBoxName).delete(homeLayoutPrefsKey);
      Hive.box<String>(bottomNavPrefsBoxName).delete(bottomNavItemsKey);

      await tester.pumpWidget(const ProviderScope(child: SmarterJxUFE()));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      final bar = find.byType(BottomNavBar);
      expect(bar, findsOneWidget, reason: '窄屏必须画底栏');
      final grades = find.descendant(of: bar, matching: find.text('成绩'));
      expect(grades, findsOneWidget, reason: '注册过就该画出来');
      await tester.tap(grades);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(
        find.text('假成绩页'),
        findsOneWidget,
        reason: '点底栏必须真的打开注册过的页（缝里没 Navigator 时会静默失败）',
      );
    });

    testWidgets('★ 跳转缝的 Navigator 兜底：没人注入时也能开页', (tester) async {
      // ⚠ 专门钉 `service_nav._resolveNavigator` 的兜底那一半（上面那例只要两条修法
      // 任一在场就绿，钉不住单独一条）。这里造一条**独立的小路由树**，
      // 显式 `attachServiceNavigator(null)`（模拟「组装根注入太早、注了个 null」），
      // 兜底必须能靠全局 key 的 `currentState` 把页面开出来。
      clearServiceScreens();
      attachServiceNavigator(null);
      registerServiceScreen('grades', () => const Scaffold(body: Text('兜底页')));

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: const Scaffold(body: Text('根页')),
        ),
      );
      await tester.pumpAndSettle();
      expect(navigatorKey.currentState, isNotNull, reason: '全局 key 必须挂上了');
      expect(openServiceScreenById('grades'), isTrue, reason: '兜底必须能开页');
      await tester.pumpAndSettle();
      expect(find.text('兜底页'), findsOneWidget);
      attachServiceNavigator(null);
    });
  });
}
