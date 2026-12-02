import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';

class CampusCommand extends CliCommand {
  @override
  String get name => 'campus';

  @override
  String get summary => '查看学校地址与邮编，管理本地「我的校区」';

  @override
  String get usage => 'sjxufe campus [list|set ID|clear|sync]\n'
      '  sync 在线查看当前账号的学工校区，只补齐空设置。';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) => options.rest.isNotEmpty &&
      const {'set', 'clear', 'sync'}.contains(options.rest.first)
      ? CliCachedMode.writes
      : cachedMode;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final action = args.isEmpty ? 'list' : args.first;
    final valid = switch (action) {
      'list' || 'clear' || 'sync' => args.length <= 1,
      'set' => args.length == 2,
      _ => false,
    };
    if (!valid) throw CliUsageException(usage);
    if (ctx.offline && action != 'list') {
      throw CliUsageException('修改校区不能与 --cached 一起使用。');
    }
    MyCampus? next;
    if (action == 'set') {
      next = MyCampus.fromName(args[1]);
      if (next == null) {
        final ids = MyCampus.values.map((entry) => entry.name).join(', ');
        throw CliUsageException('校区 ID 必须为：$ids。');
      }
    }

    MyCampus? centerCampus;
    var filled = false;
    if (action == 'sync') {
      final account = await ctx.ensureAccount();
      if ((await ctx.kernel.currentAccountRecord())?.cardNumber != account) {
        throw CliUsageException('同步校区只使用本机当前账号；切换账号请用 accounts use。');
      }
      centerCampus = await ctx.kernel.fetchMyCampusHint(account: account);
      filled = await ctx.kernel.fillMyCampusPreference(
        centerCampus, checkActive: ctx.ensureActive,
      );
    } else if (action != 'list') {
      await ctx.kernel.setMyCampusPreference(next);
    }
    final (:campus, :source) = await ctx.kernel.myCampusPreference();
    return CliCommandResult({
      'myCampus': campus?.name,
      'source': campus == null ? null : (source?.name ?? 'manual'),
      if (action == 'sync') ...{
        'centerCampus': centerCampus?.name,
        'filledFromCenter': filled,
      },
      'campuses': [
        for (final value in pinMineFirst(MyCampus.values, (c) => c == campus))
          {
            'id': value.name,
            'name': value.label,
            'address': value.addressInfo?.address,
            'postcode': value.addressInfo?.postcode,
            'mapEntries': value.mapEntryNames,
            'electricityCampusId': value.electricityCampusId,
          },
      ],
    }, meta: const {'source': 'local'});
  }
}
