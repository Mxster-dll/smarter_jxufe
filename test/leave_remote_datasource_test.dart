import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_providers.dart';

class _FixtureAdapter implements HttpClientAdapter {
  _FixtureAdapter(this.responses);

  final Map<String, dynamic> responses;
  final List<RequestOptions> calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    dynamic body;
    for (final entry in responses.entries) {
      if (options.uri.toString().endsWith(entry.key)) {
        body = entry.value;
        break;
      }
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _fixture() {
  final file = File('test/fixtures/leave/captured_protocol.json');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

LeaveRemoteDataSource _source(_FixtureAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  return LeaveRemoteDataSource(dio, secret: 'synthetic-test-secret');
}

void main() {
  final fixture = _fixture();

  group('真实抓包协议回放（2026-10-15，全部为合成值）', () {
    test('共享签名密钥已随包内置，有效 GUID 不再报构建缺密钥', () {
      expect(leavePreconditionError(null), contains('未配置平台标识'));
      expect(leavePreconditionError('   '), contains('未配置平台标识'));
      expect(
        leavePreconditionError('00000000-0000-4000-8000-000000000000'),
        isNull,
      );
    });

    test('列表请求使用真实 pageSize=10、空 id/code，并解析数字字符串', () async {
      final adapter = _FixtureAdapter(<String, dynamic>{
        '/interface/api/interface/getCurrentActHandProcessFlow':
            fixture['listResponse'],
      });
      final records = await _source(adapter).fetchList(
        guid: '00000000-0000-4000-8000-000000000000',
        wxUsername: '2202500001',
      );

      expect(records, hasLength(2));
      expect(records.first.instanceId, 'leave-instance-001');
      expect(records.first.inProgress, isTrue);
      expect(records.first.formTitle, '示例事假');
      expect(records.last.statusFlag, 100);
      expect(records.last.endedAt, isNotNull);

      final data = adapter.calls.single.data as Map<String, dynamic>;
      final expected = fixture['listRequest'] as Map<String, dynamic>;
      for (final key in expected.keys) {
        expect(data[key], expected[key], reason: '请求字段 $key 必须与真抓包一致');
      }
      expect(data['id'], '');
      expect(data['code'], '');
      expect(data['pageSize'], 10);
      expect(data['appid'], '1590716335264');
      expect(data['username'], '00000000-0000-4000-8000-000000000000');
      expect(
        data['bn_sign'],
        isA<String>().having((v) => v.length, 'length', 32),
      );
    });

    test('详情按真实 result.result.result 三层结构解包', () async {
      final adapter = _FixtureAdapter(<String, dynamic>{
        '/interface/api/interface/getApplicationForLeaveInfo':
            fixture['detailResponse'],
      });
      final detail = await _source(adapter).fetchDetail(
        guid: '00000000-0000-4000-8000-000000000000',
        wxUsername: '2202500001',
        instanceId: 'leave-instance-001',
      );

      expect(detail.leaveType, '事假');
      expect(detail.reason, '示例事由');
      expect(detail.appliedByName, '同学甲');
      expect(detail.leaveDays, '2');
    });

    test('审批历史兼容数字与字符串时间戳并按时间正序', () async {
      final adapter = _FixtureAdapter(<String, dynamic>{
        '/interface/api/interface/getHiProcessCommentsFlow':
            fixture['approvalResponse'],
      });
      final approvals = await _source(adapter).fetchApprovals(
        guid: '00000000-0000-4000-8000-000000000000',
        wxUsername: '2202500001',
        instanceId: 'leave-instance-001',
      );

      expect(approvals, hasLength(2));
      expect(approvals.first.actName, '学生申请请假');
      expect(approvals.last.assignName, '老师甲');
      expect(
        approvals.first.operTime!.isBefore(approvals.last.operTime!),
        isTrue,
      );
    });

    test('内层 statusCode 非 200 时拒绝把错误页当空列表', () async {
      final adapter = _FixtureAdapter(<String, dynamic>{
        '/interface/api/interface/getCurrentActHandProcessFlow':
            <String, dynamic>{
              'code': 1,
              'result': <String, dynamic>{
                'statusCode': 500,
                'message': '流程服务异常',
              },
            },
      });

      await expectLater(
        _source(adapter).fetchList(
          guid: '00000000-0000-4000-8000-000000000000',
          wxUsername: '2202500001',
        ),
        throwsA(
          isA<LeaveApiException>().having(
            (e) => e.message,
            'message',
            contains('statusCode 500'),
          ),
        ),
      );
    });

    test('写接口证据只固化协议，不在 App 中暴露未经验证的提交入口', () {
      final shape = fixture['submitRequestShape'] as Map<String, dynamic>;
      final response = fixture['submitResponse'] as Map<String, dynamic>;
      final result = response['result'] as Map<String, dynamic>;

      expect(shape['flowId'], '96');
      expect(shape['nextOutNodeId'], 'flow_1');
      expect(shape['nextTaskNodeId'], 'usertask_1');
      expect(shape['curTaskNodeId'], 'startevent_1');
      expect(
        shape['forwardUrl'],
        '/management/workFlow/instance/submitInstance.htm',
      );
      expect(shape['formKeys'], contains('leave_promise'));
      expect(response['code'], 1);
      expect(result['statusCode'], 200);
      expect(result['message'], '操作成功');
    });
  });
}
