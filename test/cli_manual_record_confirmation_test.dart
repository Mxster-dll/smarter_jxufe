import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/manual_record_cli.dart';

void main() {
  test('manual record removal requires explicit confirmation', () {
    const usage = 'sjxufe recommendation record remove ID --force';

    expect(
      () => ManualRecordCli.parse(
        CliOptions(
          flags: const {},
          positionals: const [
            'recommendation',
            'record',
            'remove',
            'record-id',
          ],
        ),
        usage,
      ),
      throwsA(isA<CliUsageException>()),
    );

    expect(
      ManualRecordCli.parse(
        CliOptions(
          flags: const {'force': 'true'},
          positionals: const [
            'recommendation',
            'record',
            'remove',
            'record-id',
          ],
        ),
        usage,
      ).action,
      'remove',
    );
  });
}
