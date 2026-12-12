import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';

void main() {
  const sparseRecord = {'pay_money': 10, 'pay_time': '2026-12-12 12:00:00'};

  Future<void> expectInvalid(Map<String, Object?> body) =>
      expectLater(_read(body), throwsA(isA<NetFeeApiException>()));

  test('accepts zero and numeric strings but rejects invalid balances', () async {
    Future<NetFeeAccount> balance(Object? value) => _request(
      {'code': 'E00', 'balance': value},
      'account',
      (source) => source.fetchBalance('synthetic-enc'),
    );
    expect((await balance(0)).balance, 0);
    expect((await balance('12.50')).balance, 12.5);
    for (final invalid in [null, 'unknown', 'NaN', 'Infinity', '-Infinity']) {
      await expectLater(balance(invalid), throwsA(isA<NetFeeApiException>()));
    }
  });

  test('accepts a successful empty list', () async {
    expect(await _read({'code': 200, 'list': []}), isEmpty);
  });

  test('accepts sparse records with numeric or string amounts', () async {
    final records = await _read({
      'code': '200',
      'list': [
        sparseRecord,
        {'pay_money': '12.50', 'pay_time': '2026-12-13T12:00:00Z'},
      ],
    });

    expect(records.map((record) => record.payMoney), [12.5, 10]);
    expect(records.last.account, isEmpty);
    expect(records.first.paidAt, DateTime.utc(2026, 12, 13, 12));
  });

  test('rejects a missing or non-list result', () async {
    await expectInvalid({'code': 200});
    await expectInvalid({'code': 200, 'list': {}});
  });

  test('rejects the whole result when any row is malformed', () async {
    for (final invalid in [
      null,
      12,
      <String, Object?>{},
      {'pay_time': sparseRecord['pay_time']},
      for (final amount in ['unavailable', 'NaN', 'Infinity', double.infinity])
        {...sparseRecord, 'pay_money': amount},
      {'pay_money': 10},
      for (final time in ['unavailable', '2026-02-30 12:00:00'])
        {...sparseRecord, 'pay_time': time},
    ]) {
      await expectInvalid({
        'code': 200,
        'list': [sparseRecord, invalid],
      });
    }
  });
}

Future<List<NetFeeRecord>> _read(Map<String, Object?> body) =>
    _request(body, 'detail', (source) => source.fetchRecords('synthetic-enc'));

Future<T> _request<T>(
  Map<String, Object?> body,
  String endpoint,
  Future<T> Function(NetFeeRemoteDataSource) read,
) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://net-fee.invalid'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        expect(options.path, '${NetFeeRemoteDataSource.payBasePath}/pay/$endpoint');
        handler.resolve(Response(requestOptions: options, data: body));
      },
    ),
  );
  try {
    return await read(NetFeeRemoteDataSource(dio));
  } finally {
    dio.close(force: true);
  }
}
