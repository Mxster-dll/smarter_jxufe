import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/sites_commands.dart';
import 'package:smarter_jxufe/cli/external_url_opener.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _Launcher extends Fake implements Process {
  _Launcher(this.exitCode);

  @override
  final Future<int> exitCode;

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  Stream<List<int>> get stderr => const Stream.empty();
}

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
    expect(result.human, '已将网站地址交给系统启动器：${site.url}');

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
      startProcess: (program, args, {required mode}) async {
        executable = program;
        arguments = args;
        expect(mode, ProcessStartMode.detached);
        return _Launcher(Completer<int>().future);
      },
    );
    expect(executable, 'explorer.exe');
    expect(arguments, [uri.toString()]);

    await expectLater(
      openExternalUrl(
        Uri.parse('file:///C:/private.txt'),
        operatingSystem: 'windows',
        startProcess: (_, _, {required mode}) async =>
            throw StateError('Invalid URLs must not start a launcher'),
      ),
      throwsA(isA<CliUsageException>()),
    );
  });

  test('sites open reports a Linux launcher rejection as unavailable', () async {
    final command = SitesCommand(
      openExternal: (uri) => openExternalUrl(
        uri,
        operatingSystem: 'linux',
        startProcess: (program, args, {required mode}) async {
          expect(program, 'xdg-open');
          expect(args, [uri.toString()]);
          expect(mode, ProcessStartMode.normal);
          return _Launcher(Future.value(3));
        },
      ),
    );
    final url = (await kernel.findCampusSites()).sections.first.sites.first.url;
    await expectLater(
      command.run(context(['sites', 'open', url])),
      throwsA(isA<CliException>().having(
        (error) => error.code,
        'code',
        CliErrorCode.unavailable,
      )),
    );
  });

  for (final exitImmediately in [true, false]) {
    test('external URL handoff succeeds with immediate exit=$exitImmediately',
        () async {
      await openExternalUrl(
        Uri.parse('https://example.invalid/'),
        operatingSystem: 'linux',
        startProcess: (_, _, {required mode}) async => _Launcher(
          exitImmediately ? Future.value(0) : Completer<int>().future,
        ),
      );
    });
  }
}
