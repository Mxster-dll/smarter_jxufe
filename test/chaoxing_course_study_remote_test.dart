import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/network/cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';

typedef _Reply = ({int status, String body});

class _Adapter implements HttpClientAdapter {
  _Adapter(this.route);
  final _Reply Function(RequestOptions) route;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final reply = route(options);
    return ResponseBody.fromString(reply.body, reply.status,
        headers: {Headers.contentTypeHeader: [
          reply.body.trimLeft().startsWith('{')
              ? Headers.jsonContentType
              : 'text/html; charset=utf-8',
        ]});
  }

  @override
  void close({bool force = false}) {}
}

const _course = ChaoxingCourse(
  courseId: 'course-example', classId: 'class-example',
  cpi: 'cpi-example', name: '示例课程',
);
const _page = '''
<input type="hidden" id="pEnc" value="synthetic-penc"/>
<input type="hidden" id="contextPath" value="/stat2"/>
<div class="waterfall_cell"><div class="title"><h2>章节任务点</h2></div></div>
''';

Map<String, Object?> _json(Object? data) => {'status': true, 'data': data};

_SessionFixture _fixture({required bool failCards}) {
  final adapter = _Adapter((request) {
    final path = request.uri.path;
    if (path == ChaoxingEndpoints.moocChapterPath) {
      return (status: 200, body: '<input id="enc" value="synthetic-stuenc"/>');
    }
    if (path == ChaoxingEndpoints.studyRecordPath) {
      return (status: 200, body: _page);
    }
    if (path == '/stat2/study-data/job' && !failCards) {
      return (status: 200, body: jsonEncode(_json({'job': 7, 'publishJobNum': 10})));
    }
    if (path == '/stat2/study-data/weekPv' && !failCards) {
      return (status: 200, body: jsonEncode(_json({
        'counts': [1, 0, 2], 'dates': ['10-01', '10-02', '10-03'],
      })));
    }
    if (path == '/stat2/study-data/point' && !failCards) {
      return (status: 200, body: jsonEncode({'points': 12, 'activeLimit': 20}));
    }
    if (path == '/stat2/study-data/sign' && !failCards) {
      return (status: 200, body: jsonEncode({'attendanceCount': 3, 'allCount': 4}));
    }
    if (path.startsWith('/stat2/study-data/')) {
      return (status: 403, body: '<html>permission denied</html>');
    }
    return (status: 404, body: 'not found');
  });
  final dio = Dio()..httpClientAdapter = adapter;
  final jar = SessionCookieJar()
    ..absorb(Uri.https(ChaoxingEndpoints.mooc2AnsHost),
        ['UID=synthetic-user; Domain=.chaoxing.com; Path=/']);
  return _SessionFixture(
    adapter,
    ChaoxingMoocRemoteDataSource(
        ChaoxingHttpClient(dio, minRequestInterval: Duration.zero)),
    ChaoxingSession(jar: jar),
  );
}

class _SessionFixture {
  const _SessionFixture(this.adapter, this.source, this.session);
  final _Adapter adapter;
  final ChaoxingMoocRemoteDataSource source;
  final ChaoxingSession session;
}

void main() {
  test('学习记录按页面contextPath请求真实XHR并使用实际页面Referer', () async {
    final fixture = _fixture(failCards: false);
    final study = await fixture.source.courseStudy(fixture.session, _course);

    expect(study.cards.map((card) => card.title),
        ['章节任务点', '在线学习', '课程积分', '签到']);
    expect(study.cards.first.metrics.first.display, '7 个');
    expect(study.cards[1].series, [1, 0, 2]);
    expect(study.cards[2].metrics.first.display, '12 分');
    expect(study.cards.last.metrics.first.display, '3 次');
    expect(study.cards.every((card) => card.metrics.isNotEmpty), isTrue);

    final xhrs = fixture.adapter.requests
        .where((request) => request.uri.path.startsWith('/stat2/study-data/'))
        .toList();
    expect(xhrs, hasLength(4));
    expect(xhrs.map((request) => request.uri.path.split('/').last).toSet(),
        {'job', 'weekPv', 'point', 'sign'});
    expect(xhrs.every((request) =>
        request.headers['Referer'].toString().contains('/study-data/index?')),
        isTrue);
    expect(xhrs.every((request) => request.method == 'GET'
        ? request.uri.queryParameters['pEnc'] == 'synthetic-penc'
        : (request.data as Map)['pEnc'] == 'synthetic-penc'), isTrue);
    expect(fixture.adapter.requests.first.uri.path,
        ChaoxingEndpoints.moocChapterPath);
    expect(fixture.adapter.requests[1].uri.path,
        ChaoxingEndpoints.studyRecordPath);
  });

  test('统计XHR全403时拒绝将服务端空占位卡伪装成学习数据', () async {
    final fixture = _fixture(failCards: true);
    await expectLater(fixture.source.courseStudy(fixture.session, _course),
        throwsA(isA<ChaoxingPageException>()));
    expect(fixture.adapter.requests.where((request) =>
        request.uri.path.startsWith('/stat2/study-data/')), hasLength(4));
  });
}
