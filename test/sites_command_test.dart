import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/sites_commands.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  late Directory tempDir;
  late AppKernel kernel;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sjxufe_sites_test');
    await AppKernel.open(dataDir: tempDir.path);
    kernel = AppKernel.instance;
  });

  tearDown(() async {
    await kernel.close();
    await tempDir.delete(recursive: true);
  });

  CliRunContext context(List<String> positionals) => CliRunContext(
    kernel: kernel,
    options: CliOptions(flags: const {}, positionals: positionals),
    verbose: false,
    diagnostics: StringBuffer(),
  );

  test('sites open only launches exact URLs from the shared site directory', () async {
    Uri? opened;
    final command = SitesCommand(openExternal: (uri) async {
      opened = uri;
    });
    final site = (await kernel.findCampusSites()).sections
        .expand((section) => section.sites)
        .first;

    final result = await command.run(context(['sites', 'open', site.url]));
    expect(opened, Uri.parse(site.url));
    expect(result.data, {'name': site.name, 'url': site.url, 'opened': true});

    opened = null;
    await expectLater(
      command.run(context(['sites', 'open', 'https://unlisted.invalid/'])),
      throwsA(isA<CliUsageException>()),
    );
    expect(opened, isNull);
  });

  test('sites open refuses offline mode before handing off to the browser', () async {
    var opened = false;
    final command = SitesCommand(openExternal: (_) async { opened = true; });
    final url = (await kernel.findCampusSites()).sections.first.sites.first.url;
    for (final flag in ['--cached', '--no-refresh']) {
      final out = StringBuffer();
      final code = await runCli(['sites', 'open', url, flag],
        commands: [command], out: out, err: StringBuffer(),
        openKernel: ({dataDir, account}) async => kernel,
      );
      expect(code, CliErrorCode.cacheMiss.exitCode, reason: out.toString());
      expect(opened, isFalse);
    }
  });

  test('external URL opener passes one URL argument without invoking a shell', () async {
    final uri = Uri.parse('https://example.invalid/path?q=hello%20world');
    String? executable;
    List<String>? arguments;
    await openExternalUrl(
      uri,
      operatingSystem: 'windows',
      startProcess: (program, args) async {
        executable = program;
        arguments = args;
      },
    );
    expect(executable, 'explorer.exe');
    expect(arguments, [uri.toString()]);

    await expectLater(
      openExternalUrl(
        Uri.parse('file:///C:/private.txt'),
        operatingSystem: 'windows',
        startProcess: (_, _) async {},
      ),
      throwsA(isA<CliUsageException>()),
    );
  });
}
