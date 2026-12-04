import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter({this.gateOpen = true});

  final bool gateOpen;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = switch (options.uri.path) {
      ChaoxingEndpoints.moocWorkGatePath => gateOpen
          ? '{"status":0,"standardEnc":"dddddddddddddddddddddddddddddddd"}'
          : '{"status":1,"finishStandard":75}',
      ChaoxingEndpoints.moocCourseMiddlePath =>
        '<a data="/work/getAllWork?classId=class-1&courseId=course-1&enc=11111111111111111111111111111111&openc=22222222222222222222222222222222&cpi=cpi-1"></a>',
      ChaoxingEndpoints.moocWorkListPath => '''
        <script>var url = "doHomeWorkNew?x=1&enc=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa&openc=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";</script>
        <a class="inspectTask" data="work-1" data2="0" data3="0">作业</a>
        ''',
      ChaoxingEndpoints.moocWorkPaperPath => '''
        <div class="TiMu" data="question-1"><div class="Zy_TItle"><div class="fontLabel"><p>合成题干</p></div></div></div>
        ''',
      _ => 'not found',
    };
    final status = options.uri.path == ChaoxingEndpoints.moocWorkGatePath ||
            options.uri.path == ChaoxingEndpoints.moocCourseMiddlePath ||
            options.uri.path == ChaoxingEndpoints.moocWorkListPath ||
            options.uri.path == ChaoxingEndpoints.moocWorkPaperPath
        ? 200
        : 404;
    return ResponseBody.fromString(body, status, headers: {
      Headers.contentTypeHeader: [
        options.uri.path == ChaoxingEndpoints.moocWorkGatePath
            ? Headers.jsonContentType
            : 'text/html; charset=utf-8',
      ],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const course = ChaoxingCourse(
    courseId: 'course-1',
    classId: 'class-1',
    cpi: 'cpi-1',
    name: '合成课程',
  );
  const work = ChaoxingWork(
    workId: 'work-1',
    title: '合成作业',
    courseId: 'course-1',
    courseName: '合成课程',
    answerId: '0',
    redit: '0',
  );

  test('冷启动作业详情先从作业列表模板取得做题页签名', () async {
    final adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final source = ChaoxingMoocRemoteDataSource(
      ChaoxingHttpClient(dio, minRequestInterval: Duration.zero),
    );
    final session = ChaoxingSession(jar: SessionCookieJar());

    final paper = await source.workPaper(session, course: course, work: work);

    expect(paper.questions.single.stems, ['合成题干']);
    final listRequest = adapter.requests.singleWhere(
      (request) => request.uri.path == ChaoxingEndpoints.moocWorkListPath,
    );
    final paperRequest = adapter.requests.singleWhere(
      (request) => request.uri.path == ChaoxingEndpoints.moocWorkPaperPath,
    );
    expect(listRequest.uri.queryParameters['enc'], '11111111111111111111111111111111');
    expect(paperRequest.uri.queryParameters['enc'], 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    expect(paperRequest.uri.queryParameters['openc'], 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb');
    expect(adapter.requests.map((request) => request.uri.path), [
      ChaoxingEndpoints.moocWorkGatePath,
      ChaoxingEndpoints.moocCourseMiddlePath,
      ChaoxingEndpoints.moocWorkListPath,
      ChaoxingEndpoints.moocWorkPaperPath,
    ]);
  });

  test('题页未获放行时止于门控请求，不读取题目或题页附件', () async {
    final adapter = _Adapter(gateOpen: false);
    final dio = Dio()..httpClientAdapter = adapter;
    final source = ChaoxingMoocRemoteDataSource(
      ChaoxingHttpClient(dio, minRequestInterval: Duration.zero),
    );
    final session = ChaoxingSession(jar: SessionCookieJar());

    final paper = await source.workPaper(session, course: course, work: work);

    expect(paper.gate.open, isFalse);
    expect(paper.gate.finishStandard, 75);
    expect(paper.questions, isEmpty);
    expect(paper.attachments, isEmpty);
    expect(paper.attachmentFiles, isEmpty);
    expect(adapter.requests.single.uri.path, ChaoxingEndpoints.moocWorkGatePath);
  });
}
