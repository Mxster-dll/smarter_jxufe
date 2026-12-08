import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/sites_commands.dart';
import 'package:smarter_jxufe/features/site_nav/domain/campus_site.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  Future<String> run(List<String> args, {Set<String> favorites = const {}}) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(
      ['sites', 'list', '--cached', ...args],
      out: out,
      err: err,
      commands: [SitesCommand()],
      openKernel: ({dataDir, account}) async => _DirectoryKernel(favorites),
    );
    expect(code, 0, reason: '$out\n$err');
    expect(err.toString(), isEmpty);
    return out.toString();
  }

  test('human list preserves section order, notes and copyable URLs', () async {
    final out = await run(['--human'], favorites: {_portal.url});

    expect(out, startsWith('共 2 个站点 · 已收藏 1 个\n'));
    expect(out, contains('我的收藏（1）\n'));
    expect(out, contains('示例门户 · 常用 · 已收藏\n  https://portal.example.org/\n  示例备注'));
    expect(out, contains('职能部门（1）\n'));
    expect(out, contains('服务系统（1）\n'));
    expect(out.indexOf('我的收藏'), lessThan(out.indexOf('职能部门')));
  });

  test('human filters count matching sites once even when displayed twice', () async {
    final out = await run(['--human', '--query', 'PORTAL'], favorites: {_portal.url});

    expect(out, startsWith('共 2 个站点 · 命中 1 个\n'));
    expect(RegExp('示例门户').allMatches(out), hasLength(2));
    expect(out, isNot(contains('示例部门')));
  });

  test('human favorites empty state offers a terminal action; JSON stays stable', () async {
    final out = await run(['--human', '--favorites']);
    expect(out, contains('还没有收藏'));
    expect(out, contains('sjxufe sites favorite'));
    expect(out, isNot(contains('点行尾')));

    final data = (jsonDecode(await run(['--favorites'])) as Map)['data'] as Map;
    expect(data['emptyReason'], 'no_favorites');
    expect(data['emptyMessage'], '还没有收藏 · 点行尾的星标即可收藏');
    expect(data['sections'], isEmpty);

    expect(await run(['--human', '--query', 'no-result']), contains('未找到匹配的站点'));
  });
}

const _portal = CampusSite(
  '示例门户', 'https://portal.example.org/', CampusSiteCategory.service,
  hot: true, note: '示例备注',
);

class _DirectoryKernel implements AppKernel {
  _DirectoryKernel(this.favorites);

  final Set<String> favorites;

  @override
  String get dataDir => 'synthetic-data';

  @override
  Future<CampusSiteBrowse> findCampusSites({
    String query = '',
    CampusSiteCategory? category,
    bool hotOnly = false,
    bool favoritesOnly = false,
  }) async => CampusSiteBrowse(
    all: const [
      _portal,
      CampusSite('示例部门', 'https://office.example.org/', CampusSiteCategory.department),
    ],
    favorites: favorites,
    query: query,
    category: category,
    hotOnly: hotOnly,
    favoritesOnly: favoritesOnly,
  );

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
