import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/network/cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_sign_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';

const _course = ChaoxingCourse(courseId: 'course-example', classId: 'class-example',
  cpi: 'example', name: '示例课程');

Map<String, dynamic> _row(int index, {Object? userStatus = 1,
  Object? activityStatus = 2, String name = '', Object? otherId = 0,
  Object? submitted = '2026-10-08 18:26:25', Object? started = '2026-10-08 18:20:00.0'}) => {
  'activeid': 1700000000000 + index, 'activeType': 2, 'name': name,
  'other_id': otherId, 'userStatus': userStatus, 'status': activityStatus,
  'submittime': submitted, 'starttime': started,
  'creatorName': '同学甲', 'createUid': 'synthetic-creator',
  'createxxuid': 'synthetic-creator', 'attendid': 'example-attendance',
  'updatetime': 1700000000000,
};

Map<String, dynamic> _payload(List<dynamic> rows, {Object? total, Object? pageNum = 1}) => {
  'result': 1, 'data': {'total': total ?? rows.length, 'pageSize': 9999,
    'page': 1, 'pageNum': pageNum, 'list': rows},
};

ChaoxingSession _session({String? cookie = '_uid=synthetic-user'}) => ChaoxingSession(
  jar: SessionCookieJar()..absorb(Uri.https(ChaoxingEndpoints.signHost),
    [if (cookie != null) '$cookie; Domain=.chaoxing.com; Path=/']),
);

class _Adapter implements HttpClientAdapter {
  _Adapter(this.body, {this.statusCode = 200, this.location});
  final Object? body;
  final int statusCode;
  final String? location;
  final calls = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture) async {
    calls.add(options);
    return ResponseBody.fromString(body is String ? body as String : jsonEncode(body),
      statusCode, headers: {
        Headers.contentTypeHeader: ['application/json'],
        if (location != null) 'location': [location!],
      });
  }
  @override
  void close({bool force = false}) {}
}

ChaoxingSignRemoteDataSource _source(_Adapter adapter) => ChaoxingSignRemoteDataSource(
  ChaoxingHttpClient(Dio()..httpClientAdapter = adapter, minRequestInterval: Duration.zero));

List<ChaoxingSign> _parse(Object? payload) => parseChaoxingSignStatistics(payload,
  courseId: _course.courseId, classId: _course.classId, courseName: _course.name);

