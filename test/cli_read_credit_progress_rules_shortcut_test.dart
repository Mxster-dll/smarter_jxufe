import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

void main() {
  test('empty reading progress still exposes the offline rules shortcut', () {
    const bundle = ReadCreditProgressBundle();
    final shortcut =
        readCreditProgressJson(bundle)['rulesShortcut'] as Map<String, Object?>;
    final argv = shortcut['argv'] as List<String>;
    final options = parseCliArgs(argv);

    expect(shortcut['label'], readCreditRulesTitle);
    expect(argv, ['read-credit', 'rules', '--cached']);
    expect(options.boolOf('cached'), isTrue);
    expect(
      readCreditProgressText(bundle),
      contains('$readCreditRulesTitle：sjxufe ${argv.join(' ')}'),
    );
    expect(ReadCreditCommand().cachedModeFor(options), CliCachedMode.readOnly);
  });
}
