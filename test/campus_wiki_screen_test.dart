// 江财校园百科 · 页面级守卫（目录 / 检索 / 正文 / 页脚出处）。
//
// 资产走**真实文件**（目录与正文都用 `dart:io` 读进内存，再覆盖 provider）——
// 这样既测到真内容，又不依赖 `rootBundle` 的测试装包行为。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/campus_wiki/data/campus_wiki_repository.dart';
import 'package:smarter_jxufe/features/campus_wiki/domain/campus_wiki_page.dart';
import 'package:smarter_jxufe/features/campus_wiki/presentation/campus_wiki_screen.dart';

CampusWikiCatalog _loadCatalog() => CampusWikiCatalog.fromJson(
  jsonDecode(
    File(kCampusWikiCatalogAsset).readAsStringSync(),
  ) as Map<String, dynamic>,
);

Map<String, String> _loadBodies(CampusWikiCatalog catalog) => {
  for (final p in catalog.pagesWithContent)
    p.id: File(kCampusWikiAssetRoot + p.contentAsset).readAsStringSync(),
};

Future<void> _pumpScreen(
  WidgetTester tester,
  CampusWikiCatalog catalog, {
  Future<CampusWikiCatalog> Function()? catalogLoader,
  Map<String, String> Function()? bodiesLoader,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        campusWikiCatalogProvider.overrideWith(
          (ref) => catalogLoader?.call() ?? Future.value(catalog),
        ),
        campusWikiBodiesProvider.overrideWith(
          (ref) async => bodiesLoader?.call() ?? _loadBodies(catalog),
        ),
      ],
      child: MaterialApp(theme: appLightTheme, home: const CampusWikiScreen()),
    ),
  );
  // 目录是异步 provider：给若干帧让它落地（不用 pumpAndSettle —— 目录里有
  // Image.asset 的兄弟页，滚动容器会让 settle 一直等下去）。
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 60));
}

