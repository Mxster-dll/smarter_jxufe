import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/cli/commands/cxstar_text.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

class _Books implements HttpClientAdapter {
  final paths = <String>[];
  bool shared = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    final path = request.uri.path;
    paths.add('${request.method} $path');
    final response = switch (path) {
      '/api/user' =>
        shared
            ? '{"userName":"IPUSER_TEST"}'
            : '{"userName":"Demo","schoolId":"sample"}',
      '/api/auth/ip_login' => '{"code":1,"token":"synthetic-shared"}',
      '/api/user/readsummary' =>
        '{"readCount":3,"finishCount":1,"readMinutes":74,"todayReadMinutes":3}',
      '/api/user/readings' =>
        '{"data":[{"bookId":"b1","title":"春","author":"甲"},'
            '{"bookId":"b2"},{"bookId":"b3"},{"bookId":"invalid/id"}]}',
      '/api/books/b1/readreport' =>
        '{"data":{"title":"春","readMinutes":74,"readDays":3,'
            '"finishReadTime":"示例日期","noteCount":2,"longestTime":40,"logId":"private-log"}}',
      '/api/books/b2/readreport' => '{"data":null}',
      '/api/books/b3/readreport' => '{"data":[]}',
      '/api/books/b1/read/progress' => '{"page":7}',
      '/api/books/b2/read/progress' => '{"page":0}',
      '/api/system/categories' =>
        '{"total":45,"collegeName":"示例书架","clc":['
            '{"id":"A","name":"甲类","children":[{"id":"A1","name":"乙类"}]}]}',
      '/api/categories/A/books' || '/api/categories/0/books' =>
        request.uri.queryParameters['page'] == '1'
            ? '{"total":45,"data":[{"id":"b1","title":"春","author":"甲"},{"id":"invalid/id"}]}'
            : '{"total":45,"data":[]}',
      _ => throw StateError('Unexpected request: $path'),
    };
    return ResponseBody.fromString(
      response,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory directory;
  late _Books books;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cxstar-text-');
    books = _Books();
    final kernel = await AppKernel.open(dataDir: directory.path);
    await kernel.setCxstarManualToken('synthetic-personal');
    await kernel.close();
  });
  tearDown(() async {
    await AppKernel.current?.close();
    await directory.delete(recursive: true);
  });

  Future<String> text(List<String> args, {bool json = false}) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(
      ['cxstar', json ? '--json' : '--human', ...args],
      out: out,
      err: err,
      openKernel: ({dataDir, account}) async {
        final kernel = await AppKernel.open(dataDir: directory.path);
        kernel.cxstarDio.httpClientAdapter = books;
        kernel.readCreditDio.httpClientAdapter = books;
        kernel.loginDio.httpClientAdapter = books;
        kernel.cxstarAuthDio.httpClientAdapter = books;
        return kernel;
      },
    );
    expect(code, 0, reason: '$err $out');
    if (!json) expect(out.toString().trimLeft(), isNot(startsWith('{')));
    for (final hidden in [
      'synthetic-personal',
      'synthetic-shared',
      'private-log',
      if (!json) 'invalid/id',
    ]) {
      expect('$out $err', isNot(contains(hidden)));
    }
    return out.toString();
  }

  test(
    'reader entry and report eligibility are distinct even without fetching reports',
    () async {
      for (final shared in [false, true]) {
        books.shared = shared;
        final envelope = jsonDecode(await text(['overview'], json: true));
        final rows = envelope['data']['records'] as List;
        expect(rows.first['canOpenReader'], true);
        expect(rows.first['canRequestReport'], !shared);
        expect(rows.last['canOpenReader'], false);
        expect(rows.last['canRequestReport'], false);
        expect(rows.first, isNot(contains('report')));
      }
      expect(books.paths.where((p) => p.endsWith('readreport')), isEmpty);
    },
  );

  test(
    'plain overview avoids reports, enriched view distinguishes absent and failed',
    () async {
      final plain = await text([]);
      expect(plain, contains('累计时长：1 小时 14 分 · 今日时长：3 分'));
      expect(plain, contains('春 · 阅读中 · 书号：b1'));
      expect(plain, contains('cxstar overview-report -- b1'));
      expect(books.paths.where((p) => p.endsWith('readreport')), isEmpty);
      final screen = await text(['screen']);
      expect(screen, contains('春 · 已读完'));
      expect(screen, contains('完成于 示例日期'));
      expect(screen, contains('暂无阅读报告'));
      expect(screen, contains('阅读报告读取失败'));
      expect(screen, contains('未能读取学分平台经典阅读明细'));
      expect(books.paths.where((p) => p.endsWith('readreport')), hasLength(3));
    },
  );

  test(
    'shared totals explicitly warn the reader and never request reports',
    () async {
      books.shared = true;
      final shared = await text(['overview', '--with-reports']);
      expect(shared, contains('不代表你的个人进度'));
      expect(shared, isNot(contains('cxstar overview-report')));
      expect(books.paths.where((p) => p.endsWith('readreport')), isEmpty);
    },
  );

  test(
    'report and progress distinguish missing data without starting a read',
    () async {
      expect(
        await text(['session', 'status', '--cached']),
        contains('本机手工令牌：已配置'),
      );
      expect(books.paths, isEmpty);
      final report = await text(['overview-report', '--', 'b1']);
      for (final label in [
        '阅读报告 · 春',
        '阅读天数：3 天',
        '完成时间：示例日期',
        '笔记数：2',
        '单次最长：40 分',
      ]) {
        expect(report, contains(label));
      }
      expect(await text(['overview-report', 'b2']), contains('暂无阅读报告'));
      expect(await text(['progress', 'b1']), contains('第 7 页'));
      expect(await text(['progress', 'b2']), contains('暂无续读位置'));
      expect(books.paths, everyElement(startsWith('GET ')));
      expect(books.paths.where((p) => p.endsWith('/read')), isEmpty);
    },
  );

  test(
    'shelf and search preserve category IDs, invalid books and end of paging',
    () async {
      final categories = await text(['categories']);
      expect(categories, contains('--shelf-group clc'));
      expect(categories, contains('分类号：A1'));
      final page = await text(['books']);
      expect(page, contains('甲类 · 共 45 本'));
      expect(page, contains('春 · 书号：b1'));
      expect(page, contains('书号无效'));
      expect(page, contains('下一页：--page 2'));
      final end = await text(['search', '春', '--page', '2']);
      expect(end, contains('本页没有更多图书'));
      expect(end, isNot(contains('下一页')));
    },
  );

  test(
    'credit remains readable if overview fails, without dumping raw rows',
    () {
      final message = cxstarText('screen', {
        'overview': {
          'status': 'error',
          'error': {'code': 'network_failed', 'message': '统计读取失败'},
        },
        'classicCredit': {
          'status': 'ok',
          'data': {
            'label': '经典阅读',
            'summary': {'recordCount': 1},
            'highlights': ['已读 1 本'],
            'rows': [
              ['private-raw'],
            ],
            'records': [
              {
                'title': '春',
                'fields': [
                  {'label': '阅读时长', 'value': '2 小时'},
                ],
              },
            ],
          },
        },
      });
      expect(message, contains('统计读取失败'));
      expect(message, contains('阅读时长：2 小时'));
      expect(message, isNot(contains('private-raw')));
    },
  );

  test('reader exit distinguishes unconfirmed writes and unknown timing', () {
    final message = cxstarText('read', {
      'title': '春',
      'lastPage': 2,
      'navigationLastPage': 5,
      'readerStatus': {'pageLabel': '2', 'todayLabel': '计时中'},
      'progressWarning': '续读位置未确认',
      'files': {'2': 'page.png'},
    });
    expect(message, contains('续读位置未确认'));
    expect(message, contains('总页数未知'));
    expect(message, contains('时长暂未取到'));
    expect(message, isNot(contains('已保存')));
    expect(message, isNot(contains('口令')));
  });
}
