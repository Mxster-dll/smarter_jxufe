import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/read_credit/data/datasources/read_credit_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/read_credit/data/read_credit_auth_repository.dart';
import 'package:smarter_jxufe/features/read_credit/data/read_credit_repository.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_detail_ownership.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';

const _account = '2202500001';
const _otherAccount = '2202500002';

class _FixtureSession implements ReadCreditAuthRepository {
  final String cookie;

  const _FixtureSession(this.cookie);

  @override
  Future<String> getSessionCookie(
    String account, {
    bool forceRefresh = false,
  }) async => cookie;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ReadCreditRepository _repository(
  String html, {
  String cookie = 'uid=fixture; token=<REDACTED>',
}) {
  final dio = Dio();
  addTearDown(() => dio.close(force: true));
  dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    handler.resolve(Response(requestOptions: options, statusCode: 200, data: html));
  }));
  return ReadCreditRepository(
    auth: _FixtureSession(cookie),
    api: ReadCreditApiRemoteDataSource(dio),
  );
}

String _table(List<String> headers, List<List<String>> rows) =>
    '<table><thead><tr>${headers.map((cell) => '<th>$cell</th>').join()}'
    '</tr></thead><tbody>'
    '${rows.map((row) => '<tr>${row.map((cell) => '<td>$cell</td>').join()}</tr>').join()}'
    '</tbody></table>';

void main() {
  for (final label in ['一卡通号', '读者学号', '学号']) {
    test('rejects a later foreign row identified by $label', () async {
      final repo = _repository(_table([label, '书名'], [
        [_account, '书甲'],
        [_otherAccount, '书乙'],
      ]));
      await expectLater(
        repo.fetchDetail(_account, ReadCreditKind.classic),
        throwsA(isA<ReadCreditIdentityMismatchException>()),
      );
    });
  }

  test('prefers card number and verifies all matching duplicates and rows', () async {
    final repo = _repository(_table(['一卡通号', '一卡通号', '学号', '书名'], [
      [' $_account ', _account, _otherAccount, '书甲'],
      [_account, _account, _otherAccount, '书乙'],
    ]));
    final detail = await repo.fetchDetail(_account, ReadCreditKind.ordinary);
    expect(detail.rows, hasLength(2));
    expect(readCreditIdentityMatches(detail, _account), isTrue);
    expect(readCreditIdentityMatches(detail, ''), isFalse);
  });

  test('rejects a conflicting duplicate even with a blank in another row', () async {
    final repo = _repository(_table(['一卡通号', '一卡通号', '书名'], [
      ['', _account, '书甲'],
      [_account, _otherAccount, '书乙'],
    ]));
    await expectLater(
      repo.fetchDetail(_account, ReadCreditKind.ordinary),
      throwsA(isA<ReadCreditIdentityMismatchException>()),
    );
  });

  for (final (kind, header, value) in [
    (ReadCreditKind.ordinary, '书名', '书甲'),
    (ReadCreditKind.classic, '书名', '书甲'),
    (ReadCreditKind.libraryEdu, '是否通过', '是'),
    (ReadCreditKind.infoLiteracy, '视频数量', '2'),
  ]) {
    test('${kind.name} accepts ordinary detail without identity columns', () async {
      final repo = _repository(_table([header], [[value]]));
      final detail = await repo.fetchDetail(_account, kind);
      expect(detail.rows, [[value]]);
      expect(readCreditIdentityMatches(detail, _account), isFalse);
    });
  }

  test('missing identity cells preserve ordinary detail and deny strict proof', () async {
    final repo = _repository(_table(['书名', '一卡通号'], [
      ['书甲', _account],
      ['书乙', ' '],
      ['书丙'],
    ]));
    final detail = await repo.fetchDetail(_account, ReadCreditKind.ordinary);
    expect(detail.rows, hasLength(3));
    expect(readCreditIdentityMatches(detail, _account), isFalse);
  });

  test('an anonymous empty table remains an empty ordinary result', () async {
    final repo = _repository(_table(['一卡通号', '书名'], []), cookie: '');
    final detail = await repo.fetchDetail(_account, ReadCreditKind.classic);
    expect(detail.isEmpty, isTrue);
    expect(readCreditIdentityMatches(detail, _account), isFalse);
  });
}
