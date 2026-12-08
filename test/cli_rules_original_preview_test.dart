import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late Directory assets;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('sjx_rules_preview_');
    addTearDown(() => temp.delete(recursive: true));
    assets = Directory('${temp.path}/custom-assets');
  });

  Future<({int code, Map<String, dynamic> envelope, String err})> run(
    List<String> args,
  ) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli([
      'rules', ...args, '--data-dir', '${temp.path}/data',
    ], out: out, err: err);
    final Map<String, dynamic> envelope =
        jsonDecode(out.toString()) as Map<String, dynamic>;
    return (code: code, envelope: envelope, err: err.toString());
  }

  test('rules original returns the same PDF bytes as the GUI bundle', () async {
    final result = await run(['original', '--preview', 'r10', '--json', '--cached']);
    expect(result.code, 0, reason: result.err);
    expect(result.err, isEmpty);
    final data = result.envelope['data'] as Map<String, dynamic>;
    final bundle = await rootBundle.load(data['originalAsset'] as String);
    expect(data['id'], 'r10');
    expect(data['mimeType'], 'application/pdf');
    expect(data, isNot(contains('path')));
    expect(data, isNot(contains('launchRequested')));
    expect(base64Decode(data['base64'] as String),
        bundle.buffer.asUint8List(bundle.offsetInBytes, bundle.lengthInBytes));

    final original = await run(['original', 'r10']);
    expect(original.code, 0);
    expect(await File(original.envelope['data']['path'] as String).exists(), isTrue);
    expect(original.envelope['data']['base64'], isNull);
  });

  test('rules original rejects incompatible preview flags', () async {
    for (final args in [
      ['list', '--preview', '--json'],
      ['original', 'r10', '--preview'],
      ['original', 'r10', '--preview=false', '--json'],
      ['original', 'r10', '--preview', '--json', '--open'],
      ['original', 'r10', '--preview', '--json', '--human'],
      ['original', 'r10', '--preview', '--json', '--output', 'example.pdf'],
      ['original', '../r10', '--preview', '--json'],
    ]) {
      final result = await run(args);
      expect(result.code, CliErrorCode.usage.exitCode, reason: '$args');
      expect(result.envelope['error']['code'], 'usage');
    }
  });

  test('rules original refuses invalid, oversized or missing PDF without exposing a path', () async {
    final catalog = File('${assets.path}/rules/meta/rules_catalog.json');
    await catalog.create(recursive: true);
    await catalog.writeAsString(jsonEncode({
      'groups': ['示例分类'],
      'docs': [
        {'id': 'example', 'file': 'example.md', 'pdf': 'example.pdf',
         'title': '示例规章', 'group': '示例分类'},
        {'id': 'outside', 'file': 'example.md', 'pdf': '../outside.pdf',
         'title': '示例规章', 'group': '示例分类'},
      ],
    }));
    final pdf = File('${assets.path}/rules/pdf/example.pdf');
    await pdf.parent.create();
    await File('${assets.path}/rules/outside.pdf').writeAsString('%PDF-1.4');

    Future<void> expectUnavailable(String id) async {
      final result = await run(['original', id, '--preview', '--json', '--assets-dir', assets.path]);
      expect(result.code, CliErrorCode.unavailable.exitCode);
      expect(result.envelope['error']['code'], 'unavailable');
      expect(jsonEncode(result.envelope) + result.err, isNot(contains('custom-assets')));
    }

    await expectUnavailable('example');
    await expectUnavailable('outside');
    await pdf.writeAsString('not a PDF');
    await expectUnavailable('example');
    final handle = await pdf.open(mode: FileMode.write);
    try {
      await handle.writeString('%PDF-1.4');
      await handle.truncate(4 * 1024 * 1024 + 1);
    } finally {
      await handle.close();
    }
    await expectUnavailable('example');
  });
}
