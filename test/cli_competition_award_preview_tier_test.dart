import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/competition_award_commands.dart';
import 'package:smarter_jxufe/features/competition_award/domain/competition_catalog.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  late AppKernel kernel;
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('award-preview-tier-');
    addTearDown(() => root.delete(recursive: true));
    kernel = await AppKernel.open(dataDir: root.path);
    addTearDown(kernel.close);
    kernel.assetsDir = Directory('assets').absolute.path;
  });

  Future<Map<String, Object?>> preview(
    CompetitionClass klass, [
    Map<String, Object?> fields = const {},
  ]) async {
    final file = File.fromUri(root.uri.resolve('draft.json'));
    await file.writeAsString(
      jsonEncode({
        'competitionName': '合成竞赛',
        'klass': klass.name,
        'scope': 'national',
        ...fields,
      }),
    );
    final result = await CompetitionAwardCommand().run(
      CliRunContext(
        kernel: kernel,
        options: CliOptions(
          flags: {'values': file.path, 'cached': 'true'},
          positionals: ['competition-award', 'record', 'preview'],
        ),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );
    return result.data;
  }

  for (final klass in [CompetitionClass.ii, CompetitionClass.iv]) {
    test('omitted tier uses the GUI default for ${klass.name}', () async {
      final standard = await kernel.localCompetitionAwardStandard();
      final defaultTier = standard.recordTierFor(klass);
      expect(defaultTier, isNotEmpty);

      for (final date in [null, '2026-05-01']) {
        final fields = {if (date != null) 'date': date};
        final implicit = await preview(klass, fields);
        final explicit = await preview(klass, {
          ...fields,
          'tierLabel': defaultTier,
        });
        expect(implicit, explicit);
        expect(implicit['draft'], containsPair('tierLabel', defaultTier));
        if (date != null) {
          expect(implicit['draft'], containsPair('date', date));
        }
      }
    });
  }

  test('explicit invalid tiers are rejected', () async {
    for (final tier in ['', '不存在的等次']) {
      await expectLater(
        preview(CompetitionClass.ii, {'tierLabel': tier}),
        throwsA(isA<CliUsageException>()),
      );
    }
  });

  test('omission is rejected when the standard supplies no default', () async {
    kernel.assetsDir = root.path;
    await expectLater(
      preview(CompetitionClass.ii),
      throwsA(isA<CliUsageException>()),
    );
  });
}
