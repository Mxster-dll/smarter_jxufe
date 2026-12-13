import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/commands/data_center_commands.dart';
import 'package:smarter_jxufe/cli/commands/student_commands.dart';
import 'package:smarter_jxufe/features/platform/domain/native_platform_catalog.dart';

class PlatformsCommand extends CliCommand {
  @override
  String get name => 'platforms';
  @override
  String get summary => '离线发现原生平台选择器和平台菜单中的入口';
  @override
  String get usage => 'sjxufe platforms [ims|comprehensive|data-center] [--cached] [--human]';
  @override
  bool get needsLogin => false;
  @override
  CliCachedMode get cachedMode => CliCachedMode.readOnly;

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final args = ctx.options.rest;
    const allowed = {'cached', 'no-refresh', 'human', 'json', 'verbose', 'data-dir', 'timeout'};
    if (args.length > 1 || ctx.options.flags.keys.any((key) => !allowed.contains(key))) {
      throw CliUsageException(usage);
    }
    const meta = {'source': 'built-in'};
    if (args.isEmpty) {
      return CliCommandResult({
        'title': NativePlatform.pickerTitle,
        'prompt': NativePlatform.pickerPrompt,
        'platforms': [for (final platform in NativePlatform.values) _platform(platform)],
      }, meta: meta, human: [
        NativePlatform.pickerPrompt,
        for (final platform in NativePlatform.values)
          '${platform.title} · ${platform.subtitle}：sjxufe ${_argv(platform).join(' ')}',
      ].join('\n'));
    }
    final selected = NativePlatform.values.where((platform) => platform.id == args.single);
    if (selected.isEmpty) throw CliUsageException('未知的原生平台。请先运行 sjxufe platforms。');
    final platform = selected.single;
    final entries = _entries(platform);
    return CliCommandResult({
      ..._platform(platform),
      'entries': [
        for (final (id, title, subtitle, argv) in entries)
          {'id': id, 'title': title, 'subtitle': subtitle, 'argv': argv},
      ],
    }, meta: meta, human: [
      '${platform.title} · ${platform.subtitle}',
      if (entries.isEmpty) 'sjxufe ${_argv(platform).join(' ')}',
      for (final (_, title, subtitle, argv) in entries)
        '$title · $subtitle：sjxufe ${argv.join(' ')}',
    ].join('\n'));
  }
}

Map<String, Object?> _platform(NativePlatform platform) => {
  'id': platform.id,
  'title': platform.title,
  'subtitle': platform.subtitle,
  'destination': platform == NativePlatform.dataCenter ? 'dashboard' : 'menu',
  'argv': _argv(platform),
};

List<String> _argv(NativePlatform platform) => switch (platform) {
  NativePlatform.dataCenter => DataCenterCommand.platformArgv,
  _ => ['platforms', platform.id],
};

typedef _Entry = (String id, String title, String subtitle, List<String> argv);

List<_Entry> _entries(NativePlatform platform) => switch (platform) {
  NativePlatform.ims => [
    for (final entry in ImsMenuEntry.values)
      (entry.name, entry.title, entry.subtitle, switch (entry) {
        ImsMenuEntry.curriculum => const ['curriculum'],
        ImsMenuEntry.schedule => const ['schedule'],
        ImsMenuEntry.grade => const ['grades'],
        ImsMenuEntry.graduationRequirements => const ['graduation'],
        ImsMenuEntry.studentInfo => StudentCommand.platformArgv,
      }),
  ],
  NativePlatform.comprehensive => [
    for (final entry in ComprehensiveMenuEntry.values)
      (entry.name, entry.title, entry.subtitle, switch (entry) {
        ComprehensiveMenuEntry.volunteer => const ['volunteer'],
        ComprehensiveMenuEntry.secondClass => const ['second-class'],
        ComprehensiveMenuEntry.jhRead => const ['jh-read', 'screen'],
      }),
  ],
  NativePlatform.dataCenter => const [],
};