void main() {
  final catalog = _loadCatalog();

  testWidgets('目录首载期间搜索框与筛选操作先显示', (tester) async {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final pending = Completer<CampusWikiCatalog>();

    await _pumpScreen(tester, catalog, catalogLoader: () => pending.future);

    expect(find.byKey(const Key('wikiSearchField')), findsOneWidget);
    expect(find.text('江财校园百科'), findsWidgets);
    await tester.enterText(find.byKey(const Key('wikiSearchField')), '新生');
    await tester.pump();
    expect(find.text('只搜标题'), findsOneWidget);
    expect(find.text('搜正文'), findsOneWidget);

    pending.complete(catalog);
  });

  testWidgets('窄屏慢加载时连续输入不会切走搜索框', (tester) async {
    tester.view.physicalSize = const Size(375, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pending = Completer<CampusWikiCatalog>();
    await _pumpScreen(tester, catalog, catalogLoader: () => pending.future);

    final search = find.byKey(const Key('wikiSearchField'));
    await tester.enterText(search, '新');
    await tester.pump();
    expect(search, findsOneWidget);
    await tester.enterText(search, '没有对应条目的新查询词');
    await tester.pump();
    expect(search, findsOneWidget);
    expect(find.text('只搜标题'), findsOneWidget);
    pending.complete(catalog);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(search, findsOneWidget);
    expect(find.textContaining('没有匹配'), findsOneWidget);
    await tester.enterText(search, '新生');
    await tester.pump();
    expect(search, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('刷新百科目录时保留原目录并使用当前搜索词', (tester) async {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final pendingRefresh = Completer<CampusWikiCatalog>();
    var calls = 0;

    await _pumpScreen(
      tester,
      catalog,
      catalogLoader: () => ++calls == 1
          ? Future.value(catalog)
          : pendingRefresh.future,
    );
    final firstArea = catalog.root.children.first.title;
    expect(find.text(firstArea), findsOneWidget);

    await tester.tap(find.byTooltip('刷新百科内容'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    expect(calls, 2);
    expect(find.text(firstArea), findsOneWidget);
    expect(find.text('正在更新…'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('wikiSearchField')), '没有对应条目的新查询词');
    await tester.pump();
    expect(find.textContaining('没有匹配'), findsOneWidget);

    pendingRefresh.complete(catalog);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.textContaining('没有匹配'), findsOneWidget);
  });

  testWidgets('列出目录：根节点 + 7 大节都在', (tester) async {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpScreen(tester, catalog);

    expect(find.byKey(const Key('wikiSearchField')), findsOneWidget);
    expect(find.text('江财校园百科'), findsWidgets);
    for (final area in catalog.root.children) {
      expect(
        find.text(area.title),
        findsWidgets,
        reason: '目录里应列出「${area.title}」',
      );
    }
  });

  testWidgets('检索到正文命中（标题搜不到的词，正文里搜得到）', (tester) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpScreen(tester, catalog);

    // 「瓦罐汤」在目录标题里不存在，只在「吃在江财」的正文里。
    await tester.enterText(find.byKey(const Key('wikiSearchField')), '瓦罐汤');
    await tester.pump();
    expect(find.textContaining('没有匹配'), findsOneWidget, reason: '只搜标题时搜不到');

    // 切到「搜正文」→ 应命中「吃在江财」并给出片段。
    await tester.tap(find.text('搜正文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('正文命中'), findsOneWidget);
    expect(find.text('吃在江财'), findsWidgets);
  });

  testWidgets('正文缺页时提醒结果不完整，不把未读取当作无命中', (tester) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpScreen(
      tester,
      catalog,
      bodiesLoader: () => _loadBodies(catalog)..remove(catalog.pagesWithContent.first.id),
    );
    await tester.enterText(find.byKey(const Key('wikiSearchField')), '这个词肯定不存在zzz');
    await tester.pump();
    await tester.tap(find.text('搜正文'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.text('有 1 页正文未能读取，搜索结果可能不完整。'), findsOneWidget);
    expect(find.text('已读取的正文中没有找到匹配'), findsOneWidget);
    expect(find.textContaining('没有匹配「'), findsNothing);
  });

  testWidgets('点目录进入正文，并显示页脚出处与抓取日期', (tester) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpScreen(tester, catalog);

    // 「选课指南」是纯目录页（无正文）；换成有正文且**不含图片**的一页：
    // 搜到它再点，避免 Image.asset 在测试里产生噪声。
    await tester.enterText(find.byKey(const Key('wikiSearchField')), '智慧团建');
    await tester.pump();
    await tester.tap(find.text('智慧团建').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    // 正文块渲染出来了（该页有正文，不是「只有子页目录」那句提示）
    expect(find.textContaining('只有子页目录'), findsNothing);
    // 页脚在正文末尾：滚动到最底下再断言一次，避免「文本存在但不在视口」的误判。
    await tester.dragUntilVisible(
      find.textContaining('腾讯文档《江财校园百科》'),
      find.byType(ListView).last,
      const Offset(0, -220),
    );
    await tester.pump();
    expect(find.textContaining(catalog.source.capturedAt), findsWidgets);
  });

  testWidgets('没有正文的页给出「只有子页目录」的说明，而不是空白', (tester) async {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 目录里「无正文」有两种：纯目录页（有子页）与空叶子。这里抽一个**空叶子**
    // （如「常用电话」，原文档里只有一张表，没写成正文），它的文案与纯目录页共用。
    final empty = catalog.allPages
        .where((p) => !p.hasContent && p.children.isEmpty)
        .toList();
    expect(empty, isNotEmpty, reason: '目录里应存在无正文的页（实测「常用电话」等）');

    await _pumpScreen(tester, catalog);
    await tester.enterText(
      find.byKey(const Key('wikiSearchField')),
      empty.first.title,
    );
    await tester.pump();
    await tester.tap(find.text(empty.first.title).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.textContaining('只有子页目录'), findsOneWidget);
  });

  testWidgets('空态文案说清「没找到」，并给下一步提示', (tester) async {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpScreen(tester, catalog);
    await tester.enterText(
      find.byKey(const Key('wikiSearchField')),
      '这个词肯定不存在zzz',
    );
    await tester.pump();
    expect(find.textContaining('没有匹配'), findsOneWidget);
    expect(find.textContaining('试试'), findsOneWidget);
  });
}
