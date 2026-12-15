import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_saved_draft.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  const account = 'synthetic-leave-account';
  const instanceId = 'synthetic-leave-instance';
  late Directory dir;
  late List<String> requests;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sjx_leave_form_parity_');
    requests = [];
    addTearDown(() async {
      await AppKernel.current?.close();
      await dir.delete(recursive: true);
    });
  });

  Future<({int code, Map<String, dynamic> json})> cli(
    List<String> args, {
    String? status,
  }) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(
      ['leave', ...args, '--data-dir', dir.path, '--json'],
      now: DateTime(2028, 2, 29, 17, 35),
      out: out,
      err: err,
      openKernel: ({dataDir, account}) async {
        final kernel = await AppKernel.open(
          dataDir: dataDir,
          account: account,
          leaveSecretOverride: 'synthetic-secret',
        );
        if (status != null) {
          await kernel.setPlatformGuid('00000000-0000-4000-8000-000000000001');
        }
        kernel.leaveDio.interceptors
          ..clear()
          ..add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                final endpoint = options.uri.pathSegments.last;
                requests.add(endpoint);
                final payload = switch (endpoint) {
                  'getApplicationForLeaveInfo' when status != null => {
                    'result': {
                      'result': [
                        {'instanceId': instanceId, 'leave_status_name': status},
                      ],
                    },
                  },
                  'getHiProcessCommentsFlow' when status != null => {
                    'hiList': [
                      {'act_name': ''},
                      {'act_name': '班主任审核'},
                    ],
                  },
                  _ => null,
                };
                if (payload == null) {
                  handler.reject(DioException(requestOptions: options));
                  return;
                }
                handler.resolve(
                  Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {
                      'code': 1,
                      'result': {'statusCode': 200, ...payload},
                    },
                  ),
                );
              },
            ),
          );
        return kernel;
      },
    );
    expect(out.toString(), isNotEmpty, reason: err.toString());
    return (
      code: code,
      json: jsonDecode(out.toString()) as Map<String, dynamic>,
    );
  }

  test(
    'fresh preview exposes GUI defaults offline without opening a draft',
    () async {
      final preview = await cli([
        'draft',
        'preview',
        '--use-defaults',
        '--cached',
      ]);
      expect(preview.code, 0);
      expect(preview.json['meta']['account'], isNull);
      expect(preview.json['data'], {
        'values': {
          'type': 'personal',
          'leavesNanchang': false,
          'start': '2028-02-29',
          'end': '2028-02-29',
          'reason': '',
          'promised': false,
          'classHours': '',
        },
        'attachment': null,
        'typeOptions': [
          {'value': 'personal', 'label': '事假'},
          {'value': 'sick', 'label': '病假'},
          {'value': 'classLeave', 'label': '课假'},
          {'value': 'epidemicArea', 'label': '疫情地区'},
        ],
        'days': 1,
        'dateRange': {'firstDate': '2028-02-28', 'lastDate': '2029-02-28'},
      });
      expect(requests, isEmpty);
      expect(await dir.list().isEmpty, isTrue);
    },
  );

  test(
    'fresh preview ignores and preserves a saved draft and its attachment',
    () async {
      final kernel = await AppKernel.open(dataDir: dir.path);
      final saved = LeaveSavedDraft(
        type: LeaveApplicationType.sick,
        leavesNanchang: true,
        start: DateTime(2026, 12, 14),
        end: DateTime(2026, 12, 15),
        reason: '示例草稿',
        promised: true,
        classHours: '',
        material: const LeaveMaterial(
          fileName: 'example.jpg',
          filePath: 'synthetic-reference',
          sizeBytes: 10,
        ),
      );
      await (await kernel.leaveApplicationFlow(
        account: account,
      )).saveDraft(saved);
      await kernel.close();

      final preview = await cli(['draft', 'preview', '--use-defaults']);
      expect(preview.code, 0);
      expect(preview.json['data']['attachment'], isNull);
      expect(jsonEncode(preview.json), isNot(contains(saved.reason)));

      final conflict = await cli([
        'draft',
        'preview',
        '--use-defaults',
        '--values',
        'unused.json',
      ]);
      expect(conflict.code, CliErrorCode.usage.exitCode);
      expect(requests, isEmpty);

      final reopened = await AppKernel.open(dataDir: dir.path);
      final flow = await reopened.leaveApplicationFlow(account: account);
      expect(flow.readDraft()?.toJson(), saved.toJson());
    },
  );

  test(
    'CLI detail and approvals emit shared fallback labels beside raw values',
    () async {
      final detail = await cli([
        'detail',
        instanceId,
        '--with-approvals',
        '--account',
        account,
      ], status: '');
      expect(detail.code, 0);
      expect(detail.json['data']['detail']['statusName'], '');
      expect(detail.json['data']['detail']['displayStatus'], '办理中');
      expect(detail.json['data']['detail']['hasOfficialProof'], isFalse);
      final entries =
          detail.json['data']['approvals']['items'] as List<dynamic>;
      expect(entries.map((entry) => entry['actName']), ['', '班主任审核']);
      expect(entries.map((entry) => entry['displayActName']), [
        '审批节点',
        '班主任审核',
      ]);

      final approvals = await cli([
        'approvals',
        instanceId,
        '--account',
        account,
      ], status: '');
      expect(approvals.code, 0);
      expect(approvals.json['data']['items'], entries);

      final rejected = await cli([
        'detail',
        instanceId,
        '--account',
        account,
      ], status: '不同意');
      expect(rejected.code, 0);
      expect(rejected.json['data']['detail']['displayStatus'], '不同意');
      expect(rejected.json['data']['detail']['hasOfficialProof'], isFalse);
      expect(requests, [
        'getApplicationForLeaveInfo',
        'getHiProcessCommentsFlow',
        'getHiProcessCommentsFlow',
        'getApplicationForLeaveInfo',
      ]);
    },
  );
}
