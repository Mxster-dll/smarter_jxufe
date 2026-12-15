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
  String get usage => 'sjxufe campus [list|set ID|clear|hint|sync]\n'
      '  list 离线列出校区地址，copyText 与 GUI 复制的文本相同。\n'
      '  hint 在线查看当前账号的学工校区及其与本地设置的差异，不修改偏好。\n'
      '  sync 使用同一学工校区，只补齐空设置。';

  @override
  bool get needsLogin => false;

  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  CliCachedMode cachedModeFor(CliOptions options) =>
      switch (options.rest.isEmpty ? 'list' : options.rest.first) {
        'set' || 'clear' || 'sync' => CliCachedMode.writes,
        'hint' => CliCachedMode.unavailable,
        _ => cachedMode,
      };

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    final action = args.isEmpty ? 'list' : args.first;
    final valid = switch (action) {
      'list' || 'clear' || 'hint' || 'sync' => args.length <= 1,
      'set' => args.length == 2,
      _ => false,
    };
    if (!valid) throw CliUsageException(usage);
    if (ctx.offline && cachedModeFor(ctx.options) == CliCachedMode.writes) {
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
    if (action == 'hint' || action == 'sync') {
      final account = await ctx.ensureAccount();
      if ((await ctx.kernel.currentAccountRecord())?.cardNumber != account) {
        throw CliUsageException('学工校区只使用本机当前账号；切换账号请用 accounts use。');
      }
      centerCampus = await ctx.kernel.fetchMyCampusHint(account: account);
      if (action == 'sync') {
        filled = await ctx.kernel.fillMyCampusPreference(
          centerCampus, checkActive: ctx.ensureActive,
        );
      }
    } else if (action != 'list') {
      await ctx.kernel.setMyCampusPreference(next);
    }
    final (:campus, :source) = await ctx.kernel.myCampusPreference();
    final sourceId = campus == null ? null : (source?.name ?? 'manual');
    final conflict = conflictingCenterCampus(
      saved: campus, center: centerCampus,
    );
    final subtitle = myCampusSubtitle(
      mine: campus, source: source, center: centerCampus,
    );
    if (action == 'hint') {
      return CliCommandResult(
        {
          'myCampus': campus?.name,
          'source': sourceId,
          'centerCampus': centerCampus?.name,
          'conflict': conflict != null,
          'display': {'subtitle': subtitle},
        },
        meta: const {'source': 'data-center'},
        human: '我的校区：$subtitle'
            '${centerCampus == null ? '；未取得可识别的数据中心校区' : ''}',
      );
    }
    return CliCommandResult({
      'myCampus': campus?.name,
      'source': sourceId,
      if (action == 'sync') ...{
        'centerCampus': centerCampus?.name,
        'conflict': conflict != null,
        'filledFromCenter': filled,
        'display': {'subtitle': subtitle},
      },
      'campuses': [
        for (final value in pinMineFirst(MyCampus.values, (c) => c == campus))
          _campusEntry(value),
      ],
    }, meta: const {'source': 'local'});
  }

  Map<String, Object?> _campusEntry(MyCampus value) {
    final address = value.addressInfo;
    return {
      'id': value.name,
      'name': value.label,
      'address': address?.address,
      'postcode': address?.postcode,
      'copyText': address?.copyText,
      'mapEntries': value.mapEntryNames,
      'electricityCampusId': value.electricityCampusId,
    };
  }
}
