import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/library_sync_commands.dart';
import 'package:smarter_jxufe/cli/commands/settings_section_catalog.dart';
import 'package:smarter_jxufe/design/settings_section.dart';

void main() {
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

  test('cloud sync help and catalog show account selection for cached clear', () {
    const usage = 'sjxufe library-sync clear --cached [--account ID]';
    expect(LibrarySyncCommand().usage, contains(usage));
    expect(
      settingsSectionJson(SettingsSection.cloudSync)['entries'],
      contains(equals({'kind': 'preview', 'usage': usage})),
    );
  });
}
