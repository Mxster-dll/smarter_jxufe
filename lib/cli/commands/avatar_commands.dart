import 'package:path/path.dart' as p;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/auth/data/account_avatar_application.dart';
import 'package:smarter_jxufe/features/auth/domain/account_avatar.dart';

class AvatarCommand extends CliCommand {
  @override
  String get name => 'avatar';

  @override
  String get summary => '查看、导出、更换或移除本地账号头像（不含学籍证件照）';

  @override
  String get usage =>
      'sjxufe avatar [show] [--cached]  # 本地图片、姓名首字或通用图标\n'
      'sjxufe avatar export --output PATH\n'
      'sjxufe avatar set --file PATH\n'
      'sjxufe avatar clear --force';

  String _action(CliOptions options) => options.rest.firstOrNull ?? 'show';

  @override
  CliCachedMode cachedModeFor(CliOptions options) => _action(options) == 'show'
      ? CliCachedMode.readOnly : CliCachedMode.writes;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final action = _action(ctx.options);
    const actionOptions = {'show': '', 'export': 'output', 'set': 'file', 'clear': 'force'};
    const globalOptions = {
      'account', 'data-dir', 'assets-dir', 'timeout', 'json', 'human',
      'verbose', 'cached', 'no-refresh',
    };
    final option = actionOptions[action];
    if (ctx.options.rest.length > 1 || option == null ||
        ctx.options.flags.keys.any((flag) =>
            !globalOptions.contains(flag) && flag != option)) {
      throw CliUsageException(usage);
    }
    final input = ctx.options.opt(option);
    if (((action == 'export' || action == 'set') &&
            (input == null || input.trim().isEmpty)) ||
        (action == 'clear' && !ctx.options.boolOf('force'))) {
      throw CliUsageException(usage);
    }

    final account = await ctx.ensureAccount();
    final avatars = await ctx.kernel.accountAvatars();
    ctx.ensureActive();
    const meta = {'source': 'local-account-avatar'};
    try {
      if (action == 'export') {
        final format = await avatars.export(account, input!);
        return CliCommandResult(
          {'exported': true, 'format': format}, meta: meta, human: '已导出本地头像。',
        );
      }
      if (action == 'clear') {
        final changed = await avatars.clear(account);
        return CliCommandResult(
          {'hasImage': false, 'changed': changed}, meta: meta,
          human: changed ? '已移除本地头像。' : '该账号没有设置本地头像。',
        );
      }
      if (action == 'show') {
        final avatar = avatars.describe(account);
        final human = switch (avatar.kind) {
          AvatarKind.image => '该账号有本地头像。',
          AvatarKind.initial => '该账号没有可用的本地头像，显示姓名首字：${avatar.initial}。',
          AvatarKind.placeholder => '该账号没有可用的本地头像，显示通用图标。',
        };
        return CliCommandResult({
          'hasImage': avatar.kind == AvatarKind.image,
          'format': ?avatar.format,
          'kind': avatar.kind.name,
          'fallbackKind': avatar.fallbackKind.name,
          'initial': avatar.initial,
        }, meta: meta, human: human);
      }
      final avatar = await avatars.set(account, input!);
      return CliCommandResult({
        'hasImage': avatar.path != null,
        if (avatar.path != null) 'format': p.extension(avatar.fileName).substring(1),
      }, meta: meta, human: '已更换本地头像。');
    } on AccountAvatarException catch (error) {
      final code = switch (error.failure) {
        AccountAvatarFailure.accountMissing => CliErrorCode.notLoggedIn,
        AccountAvatarFailure.invalidImage => CliErrorCode.usage,
        AccountAvatarFailure.unavailable => CliErrorCode.unavailable,
        AccountAvatarFailure.storage => CliErrorCode.internal,
      };
      throw CliException(code, error.message);
    }
  }
}
