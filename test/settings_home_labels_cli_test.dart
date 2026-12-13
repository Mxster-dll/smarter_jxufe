import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';

void main() {
  test('settings shows GUI home labels and preserves JSON IDs', () async {
    final sandbox = await Directory.systemTemp.createTemp('sjxufe-home-labels-');
    addTearDown(() => sandbox.delete(recursive: true));

    Future<String> settings(List<String> args) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli(
        ['settings', ...args, '--data-dir', sandbox.path],
        out: out,
        err: err,
      );
      expect(code, 0, reason: err.toString());
      return out.toString();
    }

    final defaults = await settings(['show', '--cached', '--human']);
    expect(defaults, contains('主页 宫格视图；侧栏 左'));
    expect(defaults, contains('区域卡片 都不显示'));

    await settings(['set', 'home_layout', 'sidebar']);
    await settings(['set', 'home_sidebar_side', 'top']);
    await settings(['set', 'home_card_style', 'both']);

    final human = await settings(['show', '--cached', '--human']);
    expect(human, contains('主页 导航栏视图；侧栏 上'));
    expect(human, contains('区域卡片 侧栏 + 内容区'));

    final data =
        (jsonDecode(await settings(['show', '--cached', '--json'])) as Map)
            ['data'] as Map;
    expect(data['homeLayout'], 'sidebar');
    expect(data['homeAppearance'], containsPair('sidebarSide', 'top'));
    expect(data['homeAppearance'], containsPair('cardStyle', 'both'));
  });
}
