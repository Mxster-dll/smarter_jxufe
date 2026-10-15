import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';

class _QueueAdapter implements HttpClientAdapter {
  _QueueAdapter(this.responses);

  final Map<String, List<dynamic>> responses;
  final List<RequestOptions> calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    final endpoint = options.uri.pathSegments.last;
    final queue = responses[endpoint];
    if (queue == null || queue.isEmpty) {
      throw StateError('No fake response for $endpoint');
    }
    final next = queue.removeAt(0);
    if (next is DioException) throw next;
    return ResponseBody.fromString(
      jsonEncode(next),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/leave/$name').readAsStringSync())
        as Map<String, dynamic>;

LeaveApplicationRemoteDataSource _source(_QueueAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  return LeaveApplicationRemoteDataSource(dio, secret: 'synthetic-test-secret');
}

Map<String, List<dynamic>> _prepareResponses(
  Map<String, dynamic> fixture,
) => <String, List<dynamic>>{
  'verifyInitiationPermission': <dynamic>[fixture['permission']],
  'getFlowUserInfo': <dynamic>[fixture['flowUser']],
  'publicInterfaceFlow': <dynamic>[fixture['applyNew'], fixture['selector']],
};

const _guid = '00000000-0000-4000-8000-000000000000';
const _account = '2202500001';
const _actor = LeaveActor(username: 'teacher001', name: '老师甲');
const _session = LeaveApplicationSession(
  username: _account,
  name: '同学甲',
  departmentName: '示例学院',
  departmentCode: '1143',
  mobile: '13800000001',
  operatorUserId: 'synthetic-user',
  nextOutNodeId: 'flow_1',
  nextTaskNodeId: 'usertask_1',
  actors: <LeaveActor>[_actor],
);

LeaveDraft _validDraft({
  LeaveApplicationType type = LeaveApplicationType.personal,
  String classHours = '',
  bool promised = true,
}) => LeaveDraft(
  type: type,
  sex: '男',
  className: '示例班',
  dormitory: '示例宿舍1栋101',
  phone: '13800000001',
  parentPhone: '13800000002',
  leavesNanchang: true,
  start: DateTime(2026, 1, 1),
  end: DateTime(2026, 1, 2),
  reason: '示例事由',
  promised: promised,
  classHours: classHours,
);

void main() {
  final application = _fixture('application_protocol.json');
  final captured = _fixture('captured_protocol.json');

  group('流程准备', () {
    test('按真实顺序完成权限、身份、路由和班主任 selector', () async {
      final adapter = _QueueAdapter(_prepareResponses(application));
      final session = await _source(
        adapter,
      ).prepareApplication(guid: _guid, wxUsername: _account);

      expect(adapter.calls.map((call) => call.uri.pathSegments.last), <String>[
        'verifyInitiationPermission',
        'getFlowUserInfo',
        'publicInterfaceFlow',
        'publicInterfaceFlow',
      ]);
      expect(session.username, _account);
      expect(session.name, '同学甲');
      expect(session.departmentName, '示例学院', reason: '真提交取 organName');
      expect(session.departmentCode, '1143');
      expect(session.operatorUserId, 'synthetic-user');
      expect(session.nextOutNodeId, 'flow_1');
      expect(session.nextTaskNodeId, 'usertask_1');
      expect(session.actors, hasLength(1));
      expect(session.actors.single.name, '老师甲');
      expect(session.actors.single.group, '', reason: '真提交 nextActorGroup 为空串');

      final applyOuter = adapter.calls[2].data as Map<String, dynamic>;
      expect(applyOuter['dataMap'], isA<String>());
      final applyInner = jsonDecode(applyOuter['dataMap'] as String) as Map;
      expect(applyInner['flowId'], '71');
      expect(applyInner['nodeId'], 'startevent_1');
      expect(
        applyInner['forwardUrl'],
        '/management/workFlow/instance/applyNewInstance.htm',
      );

      final selectorOuter = adapter.calls[3].data as Map<String, dynamic>;
      final selectorInner =
          jsonDecode(selectorOuter['dataMap'] as String) as Map;
      expect(selectorInner['jwtToken'], '');
      expect(selectorInner['accessKey'], _guid);
      expect(
        selectorInner['url'],
        'https://wxcourse.jxufe.cn/interface/api/interface/getHeadTeacher',
      );
    });

    test('流程首节点漂移时停止，不查询处理人', () async {
      final changed = jsonDecode(jsonEncode(application['applyNew'])) as Map;
      final result = changed['result'] as Map;
      final routes = result['nextRouteList'] as List;
      ((routes.single as Map)['sf'] as Map)['id'] = 'flow_changed';
      final responses = _prepareResponses(application);
      responses['publicInterfaceFlow'] = <dynamic>[
        changed,
        application['selector'],
      ];
      final adapter = _QueueAdapter(responses);

      await expectLater(
        _source(adapter).prepareApplication(guid: _guid, wxUsername: _account),
        throwsA(
          isA<LeaveApiException>().having(
            (error) => error.message,
            'message',
            contains('首节点已变化'),
          ),
        ),
      );
      expect(adapter.calls, hasLength(3));
    });
  });

  group('提交', () {
    test('dataMap 是 JSON 字符串，路由与表单字段匹配真抓包', () async {
      final adapter = _QueueAdapter(<String, List<dynamic>>{
        'publicInterfaceFlow': <dynamic>[application['submit']],
      });
      final receipt = await _source(adapter).submit(
        guid: _guid,
        session: _session,
        draft: _validDraft(),
        actor: _actor,
      );

      expect(receipt.message, '操作成功');
      expect(adapter.calls, hasLength(1));
      final outer = adapter.calls.single.data as Map<String, dynamic>;
      expect(outer['dataMap'], isA<String>());
      expect(outer['appid'], '1617072114687');
      expect(outer['username'], _guid);
      expect(outer['bn_sign'], hasLength(32));

      final inner = jsonDecode(outer['dataMap'] as String) as Map;
      final capturedShape = captured['submitRequestShape'] as Map;
      expect(inner['flowId'], capturedShape['flowId']);
      expect(inner['nextOutNodeId'], capturedShape['nextOutNodeId']);
      expect(inner['nextTaskNodeId'], capturedShape['nextTaskNodeId']);
      expect(inner['curTaskNodeId'], capturedShape['curTaskNodeId']);
      expect(inner['forwardUrl'], capturedShape['forwardUrl']);
      for (final key in capturedShape['formKeys'] as List) {
        expect(inner.containsKey(key), isTrue, reason: '缺少真抓包表单字段 $key');
      }
      expect(inner['actorLookup.nextActorUsername'], 'teacher001');
      expect(inner['actorLookup.nextActorGroup'], '');
      expect(inner['apply_username'], _account);
      expect(inner['applyDeptCode'], '1143');
      expect(inner['leave_start'], '2026-01-01');
      expect(inner['leave_end'], '2026-01-02');
      expect(inner['leave_days'], '2');
      expect(inner['leave_nanchang'], '是');
      expect(inner['leave_promise'], '1');
      expect(inner['leave_file'], '');
    });

    test('课假必须有节次，事假不会残留课假字段', () async {
      expect(
        _validDraft(type: LeaveApplicationType.classLeave).validate(),
        contains('课假必须填写请假节次'),
      );
      final adapter = _QueueAdapter(<String, List<dynamic>>{
        'publicInterfaceFlow': <dynamic>[application['submit']],
      });
      await _source(adapter).submit(
        guid: _guid,
        session: _session,
        draft: _validDraft(classHours: '1,2'),
        actor: _actor,
      );
      final outer = adapter.calls.single.data as Map<String, dynamic>;
      final inner = jsonDecode(outer['dataMap'] as String) as Map;
      expect(inner['class_hours'], '');
      expect(inner['classHoursName'], '');
    });

    test('处理人不属于本次 session 时不发网络请求', () async {
      final adapter = _QueueAdapter(<String, List<dynamic>>{});
      await expectLater(
        _source(adapter).submit(
          guid: _guid,
          session: _session,
          draft: _validDraft(),
          actor: const LeaveActor(username: 'other', name: '其他老师'),
        ),
        throwsA(isA<LeaveApiException>()),
      );
      expect(adapter.calls, isEmpty);
    });

    test('POST 网络异常只发一次，并报告结果未知', () async {
      final options = RequestOptions(path: '/publicInterfaceFlow');
      final adapter = _QueueAdapter(<String, List<dynamic>>{
        'publicInterfaceFlow': <dynamic>[
          DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          ),
        ],
      });

      await expectLater(
        _source(adapter).submit(
          guid: _guid,
          session: _session,
          draft: _validDraft(),
          actor: _actor,
        ),
        throwsA(
          isA<LeaveSubmissionUnknownException>().having(
            (error) => error.message,
            'message',
            contains('请勿重复提交'),
          ),
        ),
      );
      expect(adapter.calls, hasLength(1));
    });
  });

  group('草稿校验', () {
    test('日期按首尾都计入，结束早于开始会拒绝', () {
      expect(_validDraft().days, 2);
      final invalid = LeaveDraft(
        type: LeaveApplicationType.personal,
        sex: '男',
        className: '示例班',
        dormitory: '示例宿舍',
        phone: '13800000001',
        parentPhone: '13800000002',
        leavesNanchang: false,
        start: DateTime(2026, 1, 2),
        end: DateTime(2026, 1, 1),
        reason: '示例事由',
        promised: true,
      );
      expect(invalid.validate(), contains('结束日期不能早于开始日期'));
    });

    test('未勾选承诺会拒绝', () {
      expect(_validDraft(promised: false).validate(), contains('请阅读并勾选请假承诺'));
    });
  });

  test('页面源码保留二次确认、单飞和结果未知锁定', () {
    final source = File(
      'lib/features/leave/presentation/leave_application_screen.dart',
    ).readAsStringSync();
    expect(source, contains("Key('leaveApplicationConfirm')"));
    expect(source, contains('_submitting || _resultUnknown'));
    expect(source, contains('提交后无法在本功能中撤回'));
    expect(source, contains('上次提交结果未知，已锁定再次提交'));
  });
}
