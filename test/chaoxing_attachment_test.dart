import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/platform/file_share.dart';
import 'package:smarter_jxufe/core/network/cookie_jar.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_attachment_downloader.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_attachment_screen.dart';

void main() {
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
    expect(find.text('附件没能读取，请检查学习通登录状态或稍后重试。'), findsOneWidget);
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
