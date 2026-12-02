import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/platform/file_share.dart';
import 'package:smarter_jxufe/core/network/cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_attachment_downloader.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_attachment_screen.dart';

void main() {
  test('通知图片只接受 HTTPS 学习通受信任地址并确认响应是位图', () async {
    expect(ChaoxingNoticeRemoteDataSource.noticeImageUri(
      '/upload/notice.png?token=synthetic#preview',
    )?.toString(), 'https://notice.chaoxing.com/upload/notice.png?token=synthetic');
    for (final value in [
      'https://outside.example.invalid/image.png',
      'https://files.chaoxing.com.example.invalid/image.png',
      '//files.chaoxing.com@outside.example.invalid/image.png',
      'javascript:alert(1)',
      'https://files.chaoxing.com:8443/image.png',
    ]) {
      expect(ChaoxingNoticeRemoteDataSource.noticeImageUri(value), isNull, reason: value);
    }

    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/r+8AAAAASUVORK5CYII=',
    );
    final adapter = _AttachmentAdapter((_) => ResponseBody.fromBytes(png, 200,
      headers: {Headers.contentTypeHeader: ['application/octet-stream']}));
    final http = ChaoxingHttpClient(Dio()..httpClientAdapter = adapter,
      minRequestInterval: Duration.zero);
    final source = ChaoxingNoticeRemoteDataSource(http);
    final session = ChaoxingSession(jar: SessionCookieJar());
    final uri = ChaoxingNoticeRemoteDataSource.noticeImageUri('/upload/notice')!;
    final file = await source.downloadImage(session, uri);
    expect(file.fileName, '学习通通知图片.png');
    expect(file.mimeType, 'image/png');
    expect(file.bytes, png);
    expect(adapter.calls.single.headers['Referer'], 'https://notice.chaoxing.com/pc/notice');

    adapter.onRequest = (_) => ResponseBody.fromString(
      '<html><a href="https://d0.cldisk.com/download/notice">包装页</a></html>', 200,
      headers: {Headers.contentTypeHeader: ['image/png']});
    adapter.calls.clear();
    await expectLater(source.downloadImage(session, uri), throwsA(isA<ChaoxingPageException>()));
    expect(adapter.calls, hasLength(1), reason: '不是位图，不跟随 HTML 内的链接');

    adapter.onRequest = (_) => ResponseBody.fromString('', 302, headers: {
      'location': ['https://outside.example.invalid/image.png'],
    });
    adapter.calls.clear();
    await expectLater(source.downloadImage(session, uri), throwsA(isA<ChaoxingPageException>()));
    expect(adapter.calls, hasLength(1), reason: '不向外域发送第二个请求');
  });

  test('下载沿用Chaoxing Cookie；拒绝非HTTPS/非受信任主机和不安全重定向', () async {
    final jar = SessionCookieJar()
      ..absorb(Uri.parse('https://i.chaoxing.com'), const [
        'UID=synthetic-user; Domain=.chaoxing.com; Path=/',
      ]);
    final adapter = _AttachmentAdapter((_) => ResponseBody.fromString(
      'file bytes', 200,
      headers: {Headers.contentTypeHeader: ['application/pdf']},
    ));
    final http = ChaoxingHttpClient(Dio()..httpClientAdapter = adapter,
      minRequestInterval: Duration.zero);
    final downloader = ChaoxingAttachmentDownloader(http);
    final session = ChaoxingSession(jar: jar);

    final file = await downloader.download(
      session: session,
      url: 'https://files.chaoxing.com/path/sample.pdf',
      fileName: r'..\\unsafe:sample.pdf',
      referer: 'https://mooc1.chaoxing.com/work/paper',
    );
    expect(file.fileName, 'unsafe_sample.pdf');
    expect(file.mimeType, 'application/pdf');
    expect(utf8.decode(file.bytes), 'file bytes');
    expect(adapter.calls, hasLength(1));
    expect(adapter.calls.single.headers['Cookie'], isNull,
      reason: 'CDN下载不转发Chaoxing Cookie');

    adapter.onRequest = (_) => ResponseBody.fromString(
      'same origin', 200,
      headers: {Headers.contentTypeHeader: ['application/pdf']},
    );
    adapter.calls.clear();
    await downloader.download(
      session: session,
      url: 'https://mooc1.chaoxing.com/workAttach/sample.pdf',
      fileName: 'sample.pdf',
      referer: 'https://mooc1.chaoxing.com/work/paper',
    );
    expect(adapter.calls.single.headers['Cookie'], contains('UID=synthetic-user'));

    adapter.calls.clear();
    await downloader.download(
      session: session,
      url: 'https://files.chaoxing.com/workAttach/sample.ppt',
      fileName: 'sample.ppt',
      referer: 'https://mooc1.chaoxing.com/work/paper',
      allowTrustedChaoxingCookie: true,
    );
    expect(adapter.calls.single.headers['Cookie'], contains('UID=synthetic-user'),
      reason: '受信任的超星子域文件主机可使用域级会话 Cookie');

    adapter.onRequest = (_) => ResponseBody.fromString(
      'external CDN bytes', 200,
      headers: {Headers.contentTypeHeader: ['application/octet-stream']},
    );
    adapter.calls.clear();
    await downloader.download(
      session: session,
      url: 'https://d0.cldisk.com/workAttach/sample.ppt',
      fileName: 'sample.ppt',
      referer: 'https://mooc1.chaoxing.com/work/paper',
      allowTrustedChaoxingCookie: true,
    );
    expect(adapter.calls.single.headers['Cookie'], isNull,
      reason: '外部文件域仍不得接收超星 Cookie');
    expect(adapter.calls.single.headers['Referer'],
      'https://mooc1.chaoxing.com/work/paper',
      reason: '外部文件域不带 Cookie，但仍要携带作业页 Referer');

    adapter.onRequest = (_) => ResponseBody.fromString('', 302, headers: {
      Headers.contentTypeHeader: ['text/plain'],
      'location': ['https://untrusted.example/file.pdf'],
    });
    adapter.calls.clear();
    await expectLater(downloader.download(
      session: session,
      url: 'https://files.chaoxing.com/redirect',
      fileName: 'sample.pdf',
      referer: 'https://notice.chaoxing.com/pc/notice/x/detail',
    ), throwsA(isA<ChaoxingPageException>()));
    expect(adapter.calls, hasLength(1), reason: '校验跳转目标后不向外域发送第二个请求');

    adapter.calls.clear();
    await expectLater(downloader.download(
      session: session,
      url: 'http://files.chaoxing.com/insecure.pdf',
      fileName: 'sample.pdf',
      referer: 'https://notice.chaoxing.com/',
    ), throwsA(isA<ChaoxingPageException>()));
    expect(adapter.calls, isEmpty);
  });

  test('HTTP 200 的通用 HTML 错误页不能作为可打开附件保存', () async {
    final adapter = _AttachmentAdapter((_) => ResponseBody.fromString(
      '<!doctype html><html><head><title>文件暂不可用</title></head>'
      '<body>请稍后重试</body></html>',
      200,
      headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
    ));
    final downloader = ChaoxingAttachmentDownloader(ChaoxingHttpClient(
      Dio()..httpClientAdapter = adapter,
      minRequestInterval: Duration.zero,
    ));

    await expectLater(downloader.download(
      session: ChaoxingSession(jar: SessionCookieJar()),
      url: 'https://files.chaoxing.com/path/assignment.pdf',
      fileName: 'assignment.pdf',
      referer: 'https://mooc1.chaoxing.com/work/paper',
    ), throwsA(isA<ChaoxingPageException>()));
  });

  test('真正的 HTML 附件仍可下载', () async {
    final adapter = _AttachmentAdapter((_) => ResponseBody.fromString(
      '<!doctype html><html><body>课程资料</body></html>',
      200,
      headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
    ));
    final downloader = ChaoxingAttachmentDownloader(ChaoxingHttpClient(
      Dio()..httpClientAdapter = adapter,
      minRequestInterval: Duration.zero,
    ));

    final file = await downloader.download(
      session: ChaoxingSession(jar: SessionCookieJar()),
      url: 'https://files.chaoxing.com/path/lesson.html',
      fileName: 'lesson.html',
      referer: 'https://mooc1.chaoxing.com/work/paper',
    );
    expect(file.fileName, 'lesson.html');
    expect(file.mimeType, 'text/html');
  });

  test('mooc1 HTML 包装页跟随唯一 cldisk 下载链接且不转发 Cookie', () async {
    final oleHeader = Uint8List.fromList([
      0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1,
    ]);
    final adapter = _AttachmentAdapter((options) {
      if (options.uri.host == 'mooc1.chaoxing.com') {
        return ResponseBody.fromString(
          '<!doctype html><html><body><a href="https://d0.cldisk.com/download?opaque=synthetic">下载</a></body></html>',
          200,
          headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
        );
      }
      return ResponseBody.fromBytes(
        oleHeader,
        200,
        headers: {Headers.contentTypeHeader: ['application/octet-stream']},
      );
    });
    final downloader = ChaoxingAttachmentDownloader(ChaoxingHttpClient(
      Dio()..httpClientAdapter = adapter,
      minRequestInterval: Duration.zero,
    ));
    final session = ChaoxingSession(jar: SessionCookieJar()
      ..absorb(Uri.parse('https://i.chaoxing.com'), const [
        'UID=synthetic-user; Domain=.chaoxing.com; Path=/',
      ]));
    const referer = 'https://mooc1.chaoxing.com/work/paper';

    final file = await downloader.download(
      session: session,
      url: 'https://mooc1.chaoxing.com/workAttach/download?opaque=assignment',
      fileName: 'presentation.ppt',
      referer: referer,
    );

    expect(file.bytes, oleHeader);
    expect(file.mimeType, 'application/vnd.ms-powerpoint');
    expect(adapter.calls, hasLength(2));
    expect(adapter.calls[1].uri.toString(),
      'https://d0.cldisk.com/download?opaque=synthetic');
    expect(adapter.calls[1].headers['Cookie'], isNull);
    expect(adapter.calls[1].headers['Referer'], referer);
  });

  testWidgets('附件页只在用户点击时读取，桌面保存后可打开', (tester) async {
    var reads = 0;
    var saves = 0;
    var opens = 0;
    await tester.pumpWidget(MaterialApp(home: ChaoxingAttachmentScreen(
      title: '样例讲义.pdf',
      load: () async {
        reads++;
        return ChaoxingAttachmentFile(
          fileName: '样例讲义.pdf', mimeType: 'application/pdf',
          bytes: Uint8List.fromList([1, 2, 3, 4]),
        );
      },
      save: (file) async {
        saves++;
        expect(file.fileName, '样例讲义.pdf');
        return const FileShareResult(savedPath: 'C:/Downloads/样例讲义.pdf');
      },
      openLocalFile: (path) async {
        opens++;
        expect(path, 'C:/Downloads/样例讲义.pdf');
        return true;
      },
    )));
    await tester.pumpAndSettle();
    expect(reads, 0, reason: '打开附件信息页本身不下载');
    expect(find.byKey(const Key('chaoxingAttachmentDownload')), findsOneWidget);

    await tester.tap(find.byKey(const Key('chaoxingAttachmentDownload')));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(saves, 1);
    expect(find.textContaining('已保存到下载目录'), findsOneWidget);

    await tester.tap(find.text('打开').last);
    await tester.pumpAndSettle();
    expect(opens, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('图片附件点击查看后在应用内预览', (tester) async {
    var reads = 0;
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/r+8AAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(MaterialApp(home: ChaoxingAttachmentScreen(
      title: '样例图.png',
      load: () async {
        reads++;
        return ChaoxingAttachmentFile(
          fileName: '样例图.png', mimeType: 'image/png',
          bytes: Uint8List.fromList(png),
        );
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chaoxingAttachmentPreview')));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.byKey(const Key('chaoxingAttachmentImagePreview')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('下载失败有清晰反馈，且不留下伪成功文件', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ChaoxingAttachmentScreen(
      title: '附件.pdf',
      load: () async => throw ChaoxingPageException('fixture failure'),
      save: (_) async => throw StateError('must not save'),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chaoxingAttachmentDownload')));
    await tester.pumpAndSettle();
    expect(find.text('fixture failure'), findsOneWidget);
    expect(find.text('下载失败'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _AttachmentAdapter implements HttpClientAdapter {
  _AttachmentAdapter(this.onRequest);
  ResponseBody Function(RequestOptions options) onRequest;
  final List<RequestOptions> calls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add(options);
    return onRequest(options);
  }

  @override
  void close({bool force = false}) {}
}
