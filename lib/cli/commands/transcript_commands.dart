import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/transcript_exception.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/transcript_report.dart';

/// Read transcript policy and available types, or explicitly request delivery.
class TranscriptCommand extends CliCommand {
  TranscriptCommand({Future<void> Function(Uri)? openExternal})
    : _openExternal = openExternal ?? openExternalUrl;

  final Future<void> Function(Uri) _openExternal;

  @override
  String get name => 'transcript';

  @override
  String get summary => '查看本科生成绩单说明、打开验证入口或显式发送到邮箱';

  @override
  String get usage =>
      'sjxufe transcript info [--cached]\n'
      'sjxufe transcript open-verify\n'
      'sjxufe transcript types\n'
      'sjxufe transcript prefill [--account ID] [--cached]\n'
      'sjxufe transcript send --type COURSE_ID --email ADDRESS\n'
      '  send 会把加盖电子签章的 PDF 投递到指定邮箱；不会下载到本机。';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.writes;

  @override
  CliCachedMode cachedModeFor(CliOptions options) => switch (options.rest.firstOrNull) {
    'info' || 'prefill' => CliCachedMode.readOnly,
    'open-verify' => CliCachedMode.unavailable,
    _ => cachedMode,
  };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    const allowed = {
      'account', 'data-dir', 'assets-dir', 'json', 'human', 'verbose', 'timeout', 'cached',
      'type', 'email',
    };
    if (ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    final rest = ctx.options.rest;
    if (rest.length != 1) throw CliUsageException(usage);
    final action = rest.single;
    if (action == 'open-verify') {
      const flags = {'data-dir', 'assets-dir', 'timeout', 'json', 'human', 'verbose'};
      if (ctx.options.flags.keys.any((key) => !flags.contains(key))) {
        throw CliUsageException('open-verify 不接受 URL、账号或成绩单参数。', hint: usage);
      }
      ctx.ensureActive();
      await _openExternal(Uri.parse(kTranscriptVerifyUrl));
      return CliCommandResult(
        const {'url': kTranscriptVerifyUrl, 'launchRequested': true, 'sharesAppSession': false},
        meta: const {'source': 'local', 'account': null},
        human: '已请求系统浏览器打开学信网成绩单验证。应用不会传递账号或成绩单。',
      );
    }
    if (action == 'info') {
      if (ctx.options.has('type') || ctx.options.has('email')) {
        throw CliUsageException(usage);
      }
      return CliCommandResult(
        const {
          'delivery': {
            'channel': 'email',
            'format': kTranscriptFormat,
            'electronicallySigned': true,
          },
          'makeup': {'score': kTranscriptMakeupScore, 'label': kTranscriptMakeupLabel},
          'retake': {'scoreRule': 'highest', 'label': kTranscriptRetakeLabel},
          'verifyUrl': kTranscriptVerifyUrl,
          'description': kTranscriptDescription,
        },
        meta: const {'source': 'built-in'},
        human: '$kTranscriptDescription\n学信网成绩单验证：$kTranscriptVerifyUrl',
      );
    }
    if (action == 'prefill') {
      if (ctx.options.has('type') || ctx.options.has('email')) {
        throw CliUsageException(usage);
      }
      final account = await ctx.kernel.resolveAccount(
        explicit: ctx.options.opt('account'),
      );
      if (ctx.options.has('account') &&
          await ctx.kernel.savedAccount(account) == null) {
        throw CliException(CliErrorCode.notLoggedIn, '没有该账号的本地登录记录。');
      }
      final email = ctx.kernel.transcriptDefaultEmail(account);
      return CliCommandResult(
        {'defaultEmail': email},
        meta: const {'source': 'local'},
        human: email ?? '未选中账号，不预填邮箱。',
      );
    }
    if (action == 'types') {
      final types = await ctx.kernel.transcriptReportTypes();
      final defaultType = types.firstOrNull;
      final rows = [
        for (final type in types)
          {'courseId': type.courseId, 'label': type.label},
      ];
      return CliCommandResult(
        {
          'types': rows,
          'count': rows.length,
          'defaultCourseId': defaultType?.courseId,
          'verifyUrl': kTranscriptVerifyUrl,
        },
        meta: const {'source': 'network'},
        human: [
          if (rows.isEmpty) '暂无可申请的成绩单类型。',
          for (final row in rows) '${row['courseId']}  ${row['label']}',
          if (defaultType != null) '默认报表类型：${defaultType.courseId}  ${defaultType.label}',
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
    final uncertain = CliException(
      CliErrorCode.outcomeUnknown,
      const TranscriptDeliveryOutcomeUnknownException().message,
      hint: '请核对目标邮箱；结果未确认时不要直接重试。',
    );
    try {
      final message = await ctx.kernel.sendTranscript(
        email: email,
        courseId: courseId,
        beforeSubmit: () => ctx.beginRemoteWrite(uncertain),
      );
      ctx.endRemoteWrite();
      return CliCommandResult(
        {'sent': true, 'email': email, 'courseId': courseId, 'message': message},
        meta: const {'source': 'network'},
        human: message,
      );
    } on TranscriptDeliveryOutcomeUnknownException {
      throw uncertain;
    } on TranscriptApiException catch (e) {
      throw CliException(CliErrorCode.network, e.message);
    }
  }
}
