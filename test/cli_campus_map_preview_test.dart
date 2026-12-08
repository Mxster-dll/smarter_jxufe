import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/features/campus_address/data/campus_map_assets.dart';

void main() {
  test('campus-map previews the same bundled JPEGs as the GUI', () async {
    final dir = await Directory.systemTemp.createTemp('sjxufe_map_preview_');
    addTearDown(() => dir.delete(recursive: true));

    Future<({int exit, String out})> run(List<String> args) async {
      final out = StringBuffer();
      final exit = await runCli([
        'campus-map',
        ...args,
        '--cached',
        '--data-dir',
        '${dir.path}/data',
      ], out: out, err: StringBuffer());
      return (exit: exit, out: out.toString());
    }

    for (final entry in campusMapEntries) {
      final bytes = await File(entry.asset).readAsBytes();
      final result = await run(['official', '--preview', entry.id, '--json']);
      expect(result.exit, 0, reason: result.exit == 0 ? null : result.out);
      final data = jsonDecode(result.out)['data'] as Map;
      expect(data.keys, unorderedEquals(['id', 'name', 'mimeType', 'base64']));
      expect(data['id'], entry.id);
      expect(data['name'], entry.name);
      expect(data['mimeType'], 'image/jpeg');
      expect(base64Decode(data['base64'] as String), bytes);
    }

    final legacy = await run(['official', 'jqbq', '--json']);
    expect(legacy.exit, 0);
    final legacyData = jsonDecode(legacy.out)['data'] as Map;
    expect(legacyData.keys, unorderedEquals(['id', 'name', 'path']));
    expect(legacyData['path'], File('assets/images/campus_maps/jqbq.jpg').absolute.path);

    for (final args in [
      ['list', '--preview', '--json'],
      ['official', 'jqbq', '--preview'],
      ['official', 'jqbq', '--preview', '--json', '--human'],
      ['official', '../jqbq', '--preview', '--json'],
      ['official', 'jqbq', '--preview', '--json', '--output', 'map.jpg'],
    ]) {
      final result = await run(args);
      expect(result.exit, 2, reason: args.toString());
    }

    final assetRoot = '${dir.path}/assets';
    final asset = File('$assetRoot/images/campus_maps/jqbq.jpg');
    await asset.parent.create(recursive: true);
    final preview = ['official', 'jqbq', '--preview', '--json', '--assets-dir', assetRoot];

    Future<void> expectUnavailable() async {
      final result = await run(preview);
      expect(result.exit, 6);
      expect(jsonDecode(result.out)['error']['code'], 'unavailable');
      expect(result.out, isNot(contains(dir.path)));
    }

    await expectUnavailable();
    await asset.writeAsString('not a JPEG');
    await expectUnavailable();
    final largeFile = await asset.open(mode: FileMode.write);
    await largeFile.truncate(4 * 1024 * 1024 + 1);
    await largeFile.close();
    await expectUnavailable();
  });
}
