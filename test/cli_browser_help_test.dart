import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';

void main() {
  Future<String> discover(List<String> args) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(
      args,
      out: out,
      err: err,
      openKernel: ({dataDir, account}) async => fail('Help opened the kernel'),
    );
    expect(code, 0, reason: err.toString());
    expect(err.toString(), isEmpty);
    return out.toString();
  }

  test('browser action policy is visible in both catalogs and command help', () async {
    final help = jsonDecode(await discover(['help', '--json']))['data'];
    final capabilities = jsonDecode(await discover(['capabilities', '--json']))['data'];
    expect(help['commands'], capabilities['commands']);

    for (final command in help['commands'] as List) {
      final name = command['name'] as String;
      if (name != 'ehall-browser' && name != 'chaoxing-browser') {
        expect(command['actionPolicy'], isNull, reason: name);
        continue;
      }
      expect(command['protocol'], 'jsonl');
      expect(command['actionPolicy'], {
        'flag': '--allow-actions',
        'enabledByDefault': false,
        'gatedOperations': [
          'eval', 'click', 'scroll', 'click-text', 'fill-text', 'select-option',
          'select-options', 'set-checkbox', 'select-radio', 'press-key', 'set-file-input',
        ],
        'mayChangeRemoteState': true,
      });
      final specific = jsonDecode(await discover([name, '--help', '--json']));
      expect(specific['data'], command);
      for (final args in [[name, '--help'], ['help', name]]) {
        final human = await discover([...args, '--human']);
        expect(human, contains('须显式启用 --allow-actions，可能改变平台数据'));
      }
    }
  });
}
