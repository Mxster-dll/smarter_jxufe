import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/cli/commands/settings_section_catalog.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

Future<Map<String, dynamic>> _discover(List<String> args, {String? dataDir}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli(
    [...args, '--json', if (dataDir != null) ...['--data-dir', dataDir]],
    out: out,
    err: err,
    openKernel: dataDir == null
        ? ({dataDir, account}) => fail('Help opened the app kernel')
        : null,
  );
  expect(code, 0, reason: '$args: $err');
  final result = jsonDecode(out.toString()) as Map<String, dynamic>;
  expect(result['ok'], isTrue, reason: args.join(' '));
  return result['data'] as Map<String, dynamic>;
}

void main() {
  test('discovery rejects unknown commands and unexpected arguments before opening the kernel', () async {
    for (final args in [
      ['unknown-command', '--help'],
      ['unknown-command', '-h'],
      ['help', 'unknown-command'],
      ['help', 'rules', 'unexpected'],
      ['capabilities', 'unexpected'],
    ]) {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCli([...args, '--json'], out: out, err: err,
        openKernel: ({dataDir, account}) => fail('Discovery opened the kernel'));
      expect(code, 2, reason: args.join(' '));
      final result = jsonDecode(out.toString()) as Map<String, dynamic>;
      expect(result['ok'], isFalse);
      expect(result['error']['code'], 'usage');
    }
  });

  test('both help paths match every command in capabilities', () async {
    final commands = (await _discover(['capabilities']))['commands'] as List;
    expect(commands, isNotEmpty);
    expect((await _discover(['help']))['commands'], commands);
    final seen = <String>{};
    for (final command in commands) {
      final name = command['name'] as String;
      expect(seen.add(name), isTrue, reason: 'Duplicate command: $name');
      expect(await _discover(['help', name]), command, reason: name);
      expect(await _discover([name, '--help']), command, reason: name);
    }
  });

  test('offline examples are accepted by the dispatcher with no network', () async {
    final dir = await Directory.systemTemp.createTemp('sjxufe-offline-examples-');
    addTearDown(() => dir.delete(recursive: true));
    final table = {for (final c in defaultCliCommands()) c.name: c};
    final commands = (await _discover(['capabilities']))['commands'] as List;
    final seen = <String>{};
    await HttpOverrides.runZoned(() async {
      for (final command in commands) {
        final examples = command['cachedExamples'] as List?;
        if (examples == null) continue;
        final name = command['name'] as String;
        expect(command['supportsCached'], isFalse, reason: name);
        final help = StringBuffer();
        expect(await runCli(['help', name, '--human'], out: help, err: StringBuffer(),
            openKernel: ({dataDir, account}) => fail('Help opened the kernel')), 0);
        for (final example in examples) {
          final argv = (example as List).cast<String>();
          final label = argv.join(' ');
          expect(argv.first, name);
          expect(argv.last, '--cached');
          expect(seen.add(label), isTrue, reason: label);
          expect(help.toString(), contains('sjxufe $label'));
          expect(table[name]!.cachedModeFor(parseCliArgs(argv)),
              CliCachedMode.readOnly, reason: label);
          final out = StringBuffer();
          final err = StringBuffer();
          final code = await runCli([...argv, '--data-dir', dir.path, '--json'],
              out: out, err: err);
          final response = jsonDecode(out.toString()) as Map;
          if (code != 0) {
            expect(response['error']['code'], anyOf('not_logged_in', 'cache_miss'),
                reason: label);
          } else {
            expect(response['ok'], isTrue, reason: label);
          }
        }
      }
    }, createHttpClient: (_) => fail('Offline example attempted network'));
    expect(seen, hasLength(15));
    expect(seen, containsAll(['avatar show --cached', 'read-credit rules --cached',
      'course-selection credit-gap --cached', 'library-sync clear --cached']));
  });

  test('section queries agree with the full catalog and settings keys', () async {
    final dir = await Directory.systemTemp.createTemp('sjxufe-discovery-');
    addTearDown(() => dir.delete(recursive: true));
    Future<Map<String, dynamic>> sections([String? id]) => HttpOverrides.runZoned(
      () => _discover(
        ['settings', 'sections', ?id, '--cached'],
        dataDir: dir.path,
      ),
      createHttpClient: (_) => fail('Settings discovery attempted network'),
    );
    final all = await sections();
    final keys = <String>{};
    for (final section in all['sections'] as List) {
      final id = section['id'] as String;
      final single = await sections(id);
      expect(single, containsPair('entries', section['entries']), reason: id);
      final pageId = SettingsSection.values.byName(id).desktopPageId;
      final argv = ['settings', 'window', 'history', 'open', pageId];
      expect(section['desktopOpen'], {
        'pageId': pageId,
        'argv': argv,
        'requiresRunningWindowsGui': true,
      });
      expect(single['desktopOpen'], section['desktopOpen'], reason: id);
      expect(settingsSectionHuman(SettingsSection.values.byName(id)),
          contains('sjxufe ${argv.join(' ')}（需运行中的 Windows 应用）'));
      for (final entry in section['entries'] as List) {
        final usage = entry['usage'] as String;
        if (usage.startsWith('sjxufe settings set ')) {
          keys.add(usage.split(' ')[3]);
        }
      }
    }
    final usage = (await _discover(['help', 'settings']))['usage'] as String;
    final block = usage.split('keys: ').last.split('values:').first.trim();
    expect(keys, isNotEmpty);
    expect(keys, unorderedEquals(block.split(RegExp(r'[,\s]+'))));
  });

  test('appearance lists Windows commands with the host requirement', () {
    const prefix = 'sjxufe settings window ';
    const commands = {
      '${prefix}status': 'read',
      '${prefix}minimize': 'write',
      '${prefix}maximize': 'write',
      '${prefix}restore': 'write',
      '${prefix}hide': 'write',
      '${prefix}show': 'write',
      '${prefix}toggle-maximize': 'write',
      '${prefix}close': 'write',
      '${prefix}quit --force': 'write',
      '${prefix}history': 'read',
      '${prefix}history back': 'write',
      '${prefix}history forward': 'write',
      '${prefix}history go ID': 'write',
      '${prefix}history open PAGE_ID': 'write',
      '${prefix}history open-service SERVICE_ID': 'write',
    };
    final json = settingsSectionJson(SettingsSection.appearance);
    final entries = (json['entries'] as List).cast<Map<String, Object?>>();
    expect(
      entries.where((entry) => (entry['usage'] as String).startsWith(prefix)),
      [
        for (final command in commands.entries)
          {
            'kind': command.value,
            'usage': command.key,
            'requiresRunningWindowsGui': true,
          },
      ],
    );

    final human = settingsSectionHuman(SettingsSection.appearance);
    for (final usage in commands.keys) {
      expect(human.split('\n'), contains('  $usage（需运行中的 Windows 应用）'));
    }
  });

  test('public query lists the direct default building preference write', () {
    expect(
      settingsSectionJson(SettingsSection.publicQuery)['entries'],
      contains(equals({
        'kind': 'write',
        'usage': 'sjxufe settings set public_query_default_building JSON|none',
      })),
    );
  });

  test('AI tool-round choices cover the GUI slider and help names its default', () async {
    final entries = settingsSectionJson(SettingsSection.aiAssistant)['entries'] as List;
    final slider = entries.singleWhere(
      (entry) => entry['usage'] == 'sjxufe settings set ai_max_tool_rounds VALUE',
    );
    expect(slider['choices'], [
      for (var n = kAiMinToolRounds; n <= kAiMaxToolRoundsLimit; n++)
        {'value': '$n', 'label': '$n 轮'},
    ]);
    final help = await _discover(['help', 'settings']);
    expect(help['usage'], contains('ai_max_tool_rounds $kAiMinToolRounds..$kAiMaxToolRoundsLimit '
        '(integer, default $kAiDefaultMaxToolRounds)'));
  });

  test('human settings list shows each preset under its own command in JSON order', () {
    for (final section in SettingsSection.values) {
      final lines = settingsSectionHuman(section).split('\n');
      for (final entry in settingsSectionJson(section)['entries'] as List) {
        final choices = entry['choices'] as List?;
        if (choices == null) continue;
        final usage = entry['usage'] as String;
        final start = lines.indexWhere((line) => line.startsWith('  $usage'));
        expect(start, isNonNegative, reason: usage);
        final block = lines.skip(start + 1).takeWhile((line) => line.startsWith('    '));
        expect(block, [
          if (entry['title'] != null) '    ${entry['title']}：${entry['note']}',
          for (final choice in choices) '    ${choice['value']}：${choice['label']}',
        ], reason: usage);
      }
    }
  });

  test('notice push discovery shares static platform notes and picker with the GUI', () {
    const section = SettingsSection.chaoxingNotice;
    final data = settingsSectionJson(section);
    final human = settingsSectionHuman(section);
    expect(data['intervalPicker'], {
      'title': ChaoxingNoticePushGuide.intervalTitle,
      'note': ChaoxingNoticePushGuide.intervalNote,
    });
    expect(human, contains(ChaoxingNoticePushGuide.intervalNote));
    final guidance = data['platformGuidance'] as Map;
    expect(guidance['common'], contains(contains('不补推历史通知')));
    expect(guidance['desktop'], contains(contains('关掉 App 就收不到')));
    expect(guidance['android'], contains(contains('系统后台任务')));
    for (final lines in guidance.values) {
      for (final line in lines as List) {
        expect(human, contains(line));
      }
    }
  });

  test('cloud sync help and catalog show account selection for cached clear', () {
    const usage = 'sjxufe library-sync clear --cached [--account ID]';
    expect(LibrarySyncCommand().usage, contains(usage));
    expect(
      settingsSectionJson(SettingsSection.cloudSync)['entries'],
      contains(equals({'kind': 'preview', 'usage': usage})),
    );
  });
}
