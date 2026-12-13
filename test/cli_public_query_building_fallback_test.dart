import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/public_query_commands.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs_storage.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

void main() {
  test('failed saved-building lookup still queries the whole campus', () async {
    const account = '2202500001';
    final directory = await Directory.systemTemp.createTemp('sjxufe-building-');
    addTearDown(() => directory.delete(recursive: true));
    final kernel = await AppKernel.open(dataDir: directory.path);
    addTearDown(kernel.close);
    final accounts = await kernel.accountRepository();
    await accounts.saveAccount(
      Account(cardNumber: account, password: 'synthetic-password', displayName: ''),
    );
    await kernel.setCurrentAccount(account);
    await kernel.saveDefaultPublicQueryBuilding(const PublicQueryBuilding(
      campusCode: '1',
      campusName: '',
      buildingCode: 'SAVED',
      buildingName: '',
    ));
    final adapter = _BuildingLookupFailure();
    final session = await kernel.imsSession(account: account);
    await session.adopt('synthetic-building-session');
    session.dio.httpClientAdapter = adapter;

    Future<CliCommandResult> query(List<String> extra) => FreeClassroomCommand().run(
      CliRunContext(
        kernel: kernel,
        options: parseCliArgs([
          'free-classroom',
          '--use-defaults',
          '--campus=1',
          '--term=2025,0',
          '--week=2',
          '--weekday=1',
          '--period=1',
          ...extra,
        ]),
        verbose: false,
        diagnostics: StringBuffer(),
      ),
    );

    final fallback = await query([]);
    expect(adapter.buildingLookups, 1);
    expect(adapter.reportFilters, [('1', '', '')]);
    expect(fallback.data['campus'], '1');
    expect(fallback.data['building'], isEmpty);
    expect(fallback.data['classroomSource'], 'report+directory');
    expect(fallback.data['freeCount'], 1);

    final explicit = await query(['--building=']);
    expect(adapter.buildingLookups, 1, reason: 'explicit empty filter bypasses lookup');
    expect(adapter.reportFilters, [('1', '', ''), ('1', '', '')]);
    expect(explicit.data, fallback.data);
  });
}

class _BuildingLookupFailure implements HttpClientAdapter {
  int buildingLookups = 0;
  final reportFilters = <(String?, String?, String?)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final form = Uri.splitQueryString(options.data as String);
    switch (options.uri.path) {
      case '/frame/droplist/getDropLists.action':
        switch (form['comboBoxName']) {
          case 'MsSchoolArea_LF':
            buildingLookups++;
            expect(form['paramValue'], 'xqdm=1');
            throw DioException.connectionError(
              requestOptions: options,
              reason: 'synthetic building directory failure',
            );
          case 'MsSchoolArea_LF_JS':
            return _ok('[{"code":"ROOM1","name":"Demo 101[40]"}]');
        }
      case '/KB_ExpTeacherSchedualAction.do':
        return _ok('3');
      case '/kbbp/dykb.GS1.jsp':
        reportFilters.add((form['selXQ'], form['selLF'], form['hidLF']));
        return _ok('<html>没有检索到记录！</html>');
    }
    throw StateError('Unexpected IMS request: ${options.uri.path}');
  }

  ResponseBody _ok(String body) => ResponseBody.fromString(body, 200, headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  });

  @override
  void close({bool force = false}) {}
}
