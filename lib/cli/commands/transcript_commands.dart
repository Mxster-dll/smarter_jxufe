import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/transcript_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/transcript_report.dart';

/// Read available transcript types or explicitly send one to an email address.
class TranscriptCommand extends CliCommand {
  @override
  String get name => 'transcript';

  @override
  String get summary => '查询可申请的本科生成绩单类型，或显式发送到邮箱';

  @override
  String get usage =>
      'sjxufe transcript types\n'
      'sjxufe transcript send --type COURSE_ID --email ADDRESS\n'
      '  send 会把加盖电子签章的 PDF 投递到指定邮箱；不会下载到本机。';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.writes;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    const allowed = {
      'account', 'data-dir', 'json', 'human', 'verbose', 'timeout', 'cached',
      'type', 'email',
    };
    if (ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final rest = ctx.options.rest;
    if (rest.length != 1) throw CliUsageException(usage);
    final action = rest.single;
    if (action == 'types') {
      final types = await ctx.kernel.transcriptReportTypes();
      final rows = [
        for (final type in types)
          {'courseId': type.courseId, 'label': type.label},
      ];
      return CliCommandResult(
        {'types': rows, 'count': rows.length, 'verifyUrl': kTranscriptVerifyUrl},
        meta: const {'source': 'network'},
        human: [
          if (rows.isEmpty) '暂无可申请的成绩单类型。',
          for (final row in rows) '${row['courseId']}  ${row['label']}',
          '学信网成绩单验证：$kTranscriptVerifyUrl',
        ].join('\n'),
      );
    }
    if (action != 'send') throw CliUsageException(usage);
    final courseId = ctx.options.opt('type')?.trim() ?? '';
    final email = ctx.options.opt('email')?.trim() ?? '';
    if (courseId.isEmpty || email.isEmpty) throw CliUsageException(usage);
    if (!transcriptEmailValid(email)) {
      throw CliUsageException('--email 不是有效邮箱地址。');
    }
    try {
      final message = await ctx.kernel.sendTranscript(
        email: email,
        courseId: courseId,
      );
      return CliCommandResult(
        {'sent': true, 'email': email, 'courseId': courseId, 'message': message},
        meta: const {'source': 'network'},
        human: message,
      );
    } on TranscriptApiException catch (e) {
      throw CliException(CliErrorCode.network, e.message);
    }
  }
}
