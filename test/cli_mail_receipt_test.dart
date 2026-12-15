import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/mail_commands.dart';
import 'package:smarter_jxufe/features/my_mail/domain/student_mailbox.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _MailboxKernel extends Fake implements AppKernel {
  _MailboxKernel(this.mailbox);

  final StudentMailbox mailbox;

  @override
  Future<String> resolveAccount({String? explicit}) async => '2202500001';

  @override
  Future<StudentMailbox> myMailbox({
    String? account,
    Future<String?> Function()? readGuid,
  }) async => mailbox;
}

void main() {
  for (final requestReveal in [false, true]) {
    for (final hasPassword in [false, true]) {
      test('mail receipt with reveal=$requestReveal and password=$hasPassword',
          () async {
        final mailbox = StudentMailbox.fromJson({
          'email': '2202500001@stu.jxufe.edu.cn',
          if (hasPassword) 'pwd': 'Test123456',
        });
        final result = await MailCommand().run(CliRunContext(
          kernel: _MailboxKernel(mailbox),
          options: parseCliArgs([
            'mail',
            if (requestReveal) '--show-password',
          ]),
          verbose: false,
          diagnostics: StringBuffer(),
        ));
        final expectedMask = hasPassword ? '**********' : '';
        final revealed = requestReveal && hasPassword;
        final expectedPassword = revealed ? 'Test123456' : expectedMask;
        expect(result.data['passwordRevealed'], revealed);
        expect(result.data['maskedPassword'], expectedMask);
        expect(result.data['password'], expectedPassword);
        expect(result.human!.split('\n')[1], expectedPassword);
      });
    }
  }
}
