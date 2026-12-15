import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:smarter_jxufe/features/leave/data/datasources/leave_application_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/datasources/leave_remote_datasource.dart';
import 'package:smarter_jxufe/features/leave/data/leave_application_draft_store.dart';
import 'package:smarter_jxufe/features/leave/data/leave_material_compressor.dart';
import 'package:smarter_jxufe/features/leave/data/leave_proof_image.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_application.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';
import 'package:smarter_jxufe/features/leave/presentation/leave_date_range_dialog.dart';
import 'package:smarter_jxufe/features/leave/presentation/leave_flowchart_screen.dart';
import 'package:smarter_jxufe/features/leave/presentation/leave_process_lineage.dart';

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

/// 校方电子签章证明的真实形态是 **PDF 字节流**（不是 JSON），故单列一个适配器。
///
/// 存在的意义是让「非 PDF 响应必须被拒」这条守卫可测：只要有人把 HTML 错误页
/// 或 JSON 提示当证明交给查看页，这个适配器就能把它喂进去。
class _BinaryAdapter implements HttpClientAdapter {
  _BinaryAdapter(this.payload);

  final Uint8List payload;
  final List<RequestOptions> calls = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    return ResponseBody.fromBytes(
      payload,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/pdf'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// `%PDF-1.4` 开头的合成字节；只用来证明「按 PDF 判定」，不含任何真实内容。
final Uint8List _pdfBytes = Uint8List.fromList(<int>[
  0x25,
  0x50,
  0x44,
  0x46,
  0x2D,
  0x31,
  0x2E,
  0x34,
  0x0A,
]);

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
  'getUserInfoData': <dynamic>[fixture['platformProfile']],
  'checkAppAuth': <dynamic>[fixture['checkAppAuth']],
  'getRespData': <dynamic>[fixture['formDefaults']],
  'getForm': <dynamic>[fixture['formSchema']],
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
  sex: '男',
  className: '示例班',
  dormitory: '示例宿舍1栋101',
  mobile: '13800000001',
  parentPhone: '13800000002',
  operatorUserId: 'synthetic-user',
  nextOutNodeId: 'flow_1',
  nextTaskNodeId: 'usertask_1',
  actors: <LeaveActor>[_actor],
  uploadPolicy: LeaveUploadPolicy(
    accessKey: '00000000-0000-4000-8000-000000000001',
    extensions: <String>['jpg', 'jpeg', 'png', 'gif', 'bmp', 'psd', 'tif'],
    maxBytes: 20 * 1024 * 1024,
    maxFiles: 1,
  ),
);

LeaveDraft _validDraft({
  LeaveApplicationType type = LeaveApplicationType.personal,
  String classHours = '',
  bool promised = true,
  LeaveMaterial? material,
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
  material: material,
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
        'getUserInfoData',
        'checkAppAuth',
        'getRespData',
        'getForm',
        'publicInterfaceFlow',
        'publicInterfaceFlow',
      ]);
      expect(session.username, _account);
      expect(session.name, '同学甲');
      expect(session.departmentName, '示例学院', reason: '真提交取 organName');
      expect(session.departmentCode, '1143');
      expect(session.sex, '男');
      expect(session.className, '示例班');
      expect(session.dormitory, '示例宿舍1栋101');
      expect(session.mobile, '13800000001');
      expect(session.parentPhone, '13800000002');
      expect(session.uploadPolicy.maxBytes, 20 * 1024 * 1024);
      expect(session.uploadPolicy.maxFiles, 1);
      expect(session.uploadPolicy.extensions, contains('png'));
      expect(session.operatorUserId, 'synthetic-user');
      expect(session.nextOutNodeId, 'flow_1');
      expect(session.nextTaskNodeId, 'usertask_1');
      expect(session.actors, hasLength(1));
      expect(session.actors.single.name, '老师甲');
      expect(session.actors.single.group, '', reason: '真提交 nextActorGroup 为空串');

      final defaultsCall = adapter.calls[4];
      expect(defaultsCall.contentType, Headers.formUrlEncodedContentType);
      final defaultsBody = defaultsCall.data as Map<String, dynamic>;
      expect(defaultsBody['respIds'], 'NzEsNzMsOTgsOTksMTA2LDEyMSwxMjMsMTIy');

