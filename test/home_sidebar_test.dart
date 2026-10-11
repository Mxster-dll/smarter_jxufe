import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/card_frame.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';
import 'package:smarter_jxufe/features/home/domain/home_sidebar_side.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/home/presentation/home_sidebar.dart';

/// 左侧导航栏守卫。
///
/// 第 1 条（2026-09-15）：分组齐全、条目齐全、组序固定、行高一致。
/// 第 2 条（同日二轮）：侧栏点击改成**选中**（`onSelect`），页面由 `HomeDetailPane`
/// 内嵌到右侧 —— 所以这里额外守「点条目回调选中而不是自己 push」「选中态高亮」
/// 「顶部『数据一览』= 概览行，且是默认选中项」。
void main() {
  HomeServiceEntry entry(
    String title,
    HomeServiceGroup group, {
    VoidCallback? onTap,
    Widget Function()? builder,
    Color accent = const Color(0xFFC3282E),
  }) => HomeServiceEntry(
    icon: Icons.abc,
    title: title,
    subtitle: '$title 说明',
    group: group,
    accent: accent,
    builder: builder ?? () => const SizedBox.shrink(),
    onTap: onTap ?? () {},
  );

  /// ⚠ 「课程」与「选课」**故意用不同 accent**：颜色补间那条守卫全靠它 ——
  /// 全用同一个红的话，插值出来跟起点终点一模一样，测试会**假绿**
  /// （实测踩过：旧/中/新三个色值完全相同，断言 `isNot(old)` 才把它抓出来）。
  List<HomeServiceEntry> stubEntries({VoidCallback? onTap}) => [
    entry('课程', HomeServiceGroup.ims, onTap: onTap),
    entry(
      '选课',
      HomeServiceGroup.ims,
      onTap: onTap,
      accent: const Color(0xFF536DFE),
    ),
    entry('分数估计', HomeServiceGroup.study, onTap: onTap),
    entry('宿舍电费', HomeServiceGroup.campus, onTap: onTap),
    entry('校历', HomeServiceGroup.info, onTap: onTap),
  ];

  /// 桩数据里**真的有条目**的分组（按枚举顺序）。
  ///
  /// ⚠ 断言不要直接遍历 `HomeServiceGroup.values`：侧栏**不画空分组**
  /// （见「空分组不渲染标题」一例），所以枚举里新增一个分组而桩数据没跟上时，
  /// `find.text(g.title)` 会找不到而报「could not find」。
  /// 2026-10-07 新增 `fillForm`（填表助手独立成组）时就踩了这条。
  List<HomeServiceGroup> stubGroups() => [
    for (final g in HomeServiceGroup.values)
      if (stubEntries().any((e) => e.group == g)) g,
  ];

  Future<void> pumpSidebar(
    WidgetTester tester,
    List<HomeServiceEntry> entries, {
    String? selectedTitle,
    ValueChanged<HomeServiceEntry>? onSelect,
    VoidCallback? onOverview,
    Widget? footer,
    bool card = false,
    bool collapsed = false,
    VoidCallback? onToggleCollapsed,
    double radius = kCardFrameRadius,
    bool cardShadow = false,
    Size size = const Size(1200, 900),
    Brightness? brightness,
    // 底部固定区那两行（2026-10-11 加：高亮框要能落到它们身上、并用各自的强调色）。
    bool footerSelected = false,
    bool settingsSelected = false,
    Color? aiAccent,
    Color? settingsAccent,
    // 本栏贴哪一边（2026-10-11：上 / 下 / 左 / 右）。
    HomeSidebarSide side = HomeSidebarSide.left,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget _bar() => HomeSidebar(
      entries: entries,
      side: side,
      card: card,
      radius: radius,
      cardShadow: cardShadow,
      collapsed: collapsed,
      onToggleCollapsed: onToggleCollapsed,
      selectedTitle: selectedTitle,
      footerSelected: footerSelected,
      settingsSelected: settingsSelected,
      aiAccent: aiAccent,
      settingsAccent: settingsAccent,
      onSelect: onSelect,
      onOverview: onOverview,
      footer: footer,
    );
    await tester.pumpWidget(
      MaterialApp(
        // ⚠ 默认不传 theme（旧用例的逐像素口径不变）；要验"深色下的取值"时显式给亮度 ——
        // 光设 `platformBrightnessTestValue` 不够：本 harness 的 `MaterialApp` 没有
        // `darkTheme`，系统亮度影响不到 `Theme.of(context)`（实测踩过）。
        theme: brightness == null
            ? null
            : (brightness == Brightness.dark ? appDarkTheme : appLightTheme)
                  // ⚠ 本仓 `_themeOf` 只设 `colorScheme`，没设 `ThemeData.brightness`
                  // → 深色主题里 `Theme.of(context).brightness` 仍是 light（自相矛盾）。
                  // 这里显式对齐，免得守卫量到"假亮度"。
                  .copyWith(brightness: brightness),
        home: Scaffold(
          // ⚠ 外层容器按方向给：竖置用 `Row`（侧栏在左/右，要有限宽），
          // 横置用 `Column`（侧栏在上/下，要有限高）—— 否则横置那支会被
          // 无界高度撑出 `RenderFlex` 断言（实测踩过）。
          body: side.isHorizontal
              ? Column(
                  children: [
                    if (side == HomeSidebarSide.top) _bar(),
                    const Expanded(child: SizedBox()),
                    if (side == HomeSidebarSide.bottom) _bar(),
                  ],
                )
              : Row(
                  children: [
                    if (side == HomeSidebarSide.left) _bar(),
                    const Expanded(child: SizedBox()),
                    if (side == HomeSidebarSide.right) _bar(),
                  ],
                ),
        ),
      ),
    );
    // ⚠ 那个会飞的高亮框要**等一帧**才出现：它的矩形是在 `initState` 的
    // post-frame 回调里量出来的（量之前没有矩形可画）。所以这里补一帧 ——
    // 少了它，凡是找 `homeSidebarFlyingPill` 的断言都会 "Found 0 widgets"
    // （实测踩过：只 `pumpWidget` 不 `pump` 就会）。
    await tester.pump();
  }

  // ---------------------------------------------------------------------------
  // 侧栏**贴哪一边**（用户 2026-10-11：「我希望可以设置侧边栏的位置在上下左右，
  // 其中在上下时，文本改成竖向显示」）。
  //
  // 四向的差异全部由 `domain/home_sidebar_side.dart` 判一次；这里钉的是**渲染真的照做了**：
  // 横置时主排轴变成水平、收起缩的是高、高亮框的长度那一维跟着换、文字逐字竖排。
  // ---------------------------------------------------------------------------
  group('侧栏四向（上下左右）', () {
    testWidgets('★ 横置：栏铺满宽、收起缩的是**高**（竖置缩宽，逐值不变）', (tester) async {
      for (final side in HomeSidebarSide.values) {
        final where = '（${side.name}）';
        await pumpSidebar(
          tester,
          stubEntries(),
          side: side,
          selectedTitle: '课程',
          onOverview: () {},
        );
        await tester.pumpAndSettle();
        final expanded = tester.getSize(find.byKey(const Key('homeSidebar')));

        if (side.isHorizontal) {
          expect(
            expanded.width,
            1200,
            reason: '横置要**铺满窗口宽**（一条横栏没理由只占一半）$where',
          );
          expect(
            expanded.height,
            kSidebarHorizontalHeight,
            reason: '横置用**自己的轨道高**（每格要放"图标 + 逐字竖排的文字"）$where',
          );
        } else {
          expect(expanded.width, homeSidebarWidth, reason: '竖置宽度仍是 232$where');
          expect(expanded.height, 900, reason: '竖置高度撑满外层$where');
        }

        await pumpSidebar(
          tester,
          stubEntries(),
          side: side,
          selectedTitle: '课程',
          collapsed: true,
          onOverview: () {},
        );
        await tester.pumpAndSettle();
        final collapsed = tester.getSize(find.byKey(const Key('homeSidebar')));
        if (side.isHorizontal) {
          expect(collapsed.height, kSidebarCollapsedExtent, reason: '★ 横置收起要缩**高**$where');
          expect(collapsed.width, 1200, reason: '横置收起不该改宽$where');
        } else {
          expect(collapsed.width, kSidebarCollapsedExtent, reason: '★ 竖置收起要缩**宽**$where');
          expect(collapsed.height, 900, reason: '竖置收起不该改高$where');
        }
      }
    });

    testWidgets('★ 横置：高亮框跟着那一格走（主轴贴合 + 框含于格内）', (tester) async {
      // ⚠ 横置时"长度"那一维从纵向换成横向 —— 高亮框那套几何是**按纵向量**的，
      // 不跟着换就会拉成整条滚动区（实测 `Rect.fromLTRB(4, 101, 1196, 131)`，长 1192，
      // 而那一格只有 38）。
      for (final side in [HomeSidebarSide.top, HomeSidebarSide.bottom]) {
        await pumpSidebar(
          tester,
          stubEntries(),
          side: side,
          selectedTitle: '课程',
          onOverview: () {},
        );
        await tester.pumpAndSettle();
        final where = '（${side.name}）';
        final row = tester.getRect(find.byKey(const Key('homeSidebarItem-课程')));
        final pill = tester.getRect(find.byKey(const Key('homeSidebarFlyingPill')));

        expect(
          pill.left - row.left - HomeSidebar.pillInset,
          closeTo(0, 0.5),
          reason: '★ 横置：框的左缘要贴合那一格（主轴）$where',
        );
        expect(
          pill.width,
          closeTo(row.width - HomeSidebar.pillInset * 2, 0.5),
          reason: '★ 框的**长度**要跟那一格一样（实测 ${pill.width} vs 格 ${row.width}）$where',
        );
        expect(
          pill.top >= row.top - 0.5 && pill.bottom <= row.bottom + 0.5,
          isTrue,
          reason: '★ 框要整个落在那一格里面（交叉轴不许拉成整条滚动区）'
              '—— 实测 框=$pill 格=$row$where',
        );
      }
    });

    testWidgets('★ 横置：分组标题与行文字**逐字竖排**（竖置仍是整串横排）', (tester) async {
      await pumpSidebar(
        tester,
        stubEntries(),
        side: HomeSidebarSide.top,
        onOverview: () {},
      );
      await tester.pumpAndSettle();
      expect(find.text('课'), findsWidgets, reason: '★ 横置要逐字竖排：「课」自成一个 Text');
      expect(find.text('程'), findsWidgets, reason: '★ 横置要逐字竖排：「程」自成一个 Text');
      expect(
        find.text('课程'),
        findsNothing,
        reason: '★ 横置下**不许**再整串横排（那就是没竖排）',
      );
      final a = tester.getRect(find.text('课').first);
      final b = tester.getRect(find.text('程').first);
      expect(
        b.top,
        greaterThan(a.top),
        reason: '★ 「程」要排在「课」**下面**（竖排），实测 课=$a 程=$b',
      );
      expect(
        (b.left - a.left).abs(),
        lessThan(2),
        reason: '★ 两个字要**对齐同一列**',
      );

      // 竖置那一份仍是整串横排（回归：别把默认形态也改成竖排）。
      await pumpSidebar(
        tester,
        stubEntries(),
        side: HomeSidebarSide.left,
        onOverview: () {},
      );
      await tester.pumpAndSettle();
      expect(find.text('课程'), findsWidgets, reason: '竖置仍是整串横排');
      expect(find.text('课'), findsNothing, reason: '竖置**不许**逐字拆');
    });
  });

  // ---------------------------------------------------------------------------
  // 「侧栏顶部不再有固定项」（2026-10-11 · 用户原话：
  // 「把 ai 功能从顶部移动到底部固定区」+「侧边栏顶部不留 AI 了」）。
  //
  // 作废的旧口径：2026-09-19「电脑端AI助手在侧边栏放到和"数据一览"下方紧贴」——
  // 随之删掉的是 `HomeServiceEntry.sidebarPinned` 与 `homePinnedSidebarEntries`
  // （两处都成了死代码，留着只会让人以为还有"顶部固定项"这回事）。
  // ---------------------------------------------------------------------------
  group('侧栏顶部不再有固定项', () {
    testWidgets('AI 助手按**分组**排（落回「数据与信息」组里），不再紧贴「数据一览」', (tester) async {
      await pumpSidebar(
        tester,
        [
          entry('课程', HomeServiceGroup.ims),
          entry('AI 助手', HomeServiceGroup.info),
          entry('校历', HomeServiceGroup.info),
        ],
        onOverview: () {},
      );

      final overview = tester.getRect(
        find.byKey(const Key('homeSidebarOverview')),
      );
      final ai = tester.getRect(find.byKey(const Key('homeSidebarItem-AI 助手')));

      // ★ 反例判据：它**不再**紧贴「数据一览」（旧口径是 `closeTo(overview.bottom)`）。
      expect(
        ai.top,
        greaterThan(overview.bottom + HomeSidebar.rowHeight),
        reason: '★ AI 助手必须落回分组里，不许再紧贴「数据一览」'
            '（实测 ai.top=${ai.top}，概览底=${overview.bottom}）',
      );
      // 而且是排在它所属分组**标题之后**（「数据与信息」那个标题在它上面）。
      expect(
        tester.getRect(find.text(HomeServiceGroup.info.title)).top,
        lessThan(ai.top),
        reason: '它应当在「数据与信息」分组标题**下面**',
      );
      // 只此一处，不重复渲染。
      expect(find.byKey(const Key('homeSidebarItem-AI 助手')), findsOneWidget);
    });

    test('目录里已经没有任何「顶部固定项」：`sidebarPinned` 与那个取用函数都已删除', () {
      // 源代码守卫：这两个名字作为**代码**彻底消失（注释里提一句历史没关系，
      // 所以先把整行注释滤掉再判 —— 不然守卫会被自己的说明性注释绊倒）。
      String codeOf(String path) => File(path)
          .readAsStringSync()
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');

      final catalog = codeOf(
        'lib/features/home/presentation/home_service_catalog.dart',
      );
      final sidebar = codeOf(
        'lib/features/home/presentation/home_sidebar.dart',
      );
      expect(
        catalog.contains('sidebarPinned'),
        isFalse,
        reason: '★ `HomeServiceEntry.sidebarPinned` 应当已删（AI 移到侧栏底部了）',
      );
      expect(
        catalog.contains('homePinnedSidebarEntries'),
        isFalse,
        reason: '★ 取「顶部固定项」的函数应当已删',
      );
      expect(sidebar.contains('homePinnedSidebarEntries'), isFalse);
      expect(sidebar.contains('e.sidebarPinned'), isFalse);

      // 分组并集 = 全目录那条不变量不受影响（AI 仍属于 info 组）。
      final entries = homeServiceEntries(push: (_) {});
      final inGroup = homeServiceEntriesInGroup(entries, HomeServiceGroup.info);
      expect(inGroup.map((e) => e.title), contains('AI 助手'));
    });
  });

  /// 侧栏框线口径的守卫 —— **浅色 + 深色各跑一遍**。
  ///
  /// 2026-09-17：「顶部"数据一览"和教务系统之间不要显示分割线」；
  /// 2026-10-09 十三轮：「侧边栏不要有边框线」（把底部那条也撤了）；
  /// **2026-10-10 三十二轮（现行）**：「我希望侧边栏底部固定部分要有一个顶部框线，
  /// 但是不要有别的框线」—— 于是底部那一条**回来**，其余仍然一条不许有。
  ///
  /// ⚠ 为什么必须两种亮度都跑：`AppColors.hairline` 与裸
  /// `outlineVariant.withValues(alpha: 0.6)` 在**浅色下逐值相同**（实测：只跑浅色时
  /// 把线色换回裸写法，守卫照样绿 —— 等于没测），差别只出现在深色侧
  /// （`outlineVariant` 深色下自带 10% alpha，`withValues` 是替换不是相乘）。
  testWidgets('★ 侧栏只有底部固定区上沿那一条框线，别处一条都没有（浅 / 深各一遍）', (
    tester,
  ) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await pumpSidebar(
        tester,
        stubEntries(),
        onOverview: () {},
        selectedTitle: null,
        brightness: brightness,
        // 给一个真的 footer 行：确认那条线是"固定区上沿"而不是别处冒出来的。
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HomeSidebarFooterRow(
              key: homeSidebarAiKey,
              leading: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: 'AI 助手',
              onTap: () {},
            ),
          ],
        ),
      );

      final where = '（$brightness 亮度）';
      // ⚠ **必须 `pumpAndSettle`**：`MaterialApp` 换 theme 是**补间**的，
      // 紧接着那一帧量到的还是上一轮的主题（实测：`[light, dark]` 循环里第二轮
      // 读出来仍是 light —— 白折腾了半天，真因就在这一行）。
      await tester.pumpAndSettle();

      // 判据用 `colorScheme.brightness`（= `AppColors.isDark` 用的那个），
      // **不是** `Theme.of(...).brightness`（本仓 `_themeOf` 不设后者，虽已显式对齐）。
      expect(
        Theme.of(
          tester.element(find.byKey(homeSidebarAiKey)),
        ).colorScheme.brightness,
        brightness,
        reason: '用例前提：这一轮真的跑在 $brightness 下$where',
      );

      final overview = tester.getRect(
        find.byKey(const Key('homeSidebarOverview')),
      );
      final firstGroupTitle = tester.getRect(
        find.text(HomeServiceGroup.values.first.title),
      );
      expect(
        HomeServiceGroup.values.first.title,
        '教务系统',
        reason: '第一个分组应当就是教务系统（这条守卫的前提）',
      );
      expect(
        firstGroupTitle.top,
        greaterThanOrEqualTo(overview.bottom - 0.5),
        reason: '「数据一览」与教务系统之间不许有线$where',
      );

      // ① **不再用 `Divider` 实现**：侧栏里一个 `Divider` 都不该有。
      expect(
        find.byType(Divider),
        findsNothing,
        reason: '底部那条线不该是 Divider（收起态的窄轨里它会横向溢出）$where',
      );

      // ② 底部固定区上沿**必须**有那条线。
      //
      final footerTop = tester.getRect(find.byKey(homeSidebarAiKey)).top;

      // ③ 底部固定区上沿那道**轻分割线**（现行口径 · 三十四轮）：
      //    「不连接左右边界的轻分割线，去除阴影」。
      final lineRect = tester.getRect(
        find.byKey(const Key('homeSidebarFooterDivider')),
      );
      final barRect = tester.getRect(find.byKey(const Key('homeSidebar')));
      expect(find.byKey(homeSidebarAiKey), findsOneWidget, reason: where);

      // ★ **不连接左右边界**：左右各退 `pillInset`（与高亮胶囊左右对齐，
      //   不另立一套留白口径）—— 这是本轮改动的重点。
      expect(
        lineRect.left - barRect.left,
        HomeSidebar.pillInset,
        reason: '★ 分割线左端不许贴到侧栏左边界$where',
      );
      expect(
        barRect.right - lineRect.right,
        HomeSidebar.pillInset,
        reason: '★ 分割线右端不许贴到侧栏右边界$where',
      );
      expect(lineRect.height, 1, reason: '1px 细线$where');
      expect(
        lineRect.top,
        lessThanOrEqualTo(footerTop + 0.5),
        reason: '它应当在固定区上沿（实测 line=${lineRect.top}，固定区 top=$footerTop）'
            '$where',
      );

      // ★ **没有阴影**：整棵树里不许再出现"只有上边 + 带 boxShadow"的那套
      //   （三十三轮试过，用户 2026-10-10：「去除阴影」）。
      final painted = <BoxShadow>[];
      void collectShadows(Element el) {
        final w = el.widget;
        if (w is DecoratedBox) {
          final d = w.decoration;
          if (d is BoxDecoration) painted.addAll(d.boxShadow ?? const []);
        }
        el.visitChildren(collectShadows);
      }

      collectShadows(tester.binding.rootElement!);
      // 卡片形态那圈阴影不在本用例里（`card: false`），所以这里应当是空的。
      expect(
        painted.where((s) => s.blurRadius > 0).isEmpty,
        isTrue,
        reason: '★ 固定区上沿不许再画阴影（三十四轮「去除阴影」）—— 实测 $painted$where',
      );

      // 线色 = `AppColors.hairline`（换回裸写法在深色下会变成 60% 白，2026-09-17
      // 实测过"太亮"）。
      final lineColor = tester
          .widget<ColoredBox>(
            find.descendant(
              of: find.byKey(const Key('homeSidebarFooterDivider')),
              matching: find.byType(ColoredBox),
            ),
          )
          .color;
      expect(
        lineColor,
        AppColors.hairline(tester.element(find.byKey(homeSidebarAiKey))),
        reason: '★ 线色 = `AppColors.hairline` —— 换成裸 '
            '`outlineVariant.withValues(alpha: 0.6)` 在深色下会变成 60% 白（"太亮"）$where',
      );
    }
  });


  testWidgets('按分组列出全部条目，且分组顺序 = 枚举顺序', (tester) async {
    await pumpSidebar(tester, stubEntries());

    for (final e in stubEntries()) {
      expect(
        find.byKey(Key('homeSidebarItem-${e.title}')),
        findsOneWidget,
        reason: e.title,
      );
    }
    // 分组标题都在，且自上而下顺序固定。
    final offsets = [
      for (final g in stubGroups()) tester.getTopLeft(find.text(g.title)).dy,
    ];
    final sorted = [...offsets]..sort();
    expect(offsets, sorted, reason: '分组标题应按 HomeServiceGroup 顺序排列');
  });

  testWidgets('空分组不渲染标题', (tester) async {
    await pumpSidebar(tester, [entry('课程', HomeServiceGroup.ims)]);

    expect(find.text(HomeServiceGroup.ims.title), findsOneWidget);
    expect(find.text(HomeServiceGroup.study.title), findsNothing);
    expect(find.text(HomeServiceGroup.campus.title), findsNothing);
    expect(find.text(HomeServiceGroup.info.title), findsNothing);
  });

  testWidgets('没给 onSelect 时回落条目自带 onTap（旧行为兜底）', (tester) async {
    var tapped = '';
    await pumpSidebar(tester, [
      entry('课程', HomeServiceGroup.ims, onTap: () => tapped = '课程'),
      entry('校历', HomeServiceGroup.info, onTap: () => tapped = '校历'),
    ]);

    await tester.tap(find.byKey(const Key('homeSidebarItem-校历')));
    expect(tapped, '校历');
  });

  testWidgets('给了 onSelect 时只回调选中，不 push（第 2 条：内嵌而非跳转）', (tester) async {
    var pushed = '';
    HomeServiceEntry? selected;
    await pumpSidebar(
      tester,
      [
        entry('课程', HomeServiceGroup.ims, onTap: () => pushed = '课程'),
        entry('校历', HomeServiceGroup.info, onTap: () => pushed = '校历'),
      ],
      onSelect: (e) => selected = e,
    );

    await tester.tap(find.byKey(const Key('homeSidebarItem-校历')));
    expect(selected?.title, '校历');
    expect(pushed, isEmpty, reason: 'onSelect 给了就不该再跳转整页');
  });

  // 用户 2026-10-09 十轮：「我希望改成圆角高亮，侧边条改成短的圆角的」——
  // 选中态从「左侧通高 3px 指示条」改成**圆角胶囊**（同色淡底 + 很淡的同色描边）。
  testWidgets('选中行是圆角胶囊高亮（不再是左边条）', (tester) async {
    await pumpSidebar(
      tester,
      stubEntries(),
      selectedTitle: '分数估计',
      onSelect: (_) {},
    );

    /// 那**一个**会飞的高亮框（2026-10-10 三十一轮起，高亮不再是行内的一层 Container）。
    BoxDecoration pillOf(String title) => tester
        .widget<DecoratedBox>(find.byKey(const Key('homeSidebarFlyingPill')))
        .decoration
        as BoxDecoration;

    final selected = pillOf('分数估计');
    expect(
      selected.borderRadius,
      BorderRadius.circular(HomeSidebar.pillRadius),
      reason: '高亮必须是圆角（十轮口径）',
    );
    expect(
      selected.color?.a ?? 0,
      greaterThan(0.05),
      reason: '选中的胶囊要有底色',
    );
    // ⚠ **不再有左侧指示条**：`BoxDecoration.border` 要么为 null，要么是四边同宽的
    // 胶囊描边（`Border.all`），**不能**是「只有左边」的那种。
    if (selected.border != null) {
      final b = selected.border! as Border;
      expect(
        b.left.width,
        b.top.width,
        reason: '有描边时四边同宽（Border.all）；出现"只加粗左边"就是旧指示条复活了',
      );
      expect(b.right.width, b.top.width);
      expect(b.bottom.width, b.top.width);
    }

    // 三十一轮起高亮**只有一个**，所以判据从"未选中那行没有底色"改成
    // "那个框就停在**选中那一行**上"（飞行语义另有一组专门守，见「会飞的高亮框」）。
    expect(
      tester.getCenter(find.byKey(const Key('homeSidebarFlyingPill'))).dy,
      closeTo(
        tester.getCenter(find.byKey(const Key('homeSidebarItem-分数估计'))).dy,
        0.5,
      ),
      reason: '高亮框应当与选中行同心',
    );

    // 胶囊比行矮（上下各留 pillVerticalInset），圆角才看得出来。
    final outer = tester.widget<Container>(
      find
          .descendant(
            of: find.byKey(const Key('homeSidebarItem-分数估计')),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      tester.getSize(find.byKey(const Key('homeSidebarItem-分数估计'))).height,
      HomeSidebar.rowHeight,
      reason: '行高契约不变',
    );
    expect(
      (outer.padding! as EdgeInsets).vertical / 2,
      HomeSidebar.pillVerticalInset,
      reason: '胶囊上下要留出留白（否则圆角贴边看不出来）',
    );

    final selectedText = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('homeSidebarItem-分数估计')),
        matching: find.text('分数估计'),
      ),
    );
    expect(selectedText.style?.fontWeight, FontWeight.w600);
  });

  testWidgets('顶部「数据一览」：默认选中、点击回概览', (tester) async {
    var overviewTaps = 0;
    await pumpSidebar(
      tester,
      stubEntries(),
      onSelect: (_) {},
      onOverview: () => overviewTaps++,
    );

    expect(find.byKey(const Key('homeSidebarOverview')), findsOneWidget);
    expect(find.text(homeSidebarOverviewTitle), findsOneWidget);
    // 没传 selectedTitle → 概览行就是当前选中项。
    expect(
      tester
          .widget<Text>(find.text(homeSidebarOverviewTitle))
          .style
          ?.fontWeight,
      FontWeight.w600,
    );
    // 概览行在第一个分组标题之上。
    expect(
      tester.getTopLeft(find.text(homeSidebarOverviewTitle)).dy,
      lessThan(tester.getTopLeft(find.text(HomeServiceGroup.ims.title)).dy),
    );

    await tester.tap(find.byKey(const Key('homeSidebarOverview')));
    expect(overviewTaps, 1);
  });

  testWidgets('没给 onOverview 时不渲染概览行（旧调用点零改动）', (tester) async {
    await pumpSidebar(tester, stubEntries());
    expect(find.byKey(const Key('homeSidebarOverview')), findsNothing);
  });

  testWidgets('侧栏宽度 = homeSidebarWidth，条目行高一致', (tester) async {
    await pumpSidebar(tester, stubEntries());

    final bar = tester.getSize(find.byKey(const Key('homeSidebar')));
    expect(bar.width, homeSidebarWidth);
    for (final title in ['课程', '分数估计', '校历']) {
      expect(
        tester.getSize(find.byKey(Key('homeSidebarItem-$title'))).height,
        HomeSidebar.rowHeight,
        reason: title,
      );
    }
  });

  testWidgets('长标题不溢出（省略号）', (tester) async {
    await pumpSidebar(tester, [
      entry('这是一个非常非常非常长的服务名称用于验证省略号', HomeServiceGroup.ims),
    ]);
    expect(tester.takeException(), isNull);
  });

  // ---------------------------------------------------------------------------
  // 底部固定区（用户 2026-09-16 裁定：「桌面端把标题栏里的头像和设置都应该改到侧边
  // 导航栏，设置在下，头像在上，并且这两个是固定在底部不浮动的」）。
  // 生产装配在 `home_screen.dart`（头像 = AccountAvatar + 设置 = 齿轮图标），
  // 这里用假 leading 只守侧栏自身的排版与固定行为。
  // ---------------------------------------------------------------------------
  group('底部固定区', () {
    Widget footerWith({
      VoidCallback? onProfile,
      VoidCallback? onSettings,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeSidebarFooterRow(
          key: homeSidebarAiKey,
          leading: const Icon(Icons.person_outline, size: 18),
          label: 'AI 助手',
          onTap: onProfile ?? () {},
        ),
        HomeSidebarFooterRow(
          key: homeSidebarSettingsKey,
          leading: const Icon(Icons.settings_outlined, size: 18),
          label: '设置',
          onTap: onSettings ?? () {},
        ),
      ],
    );

    testWidgets('头像行在上、设置行在下，Key 与行高契约正确', (tester) async {
      await pumpSidebar(tester, stubEntries(), footer: footerWith());

      expect(find.byKey(homeSidebarAiKey), findsOneWidget);
      expect(find.byKey(homeSidebarSettingsKey), findsOneWidget);
      expect(find.text('AI 助手'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(homeSidebarAiKey)).dy,
        lessThan(tester.getTopLeft(find.byKey(homeSidebarSettingsKey)).dy),
        reason: '用户裁定：头像在上、设置在下',
      );
      expect(
        tester.getSize(find.byKey(homeSidebarAiKey)).height,
        HomeSidebar.footerRowHeight,
      );
    });

    testWidgets('固定在底部：列表滚动后它不动，且始终贴侧栏底边', (tester) async {
      // 矮视口 + 21 条服务 → 列表必然可滚。
      await pumpSidebar(
        tester,
        [
          for (var i = 0; i < 21; i++)
            entry('服务$i', HomeServiceGroup.values[i % 4]),
        ],
        footer: footerWith(),
        size: const Size(1200, 420),
      );

      final bar = tester.getRect(find.byKey(const Key('homeSidebar')));
      final before = tester.getTopLeft(find.byKey(homeSidebarSettingsKey)).dy;
      expect(
        tester.getBottomLeft(find.byKey(homeSidebarSettingsKey)).dy,
        closeTo(bar.bottom, 1),
        reason: '固定区必须贴侧栏底边',
      );

      // 滚服务列表 → 固定区纹丝不动。
      await tester.drag(
        find.byKey(const Key('homeSidebarItem-服务0')),
        const Offset(0, -160),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(homeSidebarSettingsKey)).dy,
        closeTo(before, 0.5),
      );
    });

    testWidgets('点两行分别回传「AI 助手」与「设置」', (tester) async {
      final taps = <String>[];
      await pumpSidebar(
        tester,
        stubEntries(),
        footer: footerWith(
          onProfile: () => taps.add('ai'),
          onSettings: () => taps.add('settings'),
        ),
      );

      await tester.tap(find.byKey(homeSidebarAiKey));
      await tester.tap(find.byKey(homeSidebarSettingsKey));
      await tester.pump();
      expect(taps, ['ai', 'settings']);
    });

    testWidgets('未传 footer 时底部区整块不画（旧调用点不受影响）', (tester) async {
      await pumpSidebar(tester, stubEntries());
      expect(find.byKey(homeSidebarAiKey), findsNothing);
      expect(find.byKey(homeSidebarSettingsKey), findsNothing);
    });
  });

  // ---------------------------------------------------------------------------
  // 高亮框的**移动 + 颜色/尺寸变化**动画
  // （用户 2026-10-10 三十轮：「我希望增加左侧侧边栏高亮切换动画」→
  //   三十一轮：「我希望是高亮框有移动和颜色大小改变动画」）。
  //
  // 口径（见 `HomeSidebar.pillDuration` 的注释）：侧栏里**只有一个**高亮框，
  // 换选中项时它从旧行的矩形**平移到**新行的矩形，颜色同时从旧条目的 accent 渐变过来。
  // ---------------------------------------------------------------------------
  group('高亮框会飞（移动 + 颜色/尺寸补间）', () {
    /// 那个高亮框此刻画出来的填充色。
    ///
    /// ⚠ 读 **render object 上正在生效的 decoration**（`RenderDecoratedBox.decoration`）——
    /// 那才是插值出来的颜色。读 `DecoratedBox.decoration` 是 widget 上的**目标值**，
    /// 动画中途也一直是终点值，"有没有补间"根本测不出来。
    Color? pillColor(WidgetTester tester) {
      final render = tester.renderObject(
        find.byKey(const Key('homeSidebarFlyingPill')),
      );
      final decoration = (render as RenderDecoratedBox).decoration;
      if (decoration is! BoxDecoration) return null;
      return decoration.color;
    }

    Rect pillRect(WidgetTester tester) =>
        tester.getRect(find.byKey(const Key('homeSidebarFlyingPill')));

    /// 在**同一个** `HomeSidebar` 实例上换选中项（不重挂），让补间真的跑起来。
    ///
    /// ⚠ 不能在同一个用例里再调一次 `pumpSidebar`：那个 helper 每次都
    /// `addTearDown(tester.view.reset)`，第二次调用会让整棵树重挂 → State 重建 →
    /// **动画从终点开始**（实测：中间帧直接是终值，看着像"没动画"）。
    Future<void> pumpWithSelection(
      WidgetTester tester,
      String? title, {
      bool collapsed = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                HomeSidebar(
                  entries: stubEntries(),
                  selectedTitle: title,
                  collapsed: collapsed,
                  onSelect: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('★ 换选中项：框**从旧行飞到新行**（中途停在两行之间）', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpWithSelection(tester, '课程');
      await tester.pumpAndSettle();
      final startY = pillRect(tester).top;
      final courseY = tester
          .getRect(find.byKey(const Key('homeSidebarItem-课程')))
          .top;
      final electiveY = tester
          .getRect(find.byKey(const Key('homeSidebarItem-选课')))
          .top;
      expect(
        startY,
        closeTo(courseY + HomeSidebar.pillVerticalInset, 0.5),
        reason: '起点应当是「课程」那一行的胶囊位置',
      );
      expect(electiveY, greaterThan(courseY), reason: '「选课」在「课程」下面（用例前提）');

      // 换成「选课」 —— **同一个实例上重建**，飞行才会跑。
      await pumpWithSelection(tester, '选课');
      await tester.pump();
      await tester.pump(HomeSidebar.pillDuration ~/ 2);

      final midY = pillRect(tester).top;
      expect(
        midY,
        greaterThan(startY + 1),
        reason: '★ 中途必须已经离开起点（实测 $midY vs 起点 $startY）'
            '—— 等于起点就是没动画（瞬切）',
      );
      expect(
        midY,
        lessThan(electiveY + HomeSidebar.pillVerticalInset - 1),
        reason: '★ 中途必须**还没到**终点（实测 $midY）—— 直接到终点也是没动画',
      );

      await tester.pumpAndSettle();
      expect(
        pillRect(tester).top,
        closeTo(electiveY + HomeSidebar.pillVerticalInset, 0.5),
        reason: '飞完必须正好落在「选课」那一行上',
      );
    });

    testWidgets('★ 颜色**一起**补间：中途既不是旧色也不是新色', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpWithSelection(tester, '课程');
      await tester.pumpAndSettle();
      final oldColor = pillColor(tester);

      await pumpWithSelection(tester, '选课');
      // ⚠ 换项之后要**先推一帧**让 `_retarget` 跑（它挂在 post-frame 回调上），
      // 再推进半程；否则量到的还是上一帧的状态。
      await tester.pump();
      await tester.pump(HomeSidebar.pillDuration ~/ 2);
      final midColor = pillColor(tester);

      await tester.pumpAndSettle();
      final newColor = pillColor(tester);

      expect(oldColor, isNotNull);
      expect(newColor, isNotNull);
      expect(
        midColor,
        isNot(oldColor),
        reason: '中途不该还是旧色（那就是没补间）',
      );
      expect(
        midColor,
        isNot(newColor),
        reason: '中途也不该已经是新色（那就是瞬切）',
      );
      // 颜色确实在旧色与新色之间（逐通道比，容差留给缓动）。
      expect(
        (midColor!.b - oldColor!.b).abs() + (midColor.r - oldColor.r).abs(),
        greaterThan(0),
        reason: '两个条目的 accent 不同，插值后必然在某一通道上不同',
      );
    });

    testWidgets('★ 收起态：框的**宽度也跟着补间**（尺寸改变动画）', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpWithSelection(tester, '课程');
      await tester.pumpAndSettle();
      final wide = pillRect(tester).width;
      expect(wide, greaterThan(HomeSidebar.collapsedWidth));

      // 收起侧栏：宽度是补间的（`collapseDuration`），高亮框要跟着量到的行一起缩。
      await pumpWithSelection(tester, '课程', collapsed: true);
      await tester.pump();
      await tester.pump(HomeSidebar.pillDuration ~/ 2);
      final mid = pillRect(tester).width;
      expect(
        mid,
        lessThan(wide),
        reason: '中途应当已经比展开态窄（实测 $mid vs $wide）',
      );
      expect(
        mid,
        greaterThan(0),
        reason: '不许在中间帧塌成 0',
      );

      await tester.pumpAndSettle();
      expect(
        pillRect(tester).width,
        closeTo(HomeSidebar.collapsedWidth - HomeSidebar.pillInset * 2, 0.5),
        reason: '收起到底 = 栏宽减去左右各一个 pillInset',
      );
    });

    testWidgets('★ 高亮框**只有一个**，且不吃点击（行照旧能点）', (tester) async {
      final taps = <String>[];
      await pumpSidebar(
        tester,
        stubEntries(),
        selectedTitle: '课程',
        onSelect: (e) => taps.add(e.title),
      );
      expect(
        find.byKey(const Key('homeSidebarFlyingPill')),
        findsOneWidget,
        reason: '三十一轮口径 = 侧栏里只有一个会飞的框（不是每行各一个）',
      );
      // 框盖在行上，但必须 `IgnorePointer` —— 否则点到的是框、行收不到事件。
      await tester.tap(find.byKey(const Key('homeSidebarItem-选课')));
      await tester.pump();
      expect(taps, ['选课'], reason: '高亮框不许抢走点击');
    });

    testWidgets('★ 列表滚动时框**跟着行走**（不是钉在原地）', (tester) async {
      // 造一个长到必须滚的列表；选**中段**那一行 —— 滚一点点它还在可视区里
      // （滚出可视区时框会被有意藏起来，那是另一条用例的事）。
      final many = [
        for (var i = 0; i < 40; i++)
          entry('条目$i', HomeServiceGroup.info, accent: const Color(0xFF536DFE)),
      ];
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSidebar(
        tester,
        many,
        selectedTitle: '条目20',
        onSelect: (_) {},
      );
      await tester.pumpAndSettle();

      /// 框与它该在的那一行的相对位置（= 0 表示正正好）。
      double offsetFrom(String title) =>
          pillRect(tester).top -
          tester.getRect(find.byKey(Key('homeSidebarItem-$title'))).top -
          HomeSidebar.pillVerticalInset;

      expect(offsetFrom('条目20'), closeTo(0, 0.5), reason: '起始：框贴在被选中那行上');
      final rowTopBefore = tester
          .getRect(find.byKey(const Key('homeSidebarItem-条目20')))
          .top;

      // 滚下去（幅度小于到可视区底边的距离，保证那一行还在屏幕上）。
      await tester.drag(
        find.byKey(const Key('homeSidebar')),
        const Offset(0, -40),
      );
      await tester.pumpAndSettle();

      final rowTopAfter = tester
          .getRect(find.byKey(const Key('homeSidebarItem-条目20')))
          .top;
      expect(
        rowTopAfter,
        lessThan(rowTopBefore - 10),
        reason: '前提：这一滚真的把那行挪上去了（实测 $rowTopBefore → $rowTopAfter）',
      );
      // ⚠ 真因之一：框画在**栏坐标系**里，行的全局位置随滚动变 —— 不重新量就是
      // "列表在滚、框钉在原地"，看起来完全不对。所以滚完必须仍然贴着那一行。
      expect(
        offsetFrom('条目20'),
        closeTo(0, 0.5),
        reason: '滚过之后框必须仍然贴在被选中那一行上'
            '（实测偏离 ${offsetFrom('条目20')}）',
      );
    });

    testWidgets('★ 滚动时框**逐帧贴合**，不许"慢慢追"', (tester) async {
      // 用户 2026-10-10 三十五轮：「当左侧导航栏滚动时，会导致高亮矩形位置不能随着滚动
      // 立刻相应位置，而是慢慢变到目标位置」。
      //
      // 真因（逐帧实测）：滚动通知是在 **reflow 之前**到的 —— 那一刻"重新量"读到的还是
      // **上一帧**的位置（行已经到 784，量出来仍是 788），于是**恒定落后一个滚动步长**
      // （实测浅色 4px）。修法 = 按 `ScrollPosition` 的增量把框平移
      // （行的 y 与 pixels 严格反向），当帧就对齐。
      //
      // ⚠ 这条守卫**必须**：① 用 `startGesture` + `moveBy` 一小步一小步推
      // （`tester.drag` 会一次走完并带上回弹，中间帧看不到）；
      // ② 每步只 `pump()` **一帧**就量 —— 用 `pumpAndSettle` 的话"慢慢追"也能追平，
      // 守卫就白写了（第一版如此，恒落后 4px 却照样绿）。
      final many = [
        for (var i = 0; i < 60; i++)
          entry('条目$i', HomeServiceGroup.info, accent: const Color(0xFF536DFE)),
      ];
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSidebar(
        tester,
        many,
        selectedTitle: '条目20',
        onSelect: (_) {},
      );
      await tester.pumpAndSettle();

      double lag() =>
          pillRect(tester).top -
          tester.getRect(find.byKey(const Key('homeSidebarItem-条目20'))).top -
          HomeSidebar.pillVerticalInset;

      expect(lag(), closeTo(0, 0.5), reason: '起始就贴合');

      var moved = 0;
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('homeSidebar'))),
      );
      for (var step = 0; step < 8; step++) {
        final before = tester
            .getRect(find.byKey(const Key('homeSidebarItem-条目20')))
            .top;
        await gesture.moveBy(const Offset(0, -12));
        await tester.pump(); // 只一帧
        final after = tester
            .getRect(find.byKey(const Key('homeSidebarItem-条目20')))
            .top;
        if ((after - before).abs() < 0.5) continue; // 这一步没真的滚（到边界了）
        moved++;
        expect(
          lag(),
          closeTo(0, 0.5),
          reason: '★ 第 $step 步滚完的**当帧**，框必须还贴在那一行上'
              '（实测落后 ${lag()}；行 $before → $after）——'
              '落后就是"慢慢变到目标位置"那个 bug 复活了',
        );
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moved, greaterThanOrEqualTo(3), reason: '前提：这几步真的滚动了');
      expect(lag(), closeTo(0, 0.5), reason: '松手（含回弹）之后仍然贴合');
    });
    testWidgets('★ 选中行滚出可视区时，框不许糊到底部固定区上', (tester) async {
      final many = [
        for (var i = 0; i < 40; i++)
          entry('条目$i', HomeServiceGroup.info, accent: const Color(0xFF536DFE)),
      ];
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSidebar(
        tester,
        many,
        selectedTitle: '条目0',
        onSelect: (_) {},
        footer: Column(
          children: [
            HomeSidebarFooterRow(
              key: homeSidebarAiKey,
              leading: const SizedBox.shrink(),
              label: 'AI 助手',
              onTap: () {},
            ),
            HomeSidebarFooterRow(
              key: homeSidebarSettingsKey,
              leading: const SizedBox.shrink(),
              label: '设置',
              onTap: () {},
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final footerTop = tester
          .getRect(find.byKey(homeSidebarAiKey))
          .top;

      // 把被选中的第一行滚到看不见。
      await tester.drag(
        find.byKey(const Key('homeSidebar')),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();

      final pill = find.byKey(const Key('homeSidebarFlyingPill'));
      // 框可以整个藏起来（`SizedBox.shrink()`），但**只要还在画**就不许越界。
      if (pill.evaluate().isNotEmpty) {
        final rect = tester.getRect(pill);
        if (rect.height > 0) {
          expect(
            rect.bottom,
            lessThanOrEqualTo(footerTop + 0.5),
            reason: '★ 框不许画到不滚动的底部固定区上（那里是头像 / 设置两行）',
          );
        }
      }
    });

    testWidgets('★ 飞行是**单调**的：逐帧采样不许往回跳 / 不许跳空', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpWithSelection(tester, '课程');
      await tester.pumpAndSettle();
      final start = pillRect(tester).top;

      // 跨好几个分组（长距离飞行，最容易看出跳变）。
      await pumpWithSelection(tester, '校历');
      await tester.pump();

      final tops = <double>[start];
      // ⚠ **飞一半时再换一次目标** —— 用户报的「位置会闪动」就出在这条路上
      // （目标在半途变了）。只换一次的话这条守卫抓不到任何东西：
      // 实测把起点改回旧写法（`_from = _target`）它照样绿。
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        tops.add(pillRect(tester).top);
        if (i == 2) {
          await pumpWithSelection(tester, '宿舍电费');
        }
      }
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        tops.add(pillRect(tester).top);
      }
      await tester.pumpAndSettle();
      tops.add(pillRect(tester).top);

      // ① 相邻两帧不许"跳空"：位移不许超过全程的一大半（那就是瞬移 / 闪）。
      final span = tops.reduce((a, b) => a > b ? a : b) -
          tops.reduce((a, b) => a < b ? a : b);
      expect(span, greaterThan(40), reason: '用例前提：这一跳确实有距离');
      for (var i = 1; i < tops.length; i++) {
        expect(
          (tops[i] - tops[i - 1]).abs(),
          lessThanOrEqualTo(span * 0.6),
          reason: '★ 第 $i 帧跳空了：${tops[i - 1]} → ${tops[i]}'
              '（整串 $tops）',
        );
      }
      // ② 中途必须出现过"在两端之间"的帧（说明真是一格格挪过去的）。
      final lowest = tops.reduce((a, b) => a < b ? a : b);
      final highest = tops.reduce((a, b) => a > b ? a : b);
      expect(
        tops.any((t) => t > lowest + 1 && t < highest - 1),
        isTrue,
        reason: '★ 中途必须出现过中间位置（整串 $tops）',
      );
    });

    testWidgets('★ 点底部固定区：框会飞过去（不是"啪"地消失）', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> pumpFooterSelected(bool settingsSelected) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  HomeSidebar(
                    entries: stubEntries(),
                    // 选中底部那两行时 `selectedTitle` 也是 null（概览同样为 null）→
                    // 由 `overviewSelected: false` 把它与概览区分开。
                    selectedTitle: null,
                    footerSelected: true,
                    overviewSelected: false,
                    onSelect: (_) {},
                    onOverview: () {},
                    footer: Column(
                      children: [
                        HomeSidebarFooterRow(
                          key: homeSidebarAiKey,
                          selected: !settingsSelected,
                          leading: const SizedBox.shrink(),
                          label: 'AI 助手',
                          onTap: () {},
                        ),
                        HomeSidebarFooterRow(
                          key: homeSidebarSettingsKey,
                          selected: settingsSelected,
                          leading: const SizedBox.shrink(),
                          label: '设置',
                          onTap: () {},
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      // 起始：选中目录里的「课程」。
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                HomeSidebar(
                  entries: stubEntries(),
                  selectedTitle: '课程',
                  onSelect: (_) {},
                  onOverview: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      final startTop = pillRect(tester).top;

      // 切到「设置」（底部固定区）。
      await pumpFooterSelected(true);
      await tester.pump();

      final tops = <double>[startTop];
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final pill = find.byKey(const Key('homeSidebarFlyingPill'));
        tops.add(pill.evaluate().isEmpty ? double.nan : pillRect(tester).top);
      }

      // ⚠ 用户 2026-10-10：「位置会闪动」。若底部那两行**不参与高亮**，
      // 点它们时 `_measure()` 返回 null → 框直接消失（`SizedBox.shrink()`），
      // 观感就是"啪"地一闪；再点回目录条目又"啪"地出现。
      expect(
        tops.every((t) => !t.isNaN),
        isTrue,
        reason: '★ 点底部固定区时框不该整个消失（那一下就是闪）：$tops',
      );
      expect(
        tops.last,
        greaterThan(startTop),
        reason: '应当飞到底部那一行去（实测 $tops）',
      );
    });

    testWidgets('时长与侧栏其它补间同档（200ms 级，不是几十毫秒的闪）', (tester) async {
      expect(
        HomeSidebar.pillDuration.inMilliseconds,
        greaterThanOrEqualTo(120),
        reason: '太短就等于瞬切',
      );
      expect(
        HomeSidebar.pillDuration.inMilliseconds,
        lessThanOrEqualTo(320),
        reason: '太长会显得粘滞',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 卡片形态（用户 2026-10-09 二轮：「我希望 内容区一个卡片、侧栏一个卡片，然后都是
  // 在设置了可选的。可以都不显示为卡片样式」+「要阴影」）。
  //
  // 形状 / 底色 / 阴影的**取值口径**在 `lib/design/card_frame.dart`（`test/` 里没有
  // 单独的 card_frame 守卫文件，取值断言就落在这里）；这道缝（卡片与窗口边缘之间的
  // 留白）由 `home_screen.dart` 的 `AnimatedPadding` 负责，本文件守侧栏自己那一半。
  // ---------------------------------------------------------------------------
  group('卡片形态', () {
    /// 卡片形态下那一层画形状的 `Container`（`CardFrame` 自己那层）。
    ///
    /// ⚠ 按 `cardFrameContainerKey` 取，**别用** `find.byType(Container)` /
    /// `descendant(of: CardFrame, …)`：`CardFrame` 的子树里不止一个 `Container`
    /// （补间层 + 它自己那层），`widget<Container>()` 会 `Bad state: Too many elements`
    /// （实测踩过）。
    /// ⚠ 两种形态（card true/false）都是**同一个** `Container`，只是 decoration 不同 ——
    /// 这是刻意的（换形态不许重挂子树，见 §44.4）。
    BoxDecoration decorationOf(WidgetTester tester) {
      final container = tester.widget<Container>(
        find.byKey(cardFrameContainerKey),
      );
      return container.decoration! as BoxDecoration;
    }

    Container frameContainerOf(WidgetTester tester) =>
        tester.widget<Container>(find.byKey(cardFrameContainerKey));

    /// 侧栏本体的底色。
    ///
    /// ⚠ 侧栏那层是 `AnimatedContainer`（十二轮起宽度补间），而它**没有 `color`
    /// getter** —— `color:` 传进去之后落在 `decoration`（`BoxDecoration.color`）里。
    Color? sidebarBackgroundOf(WidgetTester tester) {
      final body = tester.widget<AnimatedContainer>(
        find.byKey(const Key('homeSidebar')),
      );
      return (body.decoration as BoxDecoration?)?.color;
    }

    testWidgets('默认（card=false）零包裹：与改造前逐像素一致', (tester) async {
      await pumpSidebar(tester, stubEntries());

      // 底色还是那一档通栏分区色（不是卡片色）。
      final context = tester.element(find.byKey(const Key('homeSidebar')));
      // ⚠ 侧栏本体是 `AnimatedContainer`（十二轮起宽度补间），别按 `Container` 取；
      // 而且 `color` 传进去之后是**藏在 decoration 里**的（没有 `color` getter）。
      expect(
        sidebarBackgroundOf(tester),
        Theme.of(context).colorScheme.surfaceContainerLow,
        reason: '不开卡片时底色不许变（通栏分区色）',
      );
      // 没有圆角 / 描边 / 阴影：decoration 是那个「占位」（圆角 0、无描边无阴影）。
      // ⚠ 不是「整层消失」—— `CardFrame` 现在**两种形态返回同一个组件**
      // （否则换形态会让子树重新挂载，内嵌页的滚动位置会归零，见 §44.4 的新条目）。
      final frame = frameContainerOf(tester);
      final decoration = frame.decoration! as BoxDecoration;
      expect(decoration.border, isNull, reason: '不是卡片时不许有描边');
      expect(decoration.boxShadow, isNull, reason: '不是卡片时不许有阴影');
      expect(
        decoration.borderRadius,
        BorderRadius.circular(0),
        reason: '不是卡片时圆角 0（= 逐像素与改造前一致）',
      );
    });

    testWidgets('card=true：底色换成卡片色（浅色纯白 / 深色 #1A1A1A）', (tester) async {
      await pumpSidebar(tester, stubEntries(), card: true);

      final context = tester.element(find.byKey(const Key('homeSidebar')));
      expect(
        sidebarBackgroundOf(tester),
        appCardColorOf(Theme.of(context).colorScheme),
      );
    });

    testWidgets('card=true：圆角 = kCardFrameRadius、描边 = 卡片描边口径', (tester) async {
      await pumpSidebar(tester, stubEntries(), card: true);

      final context = tester.element(find.byKey(const Key('homeSidebar')));
      final decoration = decorationOf(tester);
      expect(
        decoration.borderRadius,
        BorderRadius.circular(kCardFrameRadius),
      );
      expect(
        (decoration.border! as Border).top.color,
        appCardBorderSide(Theme.of(context).colorScheme).color,
        reason: '区域卡的描边必须与页面内卡片同源（浅色暖灰 / 深色 10% 白）',
      );
    });

    // 用户 2026-10-09 十五轮：「我希望卡片圆角大小也是可控的」。
    testWidgets('★ 圆角跟着 radius 走（0 = 直角档也要真的生效）', (tester) async {
      await pumpSidebar(tester, stubEntries(), card: true, radius: 20);
      expect(
        decorationOf(tester).borderRadius,
        BorderRadius.circular(20),
        reason: '传进去的 radius 必须落到 decoration 上（不许被常量吃掉）',
      );
      // 描边不随圆角变（阴影看开关，见下一条用例）。
      expect(decorationOf(tester).border, isNotNull);
      expect(
        decorationOf(tester).boxShadow,
        isNull,
        reason: '★ 默认**没有**阴影（2026-10-10 三十六轮当面选定）',
      );

      // 显式开阴影：圆角 0 也照样有（阴影不吃圆角）。
      await pumpSidebar(
        tester,
        stubEntries(),
        card: true,
        radius: 0,
        cardShadow: true,
      );
      expect(
        decorationOf(tester).borderRadius,
        BorderRadius.circular(0),
        reason: '0 = 直角（纯色块 + 投影），这是允许的一档',
      );
      expect(
        decorationOf(tester).boxShadow,
        isNotNull,
        reason: '圆角 0 时阴影仍在（阴影不吃圆角）',
      );
    });

    testWidgets('★ 阴影是**可选的**：默认关、显式开才有（用户 2026-10-10 三十六轮）', (
      tester,
    ) async {
      // ① 默认（不传 cardShadow）→ 没有阴影。
      await pumpSidebar(tester, stubEntries(), card: true);
      expect(
        decorationOf(tester).boxShadow,
        isNull,
        reason: '★ 默认没有阴影（当面选定的口径）',
      );
      expect(
        decorationOf(tester).border,
        isNotNull,
        reason: '关阴影**不影响描边**（卡片形态照旧分得出来）',
      );

      // ② 显式开 → 两层，峰值够（口径与从前一致）。
      await pumpSidebar(
        tester,
        stubEntries(),
        card: true,
        cardShadow: true,
      );
      final shadows = decorationOf(tester).boxShadow;
      expect(shadows, isNotNull);
      // 两层（Material elevation 那套规模）：小 blur 勾边 + 大 blur 扩散。
      // ⚠ 单层 vshell 的 `alpha .14 / blur 12` 在 Flutter 里逐像素测不到
      // （见 `card_frame.dart` 里那条实测注释），所以这里连**层数与峰值 alpha** 一起钉住。
      expect(shadows, hasLength(2));
      expect(
        shadows!.map((s) => s.color.a).reduce((a, b) => a > b ? a : b),
        greaterThanOrEqualTo(0.14),
        reason: '峰值强度不够就测不出阴影（实测 0.14 单层在大 blur 下只有 ~0.7%）',
      );
      expect(shadows.map((s) => s.blurRadius), containsAll(<double>[3, 12]));

      // ③ 关掉之后**又没有**了（开关是双向的，不是一次性）。
      await pumpSidebar(tester, stubEntries(), card: true);
      expect(
        decorationOf(tester).boxShadow,
        isNull,
        reason: '★ 关掉之后必须真的没有阴影',
      );
    });

    testWidgets('card=true：内容按圆角裁掉（内嵌页的底色不许盖住圆角）', (tester) async {
      await pumpSidebar(tester, stubEntries(), card: true);

      // ⚠ 断言的是那个 `Container` 的 `clipBehavior`，不是「找一个 ClipRRect」：
      // 圆角裁剪走 decoration 的 `borderRadius`，树里**没有** ClipRRect（实测踩过）。
      final frame = frameContainerOf(tester);
      expect(frame.clipBehavior, Clip.antiAlias);
      expect(
        (frame.decoration! as BoxDecoration).borderRadius,
        BorderRadius.circular(kCardFrameRadius),
        reason: '裁剪半径必须与框线半径同源，否则内容会在圆角处透出来',
      );
      expect(find.byKey(const Key('homeSidebar')), findsOneWidget);
    });

    testWidgets('宽高契约不变：卡片形态不改侧栏宽度，底部固定区仍贴底边', (tester) async {
      await pumpSidebar(
        tester,
        stubEntries(),
        card: true,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HomeSidebarFooterRow(
              key: homeSidebarAiKey,
              leading: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: 'AI 助手',
              onTap: () {},
            ),
            HomeSidebarFooterRow(
              key: homeSidebarSettingsKey,
              leading: const Icon(Icons.settings_outlined, size: 18),
              label: '设置',
              onTap: () {},
            ),
          ],
        ),
      );

      expect(
        tester.getSize(find.byKey(const Key('homeSidebar'))).width,
        homeSidebarWidth,
      );
      expect(
        tester.getBottomLeft(find.byKey(homeSidebarSettingsKey)).dy,
        closeTo(tester.getRect(find.byKey(const Key('homeSidebar'))).bottom, 1),
      );
      expect(tester.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // 可收起（用户 2026-10-09 七轮：「我希望侧边栏可收起」）。
  // ---------------------------------------------------------------------------
  group('可收起', () {
    testWidgets('未收起时画展开/收起按钮', (tester) async {
      var toggles = 0;
      await pumpSidebar(
        tester,
        stubEntries(),
        onToggleCollapsed: () => toggles++,
      );

      // ⚠ 2026-10-09 起这枚按钮**只在标题栏**（用户：「我希望展开 / 收起侧边栏的按钮
      // 放在标题栏」）—— 侧栏里不再画，入口由 home_screen 的 _publishSidebarToggle`n      // 发布到 WindowTitleBarActions.leading（守卫见 	est/home_sidebar_test.dart`n      // 的源码守卫那组 + 	est/window_title_bar_test.dart）。
      expect(find.byKey(homeSidebarToggleKey), findsNothing,
          reason: '侧栏里不再自带展开 / 收起按钮（已挪到标题栏）');
      expect(toggles, 0, reason: '没有按钮可点');
    });

    testWidgets('★ 底部两行的图标拿**功能特征色**，不是正文色（深/浅各一遍）', (tester) async {
      // 用户 2026-10-11：「为什么底部悬停的两个功能图标没有颜色，而是白色」。
      //
      // 真因：那两行的 `leading` 图标**写死了 `scheme.onSurface`**（正文色）——
      // 深色主题下就是**白**、浅色下是深灰，与上方目录行 /「数据一览」那套
      // 「图标拿 accent」的语言不一致。
      //
      // ⚠ 判据要**逐色比**，不能只判 `isNotNull`（正文色也是个颜色，只判非空这条会白跑）。
      // ⚠ 也不能拿 `feature_palette` 的 const `FeaturePalette.cardAccent` 比：
      // 正确写法是 `fp(context).cardAccent`（**随明暗分档**，深色提亮成 `#F2555A`）。
      // 所以这里用 `FeatureColors.forBrightness(brightness).cardAccent` 算期望值。
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final expected = FeatureColors.forBrightness(brightness).cardAccent;
        await pumpSidebar(
          tester,
          stubEntries(),
          brightness: brightness,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeSidebarFooterRow(
                key: homeSidebarAiKey,
                leading: Icon(
                  Icons.auto_awesome_outlined,
                  size: 18,
                  color: expected,
                ),
                label: 'AI 助手',
                onTap: () {},
                iconColor: expected,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final where = '（$brightness）';
        // `iconColor` 生效 = 那一行里 `IconTheme` 的 color 就是它。
        final theme = tester.widget<IconTheme>(
          find
              .descendant(
                of: find.byKey(homeSidebarAiKey),
                matching: find.byType(IconTheme),
              )
              .first,
        );
        expect(
          theme.data.color,
          expected,
          reason: '★ 图标必须拿特征色，不许跟随正文色 —— $where'
              '（正文色实测 ${Theme.of(tester.element(find.byKey(homeSidebarAiKey))).colorScheme.onSurface}）',
        );
        expect(
          theme.data.color,
          isNot(
            Theme.of(
              tester.element(find.byKey(homeSidebarAiKey)),
            ).colorScheme.onSurface,
          ),
          reason: '★ 尤其不许等于 `onSurface`（深色下那是白色，就是用户看到的现象）$where',
        );
        // 图标真的按这个色画（`Icon.color` 为 null = 跟随 IconTheme，也是对的）。
        final icon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(homeSidebarAiKey),
            matching: find.byIcon(Icons.auto_awesome_outlined),
          ),
        );
        expect(icon.color ?? theme.data.color, expected, reason: where);
      }
    });

    testWidgets('★「设置」那行用中性浅灰，与「AI 助手」的红分开（深/浅各一遍）', (tester) async {
      // 用户 2026-10-11：「我希望给设置换一个颜色」→「还是浅灰吧」。
      //
      // ⚠ 这条有两个**容易白跑**的地方，判据都绕开了：
      // ① 只判 `isNotNull` 没用 —— 上一版就是红的，也是个颜色；
      // ② 只判"两行颜色不同"也不够 —— 要**认出那个灰就是登记的那一档**。
      // 所以逐色比 `fp(context).settings`，并额外钉一条"不许走 `featureTone` 提亮"
      // （提亮后是 `#8EA3AE`，会与 guidGuide / studentInfo / rules / deadlineOther 撞车）。
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final accent = FeatureColors.forBrightness(brightness);
        final expected = accent.settings;
        await pumpSidebar(
          tester,
          stubEntries(),
          brightness: brightness,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeSidebarFooterRow(
                key: homeSidebarSettingsKey,
                leading: Icon(
                  Icons.settings_outlined,
                  size: 18,
                  color: expected,
                ),
                label: '设置',
                onTap: () {},
                iconColor: expected,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final where = '（$brightness）';
        final theme = tester.widget<IconTheme>(
          find
              .descendant(
                of: find.byKey(homeSidebarSettingsKey),
                matching: find.byType(IconTheme),
              )
              .first,
        );
        expect(theme.data.color, expected, reason: '★ 设置行必须是那一档中性灰 $where');

        // ★ 不许是 `featureTone` 提亮的结果（那会撞车）。
        expect(
          theme.data.color,
          isNot(featureTone(FeaturePalette.settings)),
          reason: '★ 中性灰**不能**走 featureTone 提亮 —— 提亮后是 '
              '${featureTone(FeaturePalette.settings)}，与另外四档中性色撞成一个颜色$where',
        );
        // ★ 不许与 AI 的主题红相同（要能一眼分开两行）。
        expect(
          theme.data.color,
          isNot(accent.cardAccent),
          reason: '★ 设置那行不许还是主题红（那就等于没换）$where',
        );
      }
    });

    test('★ 设置那档中性灰的对比度：浅深两侧都过 AA（4.5:1）', () {
      // 这条是**纯数值守卫**（不 pump）：灰最容易踩的坑是"深色下看不见"。
      // 基准底 = 侧栏底色（浅 `#FFFFFF` / 深 `#1A1A1A`）。
      double lum(Color c) {
        double ch(double v) => v <= 0.03928
            ? v / 12.92
            : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
        return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
      }

      double ratio(Color a, Color b) {
        final la = lum(a), lb = lum(b);
        final hi = math.max(la, lb), lo = math.min(la, lb);
        return (hi + 0.05) / (lo + 0.05);
      }

      final light = FeatureColors.light.settings;
      final dark = FeatureColors.dark.settings;
      expect(
        ratio(light, const Color(0xFFFFFFFF)),
        greaterThanOrEqualTo(4.5),
        reason: '★ 浅色侧栏底上要过 AA（实测 '
            '${ratio(light, const Color(0xFFFFFFFF)).toStringAsFixed(2)}:1）',
      );
      expect(
        ratio(dark, const Color(0xFF1A1A1A)),
        greaterThanOrEqualTo(4.5),
        reason: '★ 深色侧栏底上要过 AA（实测 '
            '${ratio(dark, const Color(0xFF1A1A1A)).toStringAsFixed(2)}:1）'
            '—— 灰最容易在这里栽（`#6B6B6B` 压 `#1A1A1A` 只有 2.9:1）',
      );
    });

    test('★ 装配守卫：`home_screen` 真把那一档灰接到「设置」行上了', () {
      // ⚠⚠ 这条是补出来的 —— 上面那条 widget 用例**测不到接线**：
      // 它自己构造 `HomeSidebarFooterRow` 并把色传进去，所以哪怕 `home_screen` 里
      // 写的是 `cardAccent`（= 设置还是红的、等于没换），那条照样绿（**实测踩过**：
      // 把接线退回 `cardAccent` 后它依然 All tests passed）。
      // 判据必须是**源码**：设置那一行取的是 `fp(context).settings`。
      final src = File(
        'lib/features/home/presentation/home_screen.dart',
      ).readAsStringSync();

      // ⚠⚠ 切块方式**很关键**：最初写成「从 key 起固定 700 字符」，而设置那一行的
      // `iconColor:` 落在那 700 字符**之外**（整块实测 841 字符）→ 变异验证时
      // 把接线退回 `cardAccent` 它**照样绿**（假绿，实测踩过）。
      // 改成**按行**切：从 key 那一行起，直到下一个 `HomeSidebarFooterRow(` 为止。
      final lines = src.split('\n');
      final start = lines.indexWhere((l) => l.contains('homeSidebarSettingsKey'));
      expect(start, greaterThan(0), reason: '设置行应当在 home_screen 里');
      var end = start + 1;
      while (end < lines.length &&
          !lines[end].contains('HomeSidebarFooterRow(') &&
          !lines[end].contains('],')) {
        end++;
      }
      final block = lines.sublist(start, end).join('\n');
      expect(
        block.length,
        greaterThan(200),
        reason: '切出来的块别太短（否则等于没检查）',
      );

      expect(
        block,
        contains('fp(context).settings'),
        reason: '★ 设置那行必须取 `fp(context).settings`（那一档中性灰）',
      );
      // ⚠⚠ **正面判据**：那一行里"取色"的语句**必须恰好两句**，且两句都是它。
      // 最初写成"黑名单"（不许出现 `cardAccent` / `scheme.onSurface` 这两个**字面写法**）
      // → 变异成 `Theme.of(context).colorScheme.onSurface` 就**绕过去了**
      // （黑名单里没这个写法，实测它照样绿）。黑名单永远列不全，只有数数才拦得住。
      final colorLines = lines
          .sublist(start, end)
          .where(
            (l) => RegExp(r'(color|iconColor)\s*:').hasMatch(l),
          )
          .toList();
      expect(
        colorLines.length,
        2,
        reason: '★ 设置那一行应当恰好两处取色（图标的 `color:` + 传给件的 `iconColor:`），'
            '实测 $colorLines',
      );
      for (final l in colorLines) {
        expect(
          l,
          contains('fp(context).settings'),
          reason: '★ 每一处取色都必须是那一档中性灰，实测：$l',
        );
      }
      expect(
        block.contains('cardAccent'),
        isFalse,
        reason: '★ 设置那行不许还是主题红 —— 那等于没换（用户点名要换掉的颜色）',
      );
      expect(
        block.contains('onSurface'),
        isFalse,
        reason: '★ 也不许退回正文色（深色下那是白的，就是最初报的那个 bug）',
      );
      // AI 那行保持红（用户只说要换**设置**）。
      final aiStart = lines.indexWhere((l) => l.contains('homeSidebarAiKey'));
      expect(aiStart, greaterThan(0));
      var aiEnd = aiStart + 1;
      while (aiEnd < lines.length &&
          !lines[aiEnd].contains('HomeSidebarFooterRow(') &&
          !lines[aiEnd].contains('],')) {
        aiEnd++;
      }
      expect(
        lines.sublist(aiStart, aiEnd).join('\n'),
        contains('fp(context).cardAccent'),
        reason: 'AI 那行保持主题红（用户只点名换了设置）',
      );
    });

    // ⚠ **每种亮度各一棵独立的树**（两个 `testWidgets`，不是循环里 pump 两次）：
    // `HomeSidebar` 的 `_accent` 是 **State 字段**，只在「选中项变了」时才在
    // `didUpdateWidget` 里重算 —— 循环内换主题复用同一棵树时它**不重算**，
    // 第二轮会读到第一轮留下的旧值（实测：深色那轮读到浅色的 alpha 0.12，
    // 而正确值是 0.22）。这个坑与「pill 颜色不跟着主题走」是两回事，别混。
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets('★「设置」选中时高亮框也用那一档灰（$brightness）', (tester) async {
        // 用户 2026-10-11：「那设置的高亮框应该也要应用设置的颜色」。
        //
        // 真因：`_accentOfCurrent()` **没有 footer 分支** —— 底部那两行选中时一路落到
        // 最后那行兜底 `scheme.primary`，于是"设置图标已经是灰的、高亮胶囊还是主题红"。
        final accent = FeatureColors.forBrightness(brightness);
        final expected = accent.settings;
        await pumpSidebar(
          tester,
          stubEntries(),
          brightness: brightness,
          footerSelected: true,
          settingsSelected: true,
          settingsAccent: expected,
          aiAccent: accent.cardAccent,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeSidebarFooterRow(
                key: homeSidebarAiKey,
                leading: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: 'AI 助手',
                onTap: () {},
                accent: accent.cardAccent,
              ),
              HomeSidebarFooterRow(
                key: homeSidebarSettingsKey,
                leading: const Icon(Icons.settings_outlined, size: 18),
                label: '设置',
                selected: true,
                onTap: () {},
                accent: expected,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final where = '（$brightness）';
        final deco =
            tester
                    .widget<DecoratedBox>(
                      find.byKey(const Key('homeSidebarFlyingPill')),
                    )
                    .decoration
                as BoxDecoration;
        final ctx = tester.element(find.byKey(homeSidebarAiKey));

        // 高亮框的填充 = `AppColors.tint(accent, 0.12)` —— 期望值**用同一个函数算**
        // （别自己拼 `withValues`：深色档的 alpha 是 `darkTintAlpha(0.12)` = 0.22）。
        expect(deco.color, isNotNull, reason: '选中时高亮框要有填充$where');
        expect(
          deco.color,
          AppColors.tint(ctx, expected, 0.12),
          reason: '★ 高亮框必须用**设置那一档灰**算出来的底色，实测 ${deco.color}$where',
        );
        expect(
          deco.color,
          isNot(AppColors.tint(ctx, accent.cardAccent, 0.12)),
          reason: '★ 不许还是主题红算出来的那一份（那就等于没换）$where',
        );
        expect(deco.border, isNotNull, reason: '选中时高亮框要有描边$where');
      });
    }

    test('★ 装配守卫：`home_screen` 真把灰接到了**高亮强调色**上', () {
      // ⚠ 与上一轮同样的教训：widget 用例自己传 `settingsAccent`，**测不到接线**。
      // 判据必须看源码：那两行与 `HomeSidebar` 都要拿到对应那一档色。
      final src = File(
        'lib/features/home/presentation/home_screen.dart',
      ).readAsStringSync();
      final lines = src.split('\n');

      // ① 底部两行各自传 `accent:`（行内胶囊）。
      for (final keyName in ['homeSidebarAiKey', 'homeSidebarSettingsKey']) {
        final start = lines.indexWhere((l) => l.contains(keyName));
        expect(start, greaterThan(0), reason: '$keyName 应当在 home_screen 里');
        var end = start + 1;
        while (end < lines.length &&
            !lines[end].contains('HomeSidebarFooterRow(') &&
            !lines[end].contains('],')) {
          end++;
        }
        final blockLines = lines.sublist(start, end);
        final want = keyName == 'homeSidebarAiKey'
            ? 'fp(context).cardAccent'
            : 'fp(context).settings';
        final accentLines = blockLines
            .where((l) => RegExp(r'accent\s*:').hasMatch(l))
            .toList();
        expect(
          accentLines.length,
          1,
          reason: '★ $keyName 应当恰好一处 `accent:`，实测 $accentLines',
        );
        expect(
          accentLines.first,
          contains(want),
          reason: '★ $keyName 的胶囊色必须是 $want，实测 ${accentLines.first}',
        );
      }

      // ② 传给 `HomeSidebar` 的飞行胶囊那两个入参。
      expect(src, contains('settingsAccent: fp(context).settings'));
      expect(src, contains('aiAccent: fp(context).cardAccent'));
      // 不许退回主题红/主题色（那正是"高亮框还是红的"）。
      expect(
        src.contains('settingsAccent: fp(context).cardAccent'),
        isFalse,
        reason: '★ 设置的高亮色不许是主题红',
      );
    });

    testWidgets('收起态：只剩图标 + 胶囊，文本全不画（2026-10-09 十一轮口径）', (tester) async {
      await pumpSidebar(
        tester,
        stubEntries(),
        selectedTitle: '课程',
        collapsed: true,
        onOverview: () {},
        onToggleCollapsed: () {},
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HomeSidebarFooterRow(
              key: homeSidebarAiKey,
              leading: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: 'AI 助手',
              onTap: () {},
            ),
          ],
        ),
      );

      // 宽度 = 收起档
      expect(
        tester.getSize(find.byKey(const Key('homeSidebar'))).width,
        HomeSidebar.collapsedWidth,
      );
      // 图标 / 行 / 底部固定区**照旧都在**（这是本轮的关键变化）
      // 展开入口同样在标题栏（侧栏里不再画），见上面的说明。
      expect(find.byKey(homeSidebarToggleKey), findsNothing);
      expect(find.byIcon(Icons.abc), findsWidgets, reason: '每行的图标要照画');
      expect(find.byKey(const Key('homeSidebarOverview')), findsOneWidget);
      expect(find.byKey(const Key('homeSidebarItem-课程')), findsOneWidget);
      expect(find.byKey(homeSidebarAiKey), findsOneWidget, reason: '底部固定区照旧');
      // 文本全不画
      expect(find.text('课程'), findsNothing);
      expect(find.text(homeSidebarOverviewTitle), findsNothing);
      expect(find.text('教务系统'), findsNothing, reason: '分组标题改成一条分隔线');
      expect(find.text('AI 助手'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('收起态下选中胶囊照旧（圆角 / 底色都在，只是窄）', (tester) async {
      await pumpSidebar(
        tester,
        stubEntries(),
        selectedTitle: '课程',
        collapsed: true,
        onToggleCollapsed: () {},
      );
      final decoration = tester
          .widget<DecoratedBox>(find.byKey(const Key('homeSidebarFlyingPill')))
          .decoration as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(HomeSidebar.pillRadius));
      expect(decoration.color?.a ?? 0, greaterThan(0.05), reason: '高亮照旧');
      expect(
        tester.getSize(find.byKey(const Key('homeSidebarItem-课程'))).height,
        HomeSidebar.rowHeight,
      );
    });

    // 用户 2026-10-09 十八轮：「我希望卡片模式的侧边栏收起后仍然是卡片」。
    //
    // 实现侧的重点不在 `HomeSidebar`（它本来就支持 card+collapsed 同时为真），
    // 而在**调用方** `home_screen.dart`：从前传的是 `card: sidebarCard && !collapsed`
    // （收起 = 不算卡片），留下的 `a` 也跟着 `!collapsed` 一起没了 ——
    // 所以这条守卫既测渲染、也钉住那个装配（见上面那组源码守卫）。
    testWidgets('★ 收起 + 卡片：窄轨仍画圆角 / 描边，且左边留 a', (tester) async {
      await pumpSidebar(
        tester,
        stubEntries(),
        collapsed: true,
        card: true,
        radius: 8,
        // ⚠ 阴影现在是**可选**的（2026-10-10 三十六轮，默认关）—— 要验"收起也是卡片、
        // 阴影照样在"就得显式把它打开；不传只说明默认口径是关的（那是另一条用例）。
        cardShadow: true,
        onToggleCollapsed: () {},
      );
      final decoration = tester
          .widget<Container>(find.byKey(cardFrameContainerKey))
          .decoration! as BoxDecoration;
      expect(
        decoration.borderRadius,
        BorderRadius.circular(8),
        reason: '收起后窄轨仍按设置里的圆角画',
      );
      expect(decoration.border, isNotNull, reason: '十八轮：收起也是卡片，描边要在');
      expect(
        decoration.boxShadow,
        isNotNull,
        reason: '十八轮：收起也是卡片；开了阴影时窄轨也要有',
      );
      expect(
        tester.getSize(find.byKey(const Key('homeSidebar'))).width,
        HomeSidebar.collapsedWidth,
        reason: '仍要是那条窄轨（卡片化不改宽度契约）',
      );
    });

    testWidgets('未给 onToggleCollapsed 时不画那枚按钮（旧调用点零改动）', (tester) async {
      await pumpSidebar(tester, stubEntries());
      expect(find.byKey(homeSidebarToggleKey), findsNothing);
    });
    // 用户 2026-10-09 十二轮：「展开收起侧边栏要有动画」。
    testWidgets('★ 收起时框**逐帧贴合**（不补间、不"先留在原地再飞"）', (tester) async {
      // 用户 2026-10-11：「展开收起侧边栏时，高亮框会先留在原位置，然后再触发动画
      // 移动到正确位置，但是我希望没有此过程，高亮框与对应按钮同步移动变形」。
      //
      // 真因：收起 / 展开时**行自己**被 `AnimatedContainer` 逐帧推着走，
      // 而"量到稳定"那条循环每帧都调 `_retarget()`（默认 `animate: true`）
      // → 框变成**追一个正在移动的目标**，读起来就是"先留在原地、再飞过去"。
      // 修法 = 那条循环改 `animate: false`（贴合：起点=终点）。
      //
      // ⚠ 前提：列表得**真的能滚**（条目太少时行的位置压根不动，这条会白跑）。
      final many = [
        for (var i = 0; i < 60; i++)
          entry('条目$i', HomeServiceGroup.info, accent: const Color(0xFF536DFE)),
      ];
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> pumpCollapsed(bool collapsed) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: appLightTheme,
            home: Scaffold(
              body: Row(
                children: [
                  HomeSidebar(
                    entries: many,
                    selectedTitle: '条目20',
                    collapsed: collapsed,
                    onSelect: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );
      }

      await pumpCollapsed(false);
      await tester.pumpAndSettle();

      /// 那一刻框画在哪（没画 = null）。
      double? lagNow() {
        final pill = find.byKey(const Key('homeSidebarFlyingPill'));
        if (pill.evaluate().isEmpty) return null;
        return tester.getRect(pill).top -
            tester.getRect(find.byKey(const Key('homeSidebarItem-条目20'))).top -
            HomeSidebar.pillVerticalInset;
      }

      // ⚠ **过渡头一帧框是"不画"的**（2026-10-10 二轮 · `_geometrySettling`）：
      // 那一帧 `_pillVertical` 还是上一帧量到的旧几何，画出来就是"错位一帧、
      // 下一帧弹回"——用户读到的正是「闪动一下」。所以判据是：
      // **要么不画，要么画得就贴合**（不许"画着、但错位"）。
      void expectNeverWrong(String phase) {
        final lag = lagNow();
        if (lag == null) return; // 头一帧不画 = 允许
        expect(
          lag.abs(),
          lessThan(1.0),
          reason: '★ $phase：框画出来就必须贴合（实测落后 $lag）—— '
              '"画着但错位、下一帧弹回"就是"闪动一下"',
        );
      }

      // **收起**：整个补间期间"要么不画、要么贴合"。
      await pumpCollapsed(true);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expectNeverWrong('收起第 $i 帧');
        // ⚠ 不画那几帧**行自己的选中胶囊必须还在**（那是行内画的、与几何补间无关）——
        // 否则观感就是"高亮整个消失"，比闪一下更糟。
        final rowPill = tester
            .widgetList<Container>(
              find.ancestor(
                of: find.byKey(const Key('homeSidebarItem-条目20')),
                matching: find.byType(Container),
              ),
            )
            .where((c) => c.decoration is BoxDecoration)
            .map((c) => c.decoration! as BoxDecoration)
            .where((d) => d.color != null);
        expect(
          rowPill,
          isNotEmpty,
          reason: '★ 收起第 $i 帧：飞行框可以不画，但行内的高亮胶囊要在（否则"高亮没了"）',
        );
      }
      await tester.pumpAndSettle();
      expect(lagNow(), isNotNull, reason: '收完之后框要画出来');
      expect(lagNow()!.abs(), lessThan(0.5), reason: '收起终态也要贴合');

      // **展开**：同上。
      // ⚠ 旧版曾给"首帧 48px"开豁免（那时是"画在旧位置、下一帧弹回"）；
      // 现在是**不画**那一帧，所以不必再豁免 —— 判据反而更严了。
      await pumpCollapsed(false);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expectNeverWrong('展开第 $i 帧');
      }
      await tester.pumpAndSettle();
      expect(lagNow(), isNotNull, reason: '展开之后框要画出来');
      expect(lagNow()!.abs(), lessThan(0.5), reason: '展开终态也要贴合');
    });

    testWidgets('★ 展开 / 收起之后，框必须落在选中行上（不许恒错一截）', (tester) async {
      // 用户 2026-10-10 三十九轮：「侧边栏展开时，会导致高亮框位置错乱」。
      //
      // 真因：侧栏自身那条 `AnimatedContainer` 的**宽度是补间的**，而**行的纵向位置
      // 会随它一路变** —— 可原来只在 `didUpdateWidget` 那一帧的帧末量**一次**，
      // 量到的是**收起态**的值；之后宽度继续补间、行继续挪，却再没有人重量
      // → 框**永久停在错的位置**，一直错到下一次交互。
      // 实测（60 条把列表撑到可滚，收起 → 展开）：行 860 → 792，框停在 860
      // —— **恒错 64px**。
      //
      // ⚠ 用例前提：列表得**真的能滚**（条目太少时行的位置压根不动，这条会白跑）。
      final many = [
        for (var i = 0; i < 60; i++)
          entry('条目$i', HomeServiceGroup.info, accent: const Color(0xFF536DFE)),
      ];
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> pumpCollapsed(bool collapsed) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: appLightTheme,
            home: Scaffold(
              body: Row(
                children: [
                  HomeSidebar(
                    entries: many,
                    selectedTitle: '条目20',
                    collapsed: collapsed,
                    onSelect: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );
      }

      // 两个方向都要收敛（展开是用户报的那一个）。
      for (final collapsed in [true, false, true]) {
        await pumpCollapsed(collapsed);
        await tester.pumpAndSettle();
        final lag =
            tester.getRect(find.byKey(const Key('homeSidebarFlyingPill'))).top -
            tester
                .getRect(find.byKey(const Key('homeSidebarItem-条目20')))
                .top -
            HomeSidebar.pillVerticalInset;
        expect(
          lag,
          closeTo(0, 0.5),
          reason: '★ 切到 collapsed=$collapsed 并等补间跑完之后，框必须正好在选中行上'
              '（实测落后 $lag）—— 恒错一截就是这个 bug',
        );
      }
    });

    testWidgets('★ 收起 / 展开是补间的：中途宽度要在两端之间', (tester) async {
      await pumpSidebar(
        tester,
        stubEntries(),
        collapsed: false,
        onToggleCollapsed: () {},
      );
      double widthNow() =>
          tester.getSize(find.byKey(const Key('homeSidebar'))).width;

      expect(widthNow(), homeSidebarWidth, reason: '起始 = 展开宽');

      // 换成收起态（模拟父级 setState 后重建）。
      await pumpSidebar(
        tester,
        stubEntries(),
        collapsed: true,
        onToggleCollapsed: () {},
      );
      // 补间**起点**：第一帧还应该是展开宽（说明确实在动，而不是瞬变）
      expect(
        widthNow(),
        homeSidebarWidth,
        reason: '第一帧不该已经跳到终点 —— 那就是"没有动画"',
      );
      // 走到一半
      await tester.pump(HomeSidebar.collapseDuration ~/ 2);
      final mid = widthNow();
      expect(
        mid,
        lessThan(homeSidebarWidth),
        reason: '中途必须已经窄于展开宽',
      );
      expect(
        mid,
        greaterThan(HomeSidebar.collapsedWidth),
        reason: '中途必须还没到收起宽（瞬变会直接等于终点）',
      );
      // 走完
      await tester.pump(HomeSidebar.collapseDuration);
      expect(widthNow(), HomeSidebar.collapsedWidth);

      // 再展开：同样要经过中间态
      await pumpSidebar(
        tester,
        stubEntries(),
        collapsed: false,
        onToggleCollapsed: () {},
      );
      await tester.pump(HomeSidebar.collapseDuration ~/ 2);
      final back = widthNow();
      expect(back, greaterThan(HomeSidebar.collapsedWidth));
      expect(back, lessThan(homeSidebarWidth));
      await tester.pump(HomeSidebar.collapseDuration);
      expect(widthNow(), homeSidebarWidth);
      expect(tester.takeException(), isNull);
    });
  });

  // 用户 2026-10-09 十三轮：「我希望侧边栏滚动不显示滚动条」。
  testWidgets('滚动区不套 Scrollbar（滚轮照旧可用）', (tester) async {
    // 造一份足够长的目录（5 条不够撑出滚动区间，`maxScrollExtent` 会是 0）。
    final many = [
      for (var i = 0; i < 12; i++)
        entry('课程$i', HomeServiceGroup.values[i % HomeServiceGroup.values.length]),
    ];
    await pumpSidebar(
      tester,
      many,
      onOverview: () {},
      onSelect: (_) {},
      // 视口压矮一点，保证一定滚得动。
      size: const Size(1200, 500),
    );

    // 桌面端默认 `MaterialScrollBehavior` 会替滚动区套一层 `Scrollbar` ——
    // 侧栏里必须一个都没有。
    expect(
      find.byType(Scrollbar),
      findsNothing,
      reason: '侧栏滚动区不许套 Scrollbar（十三轮口径）',
    );
    final list = find.byType(Scrollable).first;
    expect(
      tester.state<ScrollableState>(list).position.maxScrollExtent,
      greaterThan(0),
      reason: '这个用例的前提是内容可滚（否则下面那条断言恒真）',
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -60));
    await tester.pump();
    expect(
      tester.state<ScrollableState>(list).position.pixels,
      greaterThan(0),
      reason: '不画滚动条不能把滚动本身一起关掉',
    );
    expect(tester.takeException(), isNull);
  });

  group('源码守卫：主页装配（桌面端）', () {
    test('侧栏底部固定区 = AI 助手 + 设置；「我的」已不在侧栏', () {
      final src = File(
        'lib/features/home/presentation/home_screen.dart',
      ).readAsStringSync();
      expect(src, contains('homeSidebarAiKey'));
      expect(src, contains('homeSidebarSettingsKey'));

      // ★ 2026-10-11 用户两条口径：
      //   ① 「把 ai 功能从顶部移动到底部固定区」；
      //   ② 「把"我的"移入设置页顶部置顶卡片」。
      expect(
        src.contains('AccountAvatar(radius: 15)'),
        isFalse,
        reason: '★ 侧栏底部不再有头像行（「我的」搬进设置页置顶卡了）',
      );
      expect(
        src.contains('homeSidebarProfileKey'),
        isFalse,
        reason: '★ 那个 Key 连同那行一起删了（见 home_sidebar.dart 的 HomeSidebarFooter）',
      );
      // AI 那一行要在底部固定区里（不是顶部）—— 顶部的行用 `homeSidebarItem-*` 这种
      // 目录行 Key，`homeSidebarAiKey` 只可能来自底部那段 `footer:`。
      expect(src, contains("label: 'AI 助手'"), reason: 'AI 助手行的文案');

      // 2026-10-09：首页顶栏整条撤了（品牌与三键都归全局窗口标题栏）——
      // 宫格视图的设置 / 头像改为经「标题栏动作插槽」发布，侧栏视图下**不发布**
      // （那两个入口就在侧栏底部固定区，再挂一遍就重复了）。
      expect(
        src.contains('_buildTopBar'),
        isFalse,
        reason: '首页不再有自己的顶栏（品牌并入 WindowTitleBar）',
      );
      expect(src, contains('_queueTitleBarActions'));
      expect(
        src,
        contains('!useSidebar && (ModalRoute.of(context)?.isCurrent ?? true)'),
        reason: '侧栏视图 / 二级页盖上来时都不往标题栏里塞设置与头像',
      );
    });

    test('★「我的」的置顶卡在设置页里，且点击经跳转缝进「我的」页', () {
      final settings = File(
        'lib/features/settings/presentation/settings_screen.dart',
      ).readAsStringSync();
      final card = File(
        'lib/features/settings/presentation/widgets/settings_cards_display.dart',
      ).readAsStringSync();

      // 置顶卡：在设置页列表**第一项**（在 `visible` 那个循环**之前**）。
      expect(settings, contains('SettingsPinnedAccountCard'));
      final cardAt = settings.indexOf('SettingsPinnedAccountCard');
      final loopAt = settings.indexOf('for (var i = 0; i < visible.length; i++)');
      expect(loopAt, greaterThan(0));
      expect(
        cardAt,
        lessThan(loopAt),
        reason: '★ 置顶卡必须在分节循环**之前**（它不属于任何一节，按节过滤时也要在）',
      );

      // 点击经跳转缝（settings 不直接 import student_info 那页）。
      expect(settings, contains('kServiceStudentInfo'));
      expect(settings, contains('serviceScreenBuilder('));
      expect(
        settings.contains('student_info/presentation/student_info_screen.dart'),
        isFalse,
        reason: '★ 页面一律经跳转缝取，不许直接 import 别家页面',
      );

      // 卡里那个可点的行与头像。
      expect(card, contains("Key('settingsOpenProfile')"));
      expect(card, contains('AccountAvatar(radius: 15)'));
    });

    // 卡片形态的装配守卫（用户 2026-10-09 二轮）。判定本身是纯逻辑
    // （`HomeCardStyle` 三件，守卫在 `test/home_layout_test.dart`），
    // 这里只钉「主页真的按判定去装配了」——侧栏 / 内容区各自的用法都在 `home_screen.dart`。
    test('卡片形态：两块各自可开，缝由 AnimatedPadding 留', () {
      final src = File(
        'lib/features/home/presentation/home_screen.dart',
      ).readAsStringSync();
      expect(src, contains("import 'package:smarter_jxufe/design/card_frame.dart'"));
      expect(
        src,
        contains('cardStyle.sidebarIsCard'),
        reason: '侧栏那一块由 HomeCardStyle.sidebarIsCard 决定',
      );
      expect(
        src,
        allOf(contains('HomeSidebar('), contains('card: sidebarCard')),
        reason: '侧栏卡片形态必须经 HomeSidebar.card 传入（别在页面里再包一层）',
      );
      expect(
        src,
        allOf(contains('cardGapMetricsOf('), contains('gap.edge')),
        reason: '间距口径走 domain 的 cardGapMetricsOf（卡片之间 = 距窗口 = a，十七轮起同值）',
      );
      // ⚠ 2026-10-11 起间距账搬进了 `_sidebarLayout`（要按方向选边），
      // 所以判据从"某一行字面量"改成"**每条边都按 sidebarCard 决定**"——
      // 比原来那条字面量判据更结实（它只看左边，漏了右/下）。
      // ⚠ `top` **不在这条循环里**：它除了 `sidebarCard` 还要看方向
      // （只有"横置 + 贴顶"时才留，见下面那条），恒等式的断言会误报。
      for (final edge in ['left', 'right', 'bottom']) {
        expect(
          src,
          contains('$edge: sidebarCard ? gap.edge : 0'),
          reason: '侧栏的 `$edge` 边：只要是卡片就留 a（**收起也留**，十八轮口径）——'
              '不是卡片却仍缩边就是用户 2026-10-09 七轮要取消的那种「整体边距」',
        );
      }
      expect(
        src,
        contains('top: sidebarCard && horizontal && !side.isTrailing ? gap.edge : 0,'),
        reason: '侧栏的 `top` 边：横置 + 贴顶时才留（贴底时那条边是"与内容卡之间的缝"，'
            '由中间那个间隔件负责）',
      );
      expect(
        src,
        contains('card: sidebarCard,'),
        reason: '十八轮：侧栏卡片形态**不再随收没收起变**'
            '（用户：「我希望卡片模式的侧边栏收起后仍然是卡片」）',
      );
      expect(
        src.split('\n').where((l) => !l.trimLeft().startsWith('//')).any(
              (l) => l.contains('card: sidebarCard && !collapsed'),
            ),
        isFalse,
        reason: '旧写法（收起就不算卡片）不许复活',
      );
      expect(
        src,
        contains('sidebarCard && contentCard ? gap.between : 1'),
        reason: '两块之间：只要**两侧都是卡片**就留那道缝（= a，**收起也留**，'
            '十九轮口径）；否则才是那 1px 的空隙',
      );
      expect(
        src,
        allOf(contains('width: horizontal ? null : size'), contains('height: horizontal ? size : null')),
        reason: '★ 那道缝也要方向化（2026-10-11）：竖置占宽、横置占高 —— '
            '只留 width 的话横置下两块会贴在一起',
      );
      expect(
        src.split('\n').where((l) => !l.trimLeft().startsWith('//')).any(
              (l) => l.contains('sidebarCard && contentCard && !collapsed'),
            ),
        isFalse,
        reason: '旧写法（收起就不留块间缝）不许复活 —— 用户十九轮：'
            '「我希望收起之后与右侧卡片的间距不要变」',
      );
      // 2026-10-09 十三轮（用户：「侧边栏不要有边框线」）：那道 1px 分割线撤掉，
      // 只留空隙。**别再让它回来**——判据要跳过注释行（这条守卫自己的注释里就写着
      // `VerticalDivider` 这个名字，直接 `contains` 会自证自话）。
      expect(
        src
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('//'))
            .any((l) => l.contains('VerticalDivider')),
        isFalse,
        reason: '侧栏与内容之间不再画分割线（十三轮口径）',
      );
      expect(
        src,
        allOf(
          // ⚠ 只断言「这一行在」—— 别把换行也写进断言：本仓源码是 **CRLF**，
          // `'…(\n            left:'` 这类永远匹配不上（实测踩过）。
          // 侧栏那层（2026-10-11 方向化之后）：
          // - `left` / `right` 恒留（交叉轴两侧都要）；
          // - `bottom` 恒留（竖置贴窗口底边；横置贴底时也是贴窗口底边）；
          // - `top` **只在横置且贴顶时**留 —— 贴底时上面那条边是"与内容卡之间的缝"，
          //   由中间那个间隔件负责，再留一条 a 就多出来了。
          // ⚠ `allOf` 最多 7 个参数，所以拆成两条 expect。
          contains('left: sidebarCard ? gap.edge : 0,'),
          contains('right: sidebarCard ? gap.edge : 0,'),
          contains('bottom: sidebarCard ? gap.edge : 0,'),
          contains(
            'top: sidebarCard && horizontal && !side.isTrailing ? gap.edge : 0,',
          ),
        ),
        reason: '侧栏那层：交叉轴两侧 + 贴窗口那条边都按 sidebarCard 给',
      );
      expect(
        src,
        allOf(
          // 内容区那层（2026-10-11 补全 —— 用户报「内容卡片距离窗口左界怎么完全没有边距，
          // 要应用设置里的」）：竖置 = 右 + 下（改造前逐值）；横置 = **左右恒留** +
          // 按侧栏在哪一边补 下/上（顶边贴标题栏恒 0）。
          contains('right: contentCard ? gap.edge : 0,'),
          contains('left: horizontal ? (contentCard ? gap.edge : 0) : 0,'),
          contains(
            'top: horizontal && !side.isTrailing ? (contentCard ? gap.edge : 0) : 0,',
          ),
        ),
        reason: '★ 内容区那层按方向给全 —— 横置时**左右两条边都要留**，'
            '漏掉就是用户报的"内容卡片距离窗口左界没有边距"',
      );
      expect(
        src,
        allOf(
          contains('CardFrameBackdrop('),
          contains('visible: sidebarCard || contentCard,'),
        ),
        reason: '卡片背后露出来的背景 = 标题栏色（用户 2026-10-09 八轮）',
      );
      // 二十一轮（用户：「点击切换页面，会导致整个右侧内容卡片出现位置的水平闪动」）：
      // **卡片层必须在 `AnimatedSwitcher` 外面**。原来 `CardFrame` 在 switcher 的 child
      // 里面 → 换页时整张卡片跟着 `SlideTransition` 横移、还被 `Stack` 的边界裁掉一截
      // （被裁那侧的描边整段消失 —— 那正是二十轮「圆角处框线断开」的真因）。
      expect(
        src,
        contains('child: _paneSwitcher('),
        reason: '右栏的层级必须是 Padding → CardFrame → _paneSwitcher（框在外、内容在内）',
      );
      expect(
        src.split('\n').where((l) => !l.trimLeft().startsWith('//')).any(
              (l) => l.contains('_paneCard('),
            ),
        isFalse,
        reason: '旧的 `_paneCard`（把 CardFrame 包在 AnimatedSwitcher 里）不许复活',
      );
    });
  });
}