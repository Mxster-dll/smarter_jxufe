import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/platform/domain/native_platform_catalog.dart';

void main() {
  test('native platform destinations are discoverable in this build', () async {
    final dir = await Directory.systemTemp.createTemp('sjxufe-platform-menu-');
    addTearDown(() => dir.delete(recursive: true));
    Future<Map> read(List<String> argv) async {
      final out = StringBuffer();
      final code = await runCli(
        [...argv, '--data-dir', dir.path, '--json'],
        out: out,
        err: StringBuffer(),
      );
      expect(code, 0, reason: argv.join(' '));
      return jsonDecode(out.toString())['data'] as Map;
    }

    await HttpOverrides.runZoned(() async {
      final catalog = await read(['capabilities']);
      final commands = {for (final c in catalog['commands']) c['name']: c['usage']};
      final picker = (catalog['features'] as List).singleWhere(
        (f) => f['id'] == 'platform-picker',
      );
      expect(picker['commands'], ['platforms']);
      final platforms = (await read(['platforms', '--cached']))['platforms'] as List;
      expect(platforms.map((p) => p['id']), NativePlatform.values.map((p) => p.id));
      for (final platform in platforms) {
        expect(picker['note'], contains(platform['title']));
        final menu = await read(['platforms', platform['id'], '--cached']);
        expect(menu['argv'], platform['argv']);
        for (final item in [platform, ...menu['entries'] as List]) {
          final argv = (item['argv'] as List).cast<String>();
          expect(commands, contains(argv.first));
          for (final arg in argv.skip(1)) {
            expect(commands[argv.first], contains(arg), reason: argv.join(' '));
          }
        }
      }
    }, createHttpClient: (_) => fail('Menu discovery attempted network access'));
  });
}
