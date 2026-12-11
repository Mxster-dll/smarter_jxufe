import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/calendar_commands.dart';

void main() {
  test('calendar validates query arguments before opening kernel', () async {
    for (final args in [
      ['calendar', '--year', 'bad'],
      ['calendar', '--year=1999'],
      ['calendar', '--year=2101'],
      ['calendar', '--term', 'bad'],
      ['calendar', '--term=3'],
      ['calendar', 'unexpected'],
      ['calendar', 'day'],
      ['calendar', 'day', '2026-02-30'],
      ['calendar', 'day', '2026-07-03', '--year'],
      ['calendar', 'day', '2026-07-03', '--term=4'],
      ['calendar', 'source', '--year=2026'],
      ['calendar', 'source', '--term=1'],
    ]) {
      var opened = false;
      final out = StringBuffer();
      final code = await runCli(
        args,
        commands: [CalendarCommand()],
        out: out,
        err: StringBuffer(),
        openKernel: ({dataDir, account}) async {
          opened = true;
          throw StateError('kernel must not be opened');
        },
      );

      expect(code, CliErrorCode.usage.exitCode, reason: '$args: $out');
      expect(jsonDecode(out.toString())['error']['code'], 'usage');
      expect(opened, isFalse, reason: '$args');
    }
  });

  test('calendar validation allows global output options and valid selections', () async {
    final command = CalendarCommand();
    for (final args in [
      ['calendar', '--json', '--year', '2026', '--term', '2'],
      ['calendar', 'day', '2026-07-03', '--human', '--cached'],
    ]) {
      final options = parseCliArgs(args);
      command.validateOptions(options);
    }
  });
}
