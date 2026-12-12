import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _Kernel extends Fake implements AppKernel {
  _Kernel(this.settings);

  AiSettings settings;

  @override
  Future<AiSettings> aiSettings() async => settings;

  @override
  Future<AiSettings> updateAiSettings(
    AiSettings Function(AiSettings) apply,
  ) async {
    settings = apply(settings);
    return settings;
  }
}

void main() {
  test(
    'confirmed AI profile deletion reports target and effective successor',
    () async {
      const primary = AiConfig(
        id: 'primary',
        name: 'Primary',
        presetId: 'custom',
        baseUrl: 'https://models.example.invalid',
        model: 'synthetic-model',
      );
      final secondary = primary.copyWith(id: 'secondary', name: 'Secondary');
      final kernel = _Kernel(
        AiSettings(profiles: [primary, secondary], activeId: 'stale-id'),
      );
      final command = AiCommand();
      Future<CliCommandResult> run(String action, Map<String, String> flags) =>
          command.run(
            CliRunContext(
              kernel: kernel,
              options: CliOptions(
                flags: flags,
                positionals: ['ai', action, primary.id],
              ),
              verbose: false,
              diagnostics: StringBuffer(),
            ),
          );

      final preview = await run('delete-preview', const {'cached': 'true'});
      expect(preview.data['nextActiveProfileId'], secondary.id);
      expect(preview.data.containsKey('deletedProfileId'), isFalse);

      final result = await run('delete', const {'force': 'true'});
      expect(result.data['deletedProfileId'], primary.id);
      expect(
        result.data['activeProfileId'],
        preview.data['nextActiveProfileId'],
      );
      expect(kernel.settings.profiles.map((profile) => profile.id), [
        secondary.id,
      ]);
    },
  );
}
