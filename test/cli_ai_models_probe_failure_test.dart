import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_commands.dart';
import 'package:smarter_jxufe/features/ai/data/ai_client.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _apiKey = 'synthetic-model-probe-key';
const _rawError = 'synthetic-provider-response';

void main() {
  for (final draft in [false, true]) {
    group(draft ? 'stdin config' : 'saved config', () {
      late HttpServer server;
      late int status;
      late List<String> paths;
      late String baseUrl;
      late Dio dio;

      setUp(() async {
        paths = [];
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        baseUrl = 'http://127.0.0.1:${server.port}/v1';
        dio = Dio();
        addTearDown(() => server.close(force: true));
        addTearDown(() => dio.close(force: true));
        server.listen((request) async {
          paths.add(request.uri.path);
          request.response
            ..statusCode = status
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode(
                status == 200
                    ? {
                        'data': [
                          {'id': 'live-model'},
                        ],
                      }
                    : {
                        'error': {'message': '$_rawError $_apiKey $baseUrl'},
                      },
              ),
            );
          await request.response.close();
        });
      });

      Future<CliCommandResult> run(String action, {bool cached = false}) {
        final profile = AiConfig(
          id: 'demo',
          name: 'Demo',
          presetId: 'openai',
          model: 'gpt-4o',
          baseUrl: baseUrl,
          apiKey: _apiKey,
        );
        return AiCommand().run(
          CliRunContext(
            kernel: _Kernel(AiClient(dio), draft ? null : profile),
            options: CliOptions(
              positionals: ['ai', action],
              flags: {if (draft) 'stdin': 'true', if (cached) 'cached': 'true'},
            ),
            verbose: false,
            diagnostics: StringBuffer(),
            readInputLine: draft
                ? () async => jsonEncode({
                    'presetId': profile.presetId,
                    'baseUrl': baseUrl,
                    'apiKey': _apiKey,
                  })
                : null,
          ),
        );
      }

      for (final (httpStatus, reason) in [
        (401, 'credentials'),
        (404, 'endpoint'),
      ]) {
        test(
          'HTTP $httpStatus preserves fallback and shares ai test diagnostics',
          () async {
            status = httpStatus;
            final result = await run('models');
            expect(result.data, containsPair('connected', false));
            expect(result.data, containsPair('probeFailure', reason));
            expect(result.data['models'], ['gpt-4o-mini', 'gpt-4o']);
            expect(result.meta, {'source': 'preset'});
            final hint = result.data['probeHint'] as String;
            expect(hint, isNotEmpty);
            expect(result.human, contains(hint));
            expect(
              '${jsonEncode(result.data)}\n${result.human}',
              allOf(
                isNot(contains(_apiKey)),
                isNot(contains(baseUrl)),
                isNot(contains(_rawError)),
              ),
            );
            await expectLater(
              run('test'),
              throwsA(
                isA<CliException>()
                    .having((e) => e.code, 'code', CliErrorCode.network)
                    .having((e) => e.details, 'details', {
                      'probeFailure': reason,
                    })
                    .having((e) => e.hint, 'hint', hint),
              ),
            );
            expect(paths, ['/v1/models', '/v1/models']);
          },
        );
      }

      test(
        'successful probe keeps live results and omits diagnostics',
        () async {
          status = 200;
          final result = await run('models');
          expect(result.data, containsPair('connected', true));
          expect(result.data['models'], contains('live-model'));
          expect(result.data, isNot(contains('probeFailure')));
          expect(result.data, isNot(contains('probeHint')));
          expect(result.meta, {'source': 'ai-network'});
          expect(paths, ['/v1/models']);
        },
      );

      test(
        'cached model list omits diagnostics and skips the server',
        () async {
          final result = await run('models', cached: true);
          expect(result.data, containsPair('connected', null));
          expect(result.data, isNot(contains('probeFailure')));
          expect(result.data, isNot(contains('probeHint')));
          expect(paths, isEmpty);
        },
      );
    });
  }
}

class _Kernel extends Fake implements AppKernel {
  _Kernel(this.aiClient, this.profile);

  @override
  final AiClient aiClient;
  final AiConfig? profile;

  @override
  Future<AiSettings> aiSettings() async {
    final saved = profile;
    if (saved == null) fail('Draft probe must not read saved settings');
    return AiSettings(profiles: [saved], activeId: saved.id);
  }
}
