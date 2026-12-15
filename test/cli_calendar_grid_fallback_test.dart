import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_app.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test(
    'calendar refresh reuses only the selected account and term grid',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'sjxufe-calendar-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final adapter = _CalendarAdapter(
        File('test/fixtures/_cal_xq1.html').readAsStringSync(),
      );
      AppKernel? previousKernel;
      var unexpectedNetworkAttempts = 0;

      Future<Map<String, dynamic>> run(
        List<String> args, {
        String selectedAccount = '2202500001',
        int year = 2025,
        int segment = 1,
      }) async {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await HttpOverrides.runZoned(
          () => runCli(
            ['calendar', ...args, '--year=$year', '--term=$segment', '--json'],
            out: out,
            err: err,
            openKernel: ({dataDir, account}) async {
              final kernel = await AppKernel.open(
                dataDir: directory.path,
                account: selectedAccount,
              );
              expect(kernel, isNot(same(previousKernel)));
              previousKernel = kernel;
              kernel.schoolCalendarDio.httpClientAdapter = adapter;
              return kernel;
            },
          ),
          createHttpClient: (_) {
            unexpectedNetworkAttempts++;
            throw StateError('Unexpected HTTP client');
          },
        );
        expect(code, 0, reason: '$out\n$err');
        expect(unexpectedNetworkAttempts, 0);
        return jsonDecode(out.toString()) as Map<String, dynamic>;
      }

      final fresh = await run([]);
      final freshGrid = fresh['data']['calendar'];
      expect(freshGrid['months'], hasLength(5));
      expect(fresh['meta']['source'], 'network');
      adapter.fails = true;

      final beforeRefresh = adapter.queries.length;
      final fallback = await run([]);
      expect(adapter.queries.skip(beforeRefresh), ['2025-1']);
      expect(fallback['data']['calendar'], isNotNull);
      expect(fallback['data']['calendar'], freshGrid);
      expect(fallback['data']['fetchError'], isNotEmpty);
      expect(fallback['meta']['source'], 'cache');
      expect(fallback['meta']['calendarSource'], 'cache');
      final fetchedAt = DateTime.parse(
        fallback['meta']['calendarFetchedAt'] as String,
      );
      expect(
        DateTime.now().difference(fetchedAt),
        lessThan(const Duration(minutes: 1)),
      );
      expect(fallback['meta']['arrangementSource'], 'snapshot');

      const dayArgs = ['day', '2026-07-03'];
      final day = await run(dayArgs);
      expect(day['data']['calendarCoverage'], 'month_available');
      expect(day['data']['weekNo'], '18');
      expect(day['data']['dayMark']['calendarKind'], 'workday');
      expect(day['meta']['calendarSource'], 'cache');
      expect(day['meta']['calendarFetchedAt'], fetchedAt.toIso8601String());

      final otherMonth = await run(['day', '2026-08-03']);
      expect(otherMonth['data']['calendarCoverage'], 'month_missing');
      expect(otherMonth['data']['weekNo'], isNull);

      for (final miss in [
        await run(dayArgs, selectedAccount: '2202500002'),
        await run(dayArgs, segment: 2),
        await run(dayArgs, year: 2026),
      ]) {
        expect(miss['data']['calendarCoverage'], 'unavailable');
        expect(miss['data']['weekNo'], isNull);
        expect(miss['meta']['calendarSource'], 'unavailable');
        expect(miss['meta'], isNot(contains('calendarFetchedAt')));
      }

      final beforeOffline = adapter.queries.length;
      final offline = await run(['--cached']);
      expect(offline['data'], isNot(contains('calendar')));
      expect(offline['meta']['calendarSource'], 'not_requested');
      expect(adapter.queries.length, beforeOffline);
    },
  );
}

class _CalendarAdapter implements HttpClientAdapter {
  _CalendarAdapter(this.fixture);

  final String fixture;
  final queries = <String>[];
  bool fails = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.path == '/public/SchoolCalendar.jsp') {
      return ResponseBody.fromString(
        '',
        200,
        headers: {
          'set-cookie': ['JSESSIONID=synthetic-calendar-session; Path=/'],
        },
      );
    }
    expect(options.uri.path, '/public/SchoolCalendar.show.jsp');
    final query = Uri.splitQueryString(options.data as String)['sel_xn_xq']!;
    queries.add(query);
    return ResponseBody.fromString(
      !fails && query == '2025-1' ? fixture : '<html></html>',
      fails ? 503 : 200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=UTF-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
