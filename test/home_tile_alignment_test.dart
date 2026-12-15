import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_capabilities.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';
import 'package:smarter_jxufe/features/home/presentation/home_service_catalog.dart';

Future<Set<String>> _discoverableCommands() async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli(['help', '--json'], out: out, err: err);
  expect(code, 0, reason: err.toString());
  final data = (jsonDecode(out.toString()) as Map)['data'] as Map;
  return {for (final command in data['commands'] as List) command['name'] as String};
}

/// 首页服务目录守卫。
///
/// **历史**：条目原先写在 `home_screen.dart` 的私有 `_items(context)` 里，强调色存在
/// 顶层 `const _tileColors`，两者按**索引**对齐 —— 本文件当时守的就是「条目数 == 色数」。
/// 2026-09-15 起（用户裁定第 1 条：主页要能切「左侧导航栏视图」）宫格与侧栏共用
/// `home_service_catalog.dart`，**强调色随条目定义**（`HomeServiceEntry.accent`），
/// 索引对齐这条约定作废（侧栏按分组重排，索引本来就会变）。
/// 现在守的是：目录完整性、标题唯一、分组覆盖、以及「别再退回索引取色」。
void main() {
  final entries = homeServiceEntries(push: (_) {});
  final titles = entries.map((e) => e.title).toList();

  test('CLI 能力清单对每一个首页目录入口明确登记覆盖状态', () {
    final home = cliFeatureCoverage.where((f) => f.surface == 'home-catalog');
    expect(home.map((f) => f.title), unorderedEquals(titles));
    final ids = cliFeatureCoverage.map((f) => f.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    for (final feature in home) {
      expect(
        feature.commands,
        isNotEmpty,
        reason: '${feature.title} 有 GUI 首页入口，但没有对应 CLI 命令；不得用空台账宣称已覆盖',
      );
    }
  });

  test('嵌入网页能力说明与 snapshot 的显式值读取协议一致', () {
    final ehall = cliFeatureCoverage.firstWhere((feature) => feature.id == 'ehall');
    final chaoxing = cliFeatureCoverage.firstWhere(
      (feature) => feature.id == 'chaoxing',
    );

    for (final feature in [ehall, chaoxing]) {
      expect(feature.note, contains('includeValues:true'));
      expect(feature.note, contains('默认'));
    }
    expect(ehall.note, contains('密码、文件'));
    expect(ehall.note, contains('navigationTruncated'));
    expect(ehall.note, contains('可见链接、按钮和菜单项的 navigation 标签'));
    expect(chaoxing.note, contains('浏览器可访问的同源嵌入页'));
    expect(chaoxing.note, contains('跳过跨源、不透明及可识别的登录文档'));
  });

  test('能力台账引用的命令都已注册，覆盖状态均明确', () async {
    final commandNames = await _discoverableCommands();
    const statuses = {'supported', 'partial', 'gui-only', 'missing'};

    for (final feature in cliFeatureCoverage) {
      expect(statuses, contains(feature.status), reason: feature.id);
      expect(
        feature.status,
        isNot('missing'),
        reason: '${feature.id} 有 GUI 能力域，但 CLI 尚无覆盖；不得静默留缺口',
      );
      if (feature.status == 'partial' || feature.status == 'gui-only') {
        expect(
          feature.note.trim(),
          isNotEmpty,
          reason: '${feature.id} 必须说明未覆盖或仅 GUI 的具体范围',
        );
      }
      expect(
        commandNames,
        containsAll(feature.commands),
        reason: feature.id,
      );
    }
  });

  test('「我的」页面可见能力均有 CLI 覆盖', () {
    final student = cliFeatureCoverage.firstWhere((feature) => feature.id == 'student');
    expect(student.status, 'supported');
    expect(student.commands, containsAll([
      'student', 'avatar', 'accounts', 'login', 'auth-qr', 'logout',
    ]));
    expect(student.note, contains('--profile-cards'));
    expect(student.note, contains('--with-data-center'));
  });

  test('每个已注册 CLI 业务命令都归属到 GUI 能力台账', () async {
    final commandNames = await _discoverableCommands();
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(['capabilities', '--json'], out: out, err: err);
    expect(code, 0, reason: err.toString());
    final data = (jsonDecode(out.toString()) as Map)['data'] as Map;
    expect(
      (data['commands'] as List).map((command) => command['name']),
      unorderedEquals(commandNames),
    );

    commandNames.remove('capabilities'); // CLI 自省命令不是 GUI 业务。
    final coveredCommands = <String>{
      for (final feature in data['features'] as List)
        ...(feature['commands'] as List).cast<String>(),
    };

    expect(commandNames.difference(coveredCommands), isEmpty);
    expect(coveredCommands.difference(commandNames), isEmpty);
  });

  test('目录条目齐全（33 条）', () {
    // 25 = 并行工作流新增两项后的 23 + 2026-09-17 新增「推免成绩 / 竞赛奖励」两项；
    // 26 = 2026-09-19 新增「AI 助手」（内置对话式问答，排在第一格）；
    // 27 = 2026-09-19 新增「学习通」（超星课程 / 作业 / 通知只读接入）；
    // 28 = 2026-09-19 新增「AA 算账」（纯本地记账：成员 + 开销 → 两两转账）；
    // 29 = 2026-09-19 新增「找空闲教室」（公共查询 SB11 / SB12 两个子功能独立成磁贴）；
    // 31 = 2026-10-07 新增「填表助手」（从材料库独立出来，自成一组 fillForm）。
    // 30 = 2026-09-19 新增「网站导航」（137 条全校站点目录 + 星标收藏）。
    // 32 = 2026-10-08 新增「智慧江财」（ehall 综合服务门户 · 带登录态内嵌网页，
    //      排在四枚教务磁贴之后，见 docs/agents/40）。
    // 33 = 2026-10-11 新增「江财校园百科」（随包只读内容页：目录 + 检索 + 正文，
    //      紧挨「规章制度」，见 docs/agents/53）。
    expect(entries.length, 33, reason: '增删服务入口请同步本测试与 AGENTS.md §3');
    expect(titles, homeServiceTitles);
  });

  test('「智慧江财」是内嵌网页入口，且排在四枚教务磁贴之后', () {
    final ehall = entries.firstWhere((e) => e.title == '智慧江财');
    expect(ehall.builder().runtimeType.toString(), contains('EhallScreen'));
    expect(ehall.group, HomeServiceGroup.campus);
    // 它自己**不**跳系统浏览器（跳了就没有登录态）——「内嵌」这条链路由
    // `test/ehall_session_test.dart` 守卫，这里只钉住它紧跟在「毕业学分」后面
    // （那枚磁贴的标题就是 `ImsTab.graduationRequirements.title` = 「毕业学分」）。
    final graduationAt = entries.indexWhere((e) => e.title == '毕业学分');
    expect(graduationAt, isNonNegative);
    expect(entries[graduationAt + 1].title, '智慧江财');
  });

  test('「找空闲教室」在「教务系统」组里，且页面是 ClassroomFreeScreen', () {
    final ims = homeServiceEntriesInGroup(entries, HomeServiceGroup.ims)
        .map((e) => e.title)
        .toList();
    expect(ims, contains('空闲教室'));
    final free = entries.firstWhere((e) => e.title == '空闲教室');
    expect(
      free.builder().runtimeType.toString(),
      contains('ClassroomFreeScreen'),
    );
    // 独立的是**找空闲教室**（用户 2026-09-19 二轮纠正）；「找无课时间」不进磁贴，
    // 仍走公共查询页那张入口卡。
    expect(titles, isNot(contains('找无课时间')));
    expect(
      entries.firstWhere((e) => e.title == '公共查询').subtitle,
      contains('多班对照'),
    );
  });

  test('「学习通」在「学习与测评」组里，且页面是 ChaoxingScreen', () {
    final study = homeServiceEntriesInGroup(entries, HomeServiceGroup.study)
        .map((e) => e.title)
        .toList();
    expect(study, contains('学习通'));
    final chaoxing = entries.firstWhere((e) => e.title == '学习通');
    expect(chaoxing.builder().runtimeType.toString(), contains('ChaoxingScreen'));
    expect(chaoxing.accent, isNotNull);
  });

  test('「网站导航」在「数据与信息」组里，且页面是 SiteNavScreen', () {
    final info = homeServiceEntriesInGroup(entries, HomeServiceGroup.info)
        .map((e) => e.title)
        .toList();
    expect(info, contains('网站导航'));
    final nav = entries.firstWhere((e) => e.title == '网站导航');
    expect(nav.builder().runtimeType.toString(), contains('SiteNavScreen'));
    expect(nav.subtitle, contains('学院'));
  });

  test('「江财校园百科」在「数据与信息」组里，且页面是 CampusWikiScreen', () {
    final info = homeServiceEntriesInGroup(entries, HomeServiceGroup.info)
        .map((e) => e.title)
        .toList();
    expect(info, contains('江财校园百科'));
    final wiki = entries.firstWhere((e) => e.title == '江财校园百科');
    expect(
      wiki.builder().runtimeType.toString(),
      contains('CampusWikiScreen'),
    );
    // 与「规章制度」同族（只读内容页），紧挨着它排。
    final rulesAt = entries.indexWhere((e) => e.title == '规章制度');
    expect(rulesAt, isNonNegative);
    expect(entries[rulesAt + 1].title, '江财校园百科');
  });

  test('AI 助手排在第一位，且它的页面是 AiChatScreen', () {
    expect(entries.first.title, 'AI助手');
    expect(entries.first.builder().runtimeType.toString(), contains('AiChatScreen'));
  });

  test('两个新功能入口都在「学习与测评」组里', () {
    final study = homeServiceEntriesInGroup(entries, HomeServiceGroup.study)
        .map((e) => e.title)
        .toList();
    expect(study, contains('推免成绩'));
    expect(study, contains('竞赛奖励'));
  });

  test('标题唯一（同一入口不会出现两次）', () {
    expect(titles.toSet().length, titles.length, reason: '$titles');
  });

  test('每条都有图标与分组，且分组并集 = 全目录', () {
    for (final e in entries) {
      expect(e.subtitle, isNotNull);
      expect(e.accent, isNotNull);
    }
    final grouped = [
      for (final group in HomeServiceGroup.values)
        ...homeServiceEntriesInGroup(entries, group),
    ];
    expect(grouped.length, entries.length, reason: '有条目没归入任何分组 → 侧栏视图会漏掉它');
    expect(grouped.map((e) => e.title).toSet(), titles.toSet());
  });

  test('「上课实况窗」已从主页目录移除（2026-09-15 迁到设置页）', () {
    expect(titles, isNot(contains('上课实况窗')));
  });

  test('「我的」不在目录里（入口 = 顶栏右上角头像，2026-09-11 裁定）', () {
    expect(titles, isNot(contains('我的')));
  });

  test('home_screen.dart 不再按索引取色（强调色随条目走）', () {
    final file = File('lib/features/home/presentation/home_screen.dart');
    expect(file.existsSync(), isTrue, reason: '找不到 ${file.path}');
    final source = file.readAsStringSync();
    expect(
      source.contains('_tileColors'),
      isFalse,
      reason: '索引对齐的色表已废除：强调色定义在 HomeServiceEntry.accent',
    );
    expect(source.contains('homeServiceEntries('), isTrue);
    expect(source.contains('HomeServiceGrid('), isTrue);
    expect(source.contains('HomeSidebar('), isTrue);
  });
}