void main() {
  test('统计列表单个GET批量给已签/请假/未知/公假，参数和Cookie来自当前会话', () async {
    final adapter = _Adapter(_payload([
      _row(1, name: '课堂签到甲'), _row(2, userStatus: 4, otherId: 2),
      _row(3, userStatus: null, otherId: 3), _row(4, userStatus: 12, otherId: 4),
      _row(5, userStatus: 0),
    ]));
    final signs = await _source(adapter).signsOf(_session(), _course);
    expect(signs, hasLength(5));
    final byId = {for (final sign in signs) sign.activeId: sign};
    expect(byId['1700000000001']!.status, ChaoxingSignStatus.signed);
    expect(byId['1700000000001']!.signedAt, DateTime(2026, 10, 8, 18, 26, 25));
    expect(byId['1700000000002']!.status, ChaoxingSignStatus.leave);
    expect(byId['1700000000002']!.signedAt, isNull);
    expect(byId['1700000000003']!.status, ChaoxingSignStatus.absentNotParticipating);
    expect(byId['1700000000003']!.statusLoaded, isTrue);
    expect(byId['1700000000004']!.status, ChaoxingSignStatus.publicLeave);
    expect(byId['1700000000004']!.signedAt, isNull);
    expect(byId['1700000000005']!.status, ChaoxingSignStatus.absentNotParticipating);
    expect(signs.where((s) => s.status.isAbsent), hasLength(2));
    expect(signs.where((s) => !s.statusLoaded), isEmpty);
    expect(signs.every((s) => s.courseId == _course.courseId && s.classId == _course.classId), isTrue);
    expect(signs.every((s) => s.endAt == null && s.attendCount == 0), isTrue);
    expect(signs.every((s) => !s.isOpenAt(DateTime(2030))), isTrue,
      reason: '活动已结束但统计不提供结束时刻，不得永久进行中');
    expect(adapter.calls, hasLength(1));
    final request = adapter.calls.single;
    expect(request.method, 'GET');
    expect(request.uri.path, ChaoxingEndpoints.signStatisticsListPath);
    expect(request.uri.host, ChaoxingEndpoints.signHost);
    expect(request.queryParameters, {
      'classId': _course.classId, 'courseId': _course.courseId, 'puid': 'synthetic-user',
      'pageSize': 9999, 'duid': '', 'denc': '',
    });
    expect(request.headers['Cookie'], contains('_uid=synthetic-user'));
    final referer = Uri.parse('${request.headers['Referer']}');
    expect(referer.path, ChaoxingEndpoints.signStatisticsPagePath);
    expect(referer.queryParameters['puid'], 'synthetic-user');
    expect(referer.queryParameters['courseId'], _course.courseId);
    expect(referer.queryParameters['classId'], _course.classId);
  });

  test('姓名空缺使用other_id，缺失个人userStatus按统计页默认缺勤未参与', () {
    final signs = _parse(_payload([
      _row(1, name: '原名优先', otherId: 2),
      _row(2, otherId: 2), _row(3, otherId: 3), _row(4, otherId: 4),
      {..._row(5, activityStatus: 1)..remove('userStatus')},
    ]));
    final byId = {for (final sign in signs) sign.activeId: sign};
    expect(byId['1700000000001']!.typeName, '原名优先');
    expect(byId['1700000000002']!.typeName, '二维码签到');
    expect(byId['1700000000003']!.typeName, '手势签到');
    expect(byId['1700000000004']!.typeName, '位置签到');
    expect(byId['1700000000005']!.typeName, '签到');
    expect(byId['1700000000005']!.statusLoaded, isTrue);
    expect(byId['1700000000005']!.status, ChaoxingSignStatus.absentNotParticipating);
  });

  test('统计页状态字典包括公假，空值是缺勤未参与，未知码保持未知', () {
    const expected = {0: ChaoxingSignStatus.unsigned, 1: ChaoxingSignStatus.signed,
      2: ChaoxingSignStatus.proxy, 4: ChaoxingSignStatus.leave,
      5: ChaoxingSignStatus.absent, 7: ChaoxingSignStatus.sickLeave,
      8: ChaoxingSignStatus.personalLeave, 9: ChaoxingSignStatus.late,
      10: ChaoxingSignStatus.earlyLeave, 11: ChaoxingSignStatus.expired,
      12: ChaoxingSignStatus.publicLeave};
    for (final entry in expected.entries) {
      expect(ChaoxingSignStatus.fromCode(entry.key), entry.value);
      expect(ChaoxingSignStatus.fromCode('${entry.key}'), entry.value);
    }
    for (final empty in [null, false, 0, '0', '']) {
      expect(ChaoxingSignStatus.fromStatisticsCode(empty),
        ChaoxingSignStatus.absentNotParticipating);
      expect(ChaoxingSignStatus.fromStatisticsCode(empty).label, '缺勤(未参与)');
    }
    for (final bad in [99, 'bad', true, 1.2, double.nan, double.infinity]) {
      expect(ChaoxingSignStatus.fromStatisticsCode(bad), ChaoxingSignStatus.unknown);
    }
    for (final bad in [null, '', 99, 'bad', false, 1.2, double.nan, double.infinity]) {
      expect(ChaoxingSignStatus.fromCode(bad), ChaoxingSignStatus.unknown);
    }
    expect(ChaoxingSignStatus.publicLeave.label, '公假');
    expect(ChaoxingSignStatus.fromText('公假'), ChaoxingSignStatus.publicLeave);
  });

  test('签到时间只保留明确参与状态的有效时间，哨兵/无效日期保持null', () {
    for (final status in [1, 2, 9, 10]) {
      expect(_parse(_payload([_row(1, userStatus: status)])).single.signedAt, isNotNull);
      for (final invalid in [null, '', '0', 0, '1970-01-01 00:00:00',
        '2026-02-30 18:00:00', '2026-10-08 24:00:00', 'bad']) {
        final sign = _parse(_payload([_row(1, userStatus: status, submitted: invalid)])).single;
        expect(sign.signedAt, isNull, reason: '$status / $invalid');
      }
    }
    for (final status in [null, 0, 4, 5, 7, 8, 11, 12, 99]) {
      expect(_parse(_payload([_row(1, userStatus: status)])).single.signedAt, isNull);
    }
    expect(_parse(_payload([_row(1, started: null)])).single.startAt, isNull);
  });

  test('活动状态2关闭、1开放但未来开始不开放；未知沿用原有时间语义', () {
    final now = DateTime(2026, 10, 8, 18, 30);
    final past = now.subtract(const Duration(hours: 1));
    final future = now.add(const Duration(hours: 1));
    ChaoxingSign sign({int? status, DateTime? start, DateTime? end}) => ChaoxingSign(
      activeId: '1700000000001', courseId: 'example', activityStatus: status,
      startAt: start, endAt: end);
    expect(sign(status: 2, start: past).isOpenAt(now), isFalse);
    expect(sign(status: 2, end: future).isOpenAt(now), isFalse);
    expect(sign(status: 1, start: future).isOpenAt(now), isFalse);
    expect(sign(status: 1, start: past).isOpenAt(now), isTrue);
    expect(sign(status: 1).isOpenAt(now), isTrue);
    expect(sign(start: past).isOpenAt(now), isTrue);
    expect(sign(end: past).isOpenAt(now), isFalse);
    expect(sign(status: 0, start: past).isOpenAt(now), isTrue);
    expect(sign(status: 99).isOpenAt(now), isFalse);
  });

  test('新模型往返保留活动状态和公假，旧缓存无字段仍可读', () {
    final sign = _parse(_payload([_row(1, userStatus: 12)])).single;
    final restored = ChaoxingSign.fromJson(sign.toJson());
    expect(restored.activityStatus, 2);
    expect(restored.status, ChaoxingSignStatus.publicLeave);
    expect(restored.statusLoaded, isTrue);
    expect(restored.copyWith(typeName: '新名称').activityStatus, 2);
    expect(restored.copyWith(activityStatus: 1).activityStatus, 1);
    final old = ChaoxingSign.fromJson({'activeId': 'example', 'courseId': 'c',
      'status': 'signed', 'statusLoaded': true, 'startAt': '2026-10-08T18:20:00'});
    expect(old.activityStatus, isNull);
    expect(old.isOpenAt(DateTime(2026, 10, 8, 19)), isTrue);
    for (final invalid in ['bad', false, {}, 1.5]) {
      expect(ChaoxingSign.fromJson({'activityStatus': invalid}).activityStatus, isNull);
    }
  });

  test('旧activeList解析保留兼容，统计坏条稳健跳过', () {
    expect(parseChaoxingSigns({'data': {'endList': [{
      'activeType': 2, 'id': 'example', 'name': '原清单', 'userStatus': null,
    }]}}, courseId: 'c', courseName: '示例').single.statusLoaded, isFalse);
    expect(_parse(null), isEmpty);
    expect(_parse({'data': {'list': 'bad'}}), isEmpty);
    final signs = _parse(_payload([null, 1, {}, _row(1),
      {..._row(2), 'activeType': 3}, {..._row(3), 'activeid': ''},
      {..._row(4), 'activeid': 'not-an-id'}, _row(1)]));
    expect(signs, hasLength(1));
  });

  test('空列表total0是合法的一请求结果', () async {
    for (final pageNum in [0, 1]) {
      final adapter = _Adapter(_payload([], pageNum: pageNum));
      expect(await _source(adapter).signsOf(_session(), _course), isEmpty);
      expect(adapter.calls, hasLength(1));
    }
  });

  test('缺UID先失败且零请求，host隔离Cookie不能当用户标识', () async {
    for (final session in [_session(cookie: null), _session(cookie: '_uid='),
      ChaoxingSession(jar: SessionCookieJar()..absorb(Uri.https('other.example'),
        ['_uid=unrelated-user; Path=/']))]) {
      final adapter = _Adapter(_payload([]));
      await expectLater(_source(adapter).signsOf(session, _course),
        throwsA(isA<ChaoxingSessionExpiredException>()));
      expect(adapter.calls, isEmpty);
    }
  });

  test('UID/uid旧Cookie别名仍动态读取', () async {
    for (final name in ['UID', 'uid']) {
      final adapter = _Adapter(_payload([]));
      await _source(adapter).signsOf(_session(cookie: '$name=example-$name'), _course);
      expect(adapter.calls.single.queryParameters['puid'], 'example-$name');
    }
  });

  test('失败/非法schema不能伪装为空且异常不回显ID或响应正文', () async {
    final invalid = [null, '<html>example-sensitive-body</html>',
      {'result': 0, 'msg': 'example-sensitive-body'},
      {'result': true, 'data': {'list': [], 'total': 0}},
      {'result': 1, 'data': {}}, {'result': 1, 'data': {'list': {}, 'total': 0}},
      {'result': 1, 'data': {'list': []}}, _payload([], total: -1),
      _payload([], total: 0.5), _payload([], pageNum: 'bad'),
      {'result': 1, 'data': {'list': [], 'total': 0, 'page': 2}},
    ];
    for (final body in invalid) {
      final adapter = _Adapter(body);
      await expectLater(_source(adapter).signsOf(_session(), _course), throwsA(
        isA<ChaoxingPageException>().having((e) => e.toString(), 'redacted message',
          allOf(isNot(contains('example-sensitive-body')), isNot(contains('synthetic-user')),
            isNot(contains(_course.courseId)), isNot(contains(_course.classId))))));
      expect(adapter.calls, hasLength(1));
    }
    final httpFailure = _Adapter(_payload([]), statusCode: 500);
    await expectLater(_source(httpFailure).signsOf(_session(), _course),
      throwsA(isA<ChaoxingPageException>()));
  });

  test('total截断/pageNum多页/坏条/重复活动拒绝不完整结果且不自动追加请求', () async {
    for (final body in [_payload([_row(1)], total: 5),
      _payload([_row(1)], pageNum: 2), _payload([_row(1)], total: 0),
      _payload([_row(1), null]), _payload([_row(1), _row(1)]),
      _payload([{..._row(1), 'activeType': 3}])]) {
      final adapter = _Adapter(body);
      await expectLater(_source(adapter).signsOf(_session(), _course),
        throwsA(isA<ChaoxingPageException>()));
      expect(adapter.calls, hasLength(1));
    }
  });

  test('风控/登录失效保留专门异常并不跟跳或补发其它资料请求', () async {
    final challenge = _Adapter('【9010】请输入图片中的验证码', statusCode: 202);
    await expectLater(_source(challenge).signsOf(_session(), _course),
      throwsA(isA<ChaoxingChallengedException>()));
    expect(challenge.calls, hasLength(1));
    final redirect = _Adapter('', statusCode: 302,
      location: 'https://passport2.chaoxing.com/login');
    await expectLater(_source(redirect).signsOf(_session(), _course),
      throwsA(isA<ChaoxingSessionExpiredException>()));
    expect(redirect.calls, hasLength(1));
    final login = _Adapter('<html>用户登录</html>');
    await expectLater(_source(login).signsOf(_session(), _course),
      throwsA(isA<ChaoxingSessionExpiredException>()));
  });
}