      final applyOuter = adapter.calls[6].data as Map<String, dynamic>;
      expect(applyOuter['dataMap'], isA<String>());
      final applyInner = jsonDecode(applyOuter['dataMap'] as String) as Map;
      expect(applyInner['flowId'], '71');
      expect(applyInner['nodeId'], 'startevent_1');
      expect(
        applyInner['forwardUrl'],
        '/management/workFlow/instance/applyNewInstance.htm',
      );

      final selectorOuter = adapter.calls[7].data as Map<String, dynamic>;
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
      expect(adapter.calls, hasLength(7));
    });
  });

  group('材料上传', () {
    test('multipart 字段与真抓包一致，并保留三段 filePath 原串', () async {
      final adapter = _QueueAdapter(<String, List<dynamic>>{
        'upload': <dynamic>[application['upload']],
      });
      final material = await _source(adapter).uploadMaterial(
        session: _session,
        fileName: '示例材料.png',
        bytes: <int>[1, 2, 3, 4],
      );

      expect(material.fileName, '示例材料.png');
      expect(material.filePath.split('|'), hasLength(3));
      final form = adapter.calls.single.data as FormData;
      final fields = <String, String>{
        for (final entry in form.fields) entry.key: entry.value,
      };
      expect(fields['username'], _account);
      expect(fields['accessKey'], _session.uploadPolicy.accessKey);
      expect(fields['path'], '174');
      expect(fields['type'], '');
      expect(form.files.single.key, 'file');
      expect(form.files.single.value.filename, '示例材料.png');
    });

    test('不支持的格式在网络请求前拒绝', () async {
      final adapter = _QueueAdapter(<String, List<dynamic>>{});
      await expectLater(
        _source(adapter).uploadMaterial(
          session: _session,
          fileName: '材料.pdf',
          bytes: <int>[1],
        ),
        throwsA(isA<LeaveApiException>()),
      );
      expect(adapter.calls, isEmpty);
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

    test('任意请假类型都把上传 filePath 原串写入 leave_file', () async {
      final adapter = _QueueAdapter(<String, List<dynamic>>{
        'publicInterfaceFlow': <dynamic>[application['submit']],
      });
      const material = LeaveMaterial(
        fileName: '示例材料.png',
        filePath: '/synthetic/path.png|示例材料.png|synthetic.png',
        sizeBytes: 4,
      );
      await _source(adapter).submit(
        guid: _guid,
        session: _session,
        draft: _validDraft(material: material),
        actor: _actor,
      );
      final outer = adapter.calls.single.data as Map<String, dynamic>;
      final inner = jsonDecode(outer['dataMap'] as String) as Map;
      expect(inner['leave_file'], material.filePath);
    });

    test('官方四种类型齐全，只有病假强制要求材料', () {
      expect(LeaveApplicationType.values.map((type) => type.label), <String>[
        '事假',
        '病假',
        '课假',
        '疫情地区',
      ]);
      expect(
        _validDraft(type: LeaveApplicationType.sick).validate(),
        contains('病假需要上传请假材料'),
      );
      expect(
        _validDraft(type: LeaveApplicationType.epidemicArea).validate(),
        isNot(contains('病假需要上传请假材料')),
      );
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

    test('官方家长联系电话可包含多联系人，只要至少含一个合法手机号', () {
      final draft = LeaveDraft(
        type: LeaveApplicationType.personal,
        sex: '男',
        className: '示例班',
        dormitory: '示例宿舍',
        phone: '13800000001',
        parentPhone: '父亲 13800000002 / 母亲 13800000003',
        leavesNanchang: false,
        start: DateTime(2026, 1, 1),
        end: DateTime(2026, 1, 1),
        reason: '示例事由',
        promised: true,
      );
      expect(draft.validate(), isNot(contains('请填写正确的家长联系电话')));
    });

    test('未勾选承诺会拒绝', () {
      expect(_validDraft(promised: false).validate(), contains('请阅读并勾选请假承诺'));
    });
  });

  group('审批流程图', () {
    testWidgets('L11 生命史用真实审批记录并把末条操作追加为下一步', (tester) async {
      final approvals = <LeaveApprovalStep>[
        LeaveApprovalStep(
          actName: '学生申请请假',
          sequenceName: '交班主任审核',
          comment: '',
          assignName: '同学甲',
          assignDept: '示例学院',
          operTime: DateTime(2026, 1, 1),
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: LeaveProcessLineage(
            timeline: LeaveApprovalTimeline.loaded(approvals),
          )),
        ),
      );

      expect(find.text('学生申请请假'), findsOneWidget);
      expect(find.text('操作：交班主任审核'), findsOneWidget);
      expect(find.text('处理人：同学甲（示例学院）'), findsOneWidget);
      expect(find.text('下一步'), findsOneWidget);
      expect(find.text('交班主任审核'), findsOneWidget);
    });

    testWidgets('审批时间线区分流程结束、空记录和审批读取失败', (tester) async {
      Future<void> render(LeaveApprovalTimeline timeline) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: LeaveProcessLineage(timeline: timeline))),
      );
      await render(LeaveApprovalTimeline.loaded(const [
        LeaveApprovalStep(
          actName: '班主任审核', sequenceName: '结束流程', comment: '',
          assignName: '', assignDept: '', operTime: null,
        ),
      ]));
      expect(find.text('流程已结束'), findsOneWidget);
      expect(find.text('下一步'), findsNothing);

      await render(LeaveApprovalTimeline.loaded(const []));
      expect(find.text('暂未返回审批记录'), findsOneWidget);
      expect(find.text('流程已结束'), findsNothing);

      await render(const LeaveApprovalTimeline.unavailable());
      expect(find.text('未能读取审批记录'), findsOneWidget);
      expect(find.text('暂未返回审批记录'), findsNothing);
    });
  });

  testWidgets('独立多分支流程图保留原图主要节点、网关和缩放交互', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LeaveFlowchartScreen()));
    expect(tester.takeException(), isNull);
    for (final label in <String>[
      '请假流程图',
      '学生申请请假',
      '班主任审核',
      '申请人修改',
      '学院分团委审核',
      '学院副书记审核',
      '学院党委书记审核',
      '学工部（处）审核',
      '退回修改',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('条件分流'), findsNWidgets(3));
    final viewer = find.byType(InteractiveViewer);
    expect(
      find.descendant(of: viewer, matching: find.byIcon(Icons.close)),
      findsNWidgets(3),
    );
    final interactive = tester.widget<InteractiveViewer>(viewer);
    expect(interactive.panEnabled, isTrue);
    expect(interactive.scaleEnabled, isTrue);
    expect(interactive.minScale, lessThan(1));
    expect(interactive.maxScale, greaterThan(1));
  });

  group('日期范围与草稿', () {
    test('第一次点击建立单日范围，第二次点击扩展结束日期', () {
      final first = selectLeaveRangeDay(
        start: DateTime(2026, 1, 1),
        end: DateTime(2026, 1, 2),
        waitingForEnd: false,
        tapped: DateTime(2026, 2, 10),
      );
      expect(first.start, DateTime(2026, 2, 10));
      expect(first.end, DateTime(2026, 2, 10));
      expect(first.waitingForEnd, isTrue);

      final second = selectLeaveRangeDay(
        start: first.start,
        end: first.end,
        waitingForEnd: first.waitingForEnd,
        tapped: DateTime(2026, 2, 13),
      );
      expect(second.start, DateTime(2026, 2, 10));
      expect(second.end, DateTime(2026, 2, 13));
      expect(second.waitingForEnd, isFalse);

      final calendarSource = File(
        'lib/features/leave/presentation/leave_date_range_dialog.dart',
      ).readAsStringSync();
      expect(
        calendarSource,
        contains('color: selected ? scheme.primary : null'),
      );
      expect(calendarSource, contains('? scheme.onPrimary'));
      expect(
        calendarSource,
        isNot(contains("margin: const EdgeInsets.symmetric(vertical: 2)")),
      );
      expect(
        calendarSource,
        contains('left: roundLeft ? const Radius.circular(8)'),
      );
      expect(
        calendarSource,
        contains('right: roundRight ? const Radius.circular(8)'),
      );
    });

    test('最近草稿 JSON 往返保留类型、日期、内容与材料引用', () {
      const material = LeaveMaterial(
        fileName: '示例材料.png',
        filePath: '/synthetic/path.png|示例材料.png|synthetic.png',
        sizeBytes: 1234,
      );
      final original = LeaveSavedDraft(
        type: LeaveApplicationType.sick,
        leavesNanchang: true,
        start: DateTime(2026, 2, 10),
        end: DateTime(2026, 2, 13),
        reason: '示例事由',
        promised: true,
        classHours: '',
        material: material,
      );
      final restored = LeaveSavedDraft.fromJson(original.toJson());
      expect(restored.type, LeaveApplicationType.sick);
      expect(restored.start, original.start);
      expect(restored.end, original.end);
      expect(restored.reason, original.reason);
      expect(restored.material?.filePath, material.filePath);
    });
  });

  test('合成大图可在后台压到指定上限并生成 JPEG', () async {
    final image = img.Image(width: 900, height: 900);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        image.setPixelRgba(
          x,
          y,
          (x * 17 + y * 3) % 256,
          (x * 7 + y * 13) % 256,
          (x * 5 + y * 19) % 256,
          255,
        );
      }
    }
    final source = Uint8List.fromList(img.encodePng(image));
    final compressed = await compressLeaveMaterial(source, maxBytes: 120000);
    expect(compressed.bytes.length, lessThanOrEqualTo(120000));
    expect(compressed.extension, 'jpg');
  });

  group('官方请假证明（校方电子签章 PDF）', () {
    test('下载路径逐字照抄官方表单脚本，姓名与申请日期之间无分隔符', () {
      final path = LeaveRemoteDataSource.officialProofPath(
        wxUsername: '2202500001',
        instanceId: '7320960',
        name: '同学甲',
        applyDate: '2026年01月01日',
      );
      expect(
        path,
        '/signPdf/studentLeaveCertificate/2202500001/7320960/'
        '${Uri.encodeComponent('同学甲2026年01月01日申请的学生请假证明.pdf')}',
      );
      // 反例：加了分隔符就不再是官方那份文件。
      expect(path, isNot(contains('同学甲_2026')));
      expect(path, isNot(contains('同学甲-2026')));
    });

    test('只有审批同意才出具证明（官方 formId=199 的显示条件）', () {
      LeaveDetailInfo withStatus(String status) => LeaveDetailInfo(
        instanceId: 'i',
        statusName: status,
        leaveType: '事假',
        reason: 'r',
        leaveStart: '2026-01-01',
        leaveEnd: '2026-01-01',
        leaveDays: '1',
        appliedByName: '同学甲',
        appliedByUsername: '2202500001',
        deptName: '示例学院',
        className: '示例班',
        buildingDormitory: '示例宿舍',
        leaveNanchang: '否',
        classHours: '',
        myPhone: '13800000001',
        parentPhone: '13800000002',
        leaveFile: '',
        applyDate: '2026年01月01日',
        sex: '男',
      );
      expect(withStatus('同意').hasOfficialProof, isTrue);
      expect(withStatus('待审核').hasOfficialProof, isFalse);
      expect(withStatus('不同意').hasOfficialProof, isFalse);
    });

    test('★ BGRA→PNG 通道顺序正确：纯红像素编码后仍是纯红', () {
      // 通道顺序写错**不会报错，只会把红蓝对调**（签章多为红色），缩略图上极易漏过。
      // 左像素纯红、右像素纯蓝；若误按 RGBA 解析，下面两条断言会互换。
      final bgra = Uint8List.fromList(<int>[
        0, 0, 255, 255, // BGRA → 红
        255, 0, 0, 255, // BGRA → 蓝
      ]);
      final png = encodeBgraToPng(bgra, width: 2, height: 1);
      final decoded = img.decodePng(png);
      expect(decoded, isNotNull);
      final left = decoded!.getPixel(0, 0);
      final right = decoded.getPixel(1, 0);
      expect([left.r, left.g, left.b], <num>[255, 0, 0]);
      expect([right.r, right.g, right.b], <num>[0, 0, 255]);
    });

    test('像素数据不足 / 尺寸非法时当场拒绝，不产出错图', () {
      expect(
        () => encodeBgraToPng(Uint8List(7), width: 2, height: 1),
        throwsArgumentError,
      );
      expect(
        () => encodeBgraToPng(Uint8List(16), width: 0, height: 4),
        throwsArgumentError,
      );
    });

    test('拿到 %PDF 字节就返回原件，不做任何重新排版', () async {
      // 证明走 GET + bytes，与 JSON 队列适配器口径不同，故用专用假适配器。
      final dio = Dio()..httpClientAdapter = _BinaryAdapter(_pdfBytes);
      final proof =
          await LeaveRemoteDataSource(
            dio,
            secret: 'synthetic-test-secret',
          ).fetchOfficialProof(
            wxUsername: '2202500001',
            instanceId: '7320960',
            name: '同学甲',
            applyDate: '2026年01月01日',
          );

      expect(proof.bytes, _pdfBytes);
      expect(proof.fileName, '同学甲2026年01月01日申请的学生请假证明.pdf');
      expect(
        proof.sourceUrl,
        startsWith('https://wxcourse.jxufe.edu.cn/signPdf/'),
      );
    });

    test('学校还没盖章时给可执行的等待提示，绝不把 HTML 当证明', () async {
      final dio = Dio()
        ..httpClientAdapter = _BinaryAdapter(
          Uint8List.fromList('<html>未找到</html>'.codeUnits),
        );
      await expectLater(
        LeaveRemoteDataSource(
          dio,
          secret: 'synthetic-test-secret',
        ).fetchOfficialProof(
          wxUsername: '2202500001',
          instanceId: '7320960',
          name: '同学甲',
          applyDate: '2026年01月01日',
        ),
        throwsA(
          isA<LeaveApiException>().having(
            (error) => error.message,
            'message',
            allOf(contains('电子签章'), contains('5 分钟')),
          ),
        ),
      );
    });

    test('证明页渲染官方 PDF 并提供查看/复制/分享/导出，且不再自制图片', () {
      final proof = File(
        'lib/features/leave/presentation/leave_proof_screen.dart',
      ).readAsStringSync();
      final detail = File(
        'lib/features/leave/presentation/leave_detail_screen.dart',
      ).readAsStringSync();

      expect(proof, contains('PdfViewer.data('));
      expect(proof, contains("Key('leaveProofCopyLink')"));
      expect(proof, contains("Key('leaveProofShare')"));
      expect(proof, contains("Key('leaveProofExport')"));
      // 导出两个形态：PDF 原件与图片 PNG，图片走同一份 PDF 渲染。
      expect(proof, contains("Key('leaveProofExportPdf')"));
      expect(proof, contains("Key('leaveProofExportImage')"));
      expect(proof, contains('AppKernel.instance.buildLeaveProofExport('));
      expect(proof, contains('LeaveProofFormat.png'));
      expect(proof, contains('LeaveProofFormat.pdf'));
      // 自制证明的痕迹必须消失：不再截图、不再拼证明卡。
      expect(proof, isNot(contains('RepaintBoundary(')));
      expect(proof, isNot(contains('ui.ImageByteFormat.png')));
      expect(proof, isNot(contains('LeaveProofCard')));
      expect(proof, isNot(contains('不替代学校或学院出具的盖章证明')));
      // 入口按「同意」判据显示。
      expect(detail, contains('bundle.info.hasOfficialProof'));
      expect(detail, contains("Key('leaveProofOpen')"));
    });
  });

  test('页面源码保留二次确认、单飞和结果未知锁定', () {
    final source = File(
      'lib/features/leave/presentation/leave_application_screen.dart',
    ).readAsStringSync();
    expect(source, contains("Key('leaveApplicationConfirm')"));
    expect(source, contains("Key('leaveDateRange')"));
    expect(source, contains('showLeaveDateRangeDialog('));
    expect(source, contains("Key('leaveType\${type.name}')"));
    expect(source, contains('AppSegmentedControl<LeaveApplicationType>'));
    expect(source, contains('for (final type in LeaveApplicationType.values)'));
    expect(source, isNot(contains('Wrap(')));
    expect(
      source,
      isNot(contains('DropdownButtonFormField<LeaveApplicationType>')),
    );
    expect(source, contains("Key('leaveMaterialUpload')"));
    expect(source, contains("Key('leaveMaterialPreview')"));
    expect(source, contains("Key('leaveMaterialCompress')"));
    expect(source, contains("Key('leaveCompressedPreview')"));
    expect(source, contains('_showLargeImagePreview('));
    expect(source, contains("Key('leaveDraftKeep')"));
    expect(source, contains("Key('leaveDraftNew')"));
    expect(source, isNot(contains('以上信息由智慧江财官方表单自动填入')));
    expect(source, isNot(contains('单张不超过')));
    expect(source, contains('_submitting || _uploading || _resultUnknown'));
    expect(source, contains('AppKernel.leaveSubmissionRules.review('));
    expect(source, contains('LeaveSubmissionConfirmation.warning'));
    expect(
      LeaveSubmissionConfirmation.warning,
      contains('提交后无法在本功能中撤回'),
    );
    expect(source, contains('上次提交结果未知，已锁定再次提交'));
  });
}
