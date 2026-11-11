import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/network/cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';

import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';

const _course = ChaoxingCourse(courseId: 'course-example', classId: 'class-example',
  cpi: 'cpi-example', name: '示例课程');
const _root = '''
<input id="enc" value="synthetic-enc"><input id="t" value="42">
<input id="microTopicId" value="0"><input id="parent" value="">
<ul class="dataBody_td" type="afolder" id="folder-1" isdown="1"><li class="dataBody_name_stu"><a class="rename_title">课件</a></li></ul>
''';
const _folder = '''
<input id="enc" value="synthetic-enc"><input id="t" value="43">
<input id="microTopicId" value="0"><input id="parent" value="folder-1">
<ul class="dataBody_td" type="docx" id="file-1" isdown="1" objectId="object-1" url="">
<li class="dataBody_name_stu"><a class="rename_title">第一章.docx</a></li>
<li class="dataBody_size_stu">12 KB</li></ul>
<ul class="dataBody_td" type="pdf" id="locked-1" isdown="0"><li class="dataBody_name_stu"><a class="rename_title">不可下载.pdf</a></li></ul>
''';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.route);
  final ResponseBody Function(RequestOptions) route;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return route(options);
  }
  @override
  void close({bool force = false}) {}
}

void main() {
  test('解析资料行下载许可和文件ID；资料夹可进入且保留层级上下文', () async {
    final adapter = _Adapter((request) {
      if (request.uri.host == ChaoxingEndpoints.mooc2AnsHost &&
          request.uri.queryParameters['dataId'] == 'folder-1') {
        return ResponseBody.fromString(_folder, 200);
      }
      return ResponseBody.fromString(_root, 200);
    });
    final source = ChaoxingMoocRemoteDataSource(ChaoxingHttpClient(
      Dio()..httpClientAdapter = adapter, minRequestInterval: Duration.zero));
    final jar = SessionCookieJar()..absorb(Uri.https(ChaoxingEndpoints.moocHost),
      ['UID=synthetic-user; Domain=.chaoxing.com; Path=/']);
    final session = ChaoxingSession(jar: jar);
    final root = await source.courseMaterial(session, _course);
    expect(root.rows.single.isFolder, isTrue);
    expect(root.rows.single.canDownload, isFalse);
    final nested = await source.courseMaterial(session, _course,
      current: root, folder: root.rows.single);
    expect(nested.rows.first.dataId, 'file-1');
    expect(nested.rows.first.canDownload, isTrue);
    expect(nested.rows.last.canDownload, isFalse);
    final folderRequest = adapter.requests.last;
    expect(folderRequest.uri.queryParameters['parent'], '');
    expect(folderRequest.uri.queryParameters['dataId'], 'folder-1');
    expect(folderRequest.uri.queryParameters['enc'], 'synthetic-enc');
    expect(nested.parentIds, ['folder-1']);
  });

  test('资料下载使用官方downloadData并只向受信任Chaoxing子域带Cookie', () async {
    final adapter = _Adapter((request) {
      if (request.uri.host == ChaoxingEndpoints.materialDownloadHost) {
        return ResponseBody.fromBytes([1, 2, 3, 4], 200, headers: {
          Headers.contentTypeHeader: ['application/octet-stream'],
          'content-disposition': ["attachment; filename*=UTF-8''lesson.docx"],
        });
      }
      return ResponseBody.fromString(_root, 200);
    });
    final source = ChaoxingMoocRemoteDataSource(ChaoxingHttpClient(
      Dio()..httpClientAdapter = adapter, minRequestInterval: Duration.zero));
    final jar = SessionCookieJar()..absorb(Uri.https(ChaoxingEndpoints.moocHost),
      ['UID=synthetic-user; Domain=.chaoxing.com; Path=/']);
    final session = ChaoxingSession(jar: jar);
    final material = await source.courseMaterial(session, _course);
    final row = ChaoxingMaterialRow(name: '第一章.docx', dataId: 'file-1',
      type: 'docx', downloadAllowed: true);
    final file = await source.downloadCourseMaterial(session,
      course: _course, material: material, row: row);
    expect(file.bytes, [1, 2, 3, 4]);
    expect(file.fileName, 'lesson.docx');
    final request = adapter.requests.last;
    expect(request.uri.host, ChaoxingEndpoints.materialDownloadHost);
    expect(request.uri.path, ChaoxingEndpoints.materialDownloadPath);
    expect(request.uri.queryParameters, {
      'dataId': 'file-1', 'classId': _course.classId, 'cpi': _course.cpi,
      'courseId': _course.courseId, 'ut': 's',
    });
    expect(request.headers['Cookie'], contains('UID=synthetic-user'));
    expect(request.headers['Referer'], contains(ChaoxingEndpoints.mooc2AnsHost));
  });

  test('禁止未授权行下载并逐跳拒绝不受信任重定向', () async {
    final adapter = _Adapter((request) {
      if (request.uri.host == ChaoxingEndpoints.materialDownloadHost) {
        return ResponseBody.fromString('', 302, headers: {
          'location': ['https://outside.example/file'],
        });
      }
      return ResponseBody.fromString(_root, 200);
    });
    final http = ChaoxingHttpClient(Dio()..httpClientAdapter = adapter,
      minRequestInterval: Duration.zero);
    final source = ChaoxingMoocRemoteDataSource(http);
    final jar = SessionCookieJar()..absorb(Uri.https(ChaoxingEndpoints.moocHost),
      ['UID=synthetic-user; Domain=.chaoxing.com; Path=/']);
    final session = ChaoxingSession(jar: jar);
    final material = await source.courseMaterial(session, _course);
    await expectLater(source.downloadCourseMaterial(session, course: _course,
      material: material, row: const ChaoxingMaterialRow(dataId: 'locked',
        name: 'locked.pdf', type: 'pdf', downloadAllowed: false)),
      throwsA(isA<ChaoxingPageException>()));
    expect(adapter.requests.where((r) => r.uri.host == ChaoxingEndpoints.materialDownloadHost), isEmpty);
    await expectLater(source.downloadCourseMaterial(session, course: _course,
      material: material, row: const ChaoxingMaterialRow(dataId: 'file-1',
        name: 'lesson.pdf', type: 'pdf', downloadAllowed: true)),
      throwsA(isA<ChaoxingPageException>()));
    expect(adapter.requests.where((r) => r.uri.host == 'outside.example'), isEmpty);
  });
}
