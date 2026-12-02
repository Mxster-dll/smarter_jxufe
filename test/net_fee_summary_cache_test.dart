import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:dio/dio.dart';
import 'package:smarter_jxufe/features/net_fee/data/datasources/net_fee_remote_datasource.dart';
import 'package:smarter_jxufe/features/net_fee/data/net_fee_application_service.dart';
import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';

void main() {
  late Directory hiveDirectory;
  late Box<String> box;
  const cache = NetFeeSummaryCache();
  const account = '2202500001';
  const guid = 'synthetic-guid-a';
  const liveSummary = NetFeeSummary(
    source: NetFeeSource.wxLive,
    hasGuid: true,
    balance: 31,
    username: account,
  );

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'net_fee_summary_cache_test_',
    );
    Hive.init(hiveDirectory.path);
    box = await Hive.openBox<String>(netFeeSummaryCacheBoxName);
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDirectory.delete(recursive: true);
  });

  setUp(() async {
    await box.clear();
  });

  group('NetFeeSummaryCache', () {
    test('application cache read never calls HTTP or portal fallback', () async {
      await cache.write(account, guid, liveSummary);
      var httpRequests = 0;
      var portalRequests = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              httpRequests++;
              handler.reject(DioException(requestOptions: options));
            },
          ),
        );
      final service = NetFeeApplicationService(
        remote: NetFeeRemoteDataSource(dio),
        fetchPortalBalance: (_) async {
          portalRequests++;
          return 0;
        },
      );

      final summary = await service.readCached(account, guid);

      expect(summary?.balance, 31);
      expect(httpRequests, 0);
      expect(portalRequests, 0);
    });

    test('隔离不同账号', () async {
      const otherAccount = '2202500002';
      await cache.write(account, guid, liveSummary);
      expect(await cache.read(otherAccount, guid), isNull);

      await cache.write(
        otherAccount,
        guid,
        liveSummary.copyWith(username: otherAccount, balance: 26.5),
      );

      expect((await cache.read(account, guid))?.balance, 31);
      expect((await cache.read(otherAccount, guid))?.balance, 26.5);
    });

    test('隔离不同 GUID 与门户来源', () async {
      const otherGuid = 'synthetic-guid-b';
      const portalSummary = NetFeeSummary(
        source: NetFeeSource.portal,
        hasGuid: false,
        balance: 18,
        username: account,
      );

      await cache.write(account, guid, liveSummary);
      await cache.write(account, otherGuid, liveSummary.copyWith(balance: 24));
      await cache.write(account, null, portalSummary);

      expect((await cache.read(account, guid))?.balance, 31);
      expect((await cache.read(account, otherGuid))?.balance, 24);
      final portal = await cache.read(account, null);
      expect(portal?.balance, 18);
      expect(portal?.source, NetFeeSource.portal);
      expect(await cache.read(account, 'synthetic-guid-c'), isNull);
    });

    test('忽略损坏、旧版和缺少保存时间的快照', () async {
      await cache.write(account, guid, liveSummary);
      expect((await cache.read(account, guid))?.balance, 31);

      final key = box.keys.single;
      final valid = jsonDecode(box.get(key)!) as Map<String, dynamic>;
      final invalidSnapshots = {
        '损坏 JSON': '{not valid json',
        '旧版裸模型': jsonEncode(valid['payload']),
        '旧版 envelope': jsonEncode({...valid, 'version': 0}),
        '缺少保存时间': jsonEncode({...valid}..remove('savedAt')),
      };

      for (final entry in invalidSnapshots.entries) {
        await box.put(key, entry.value);
        expect(await cache.read(account, guid), isNull, reason: entry.key);
      }
    });

    test('序列化往返保留汇总、快照时间与充值记录', () async {
      final summary = liveSummary.copyWith(
        balance: 42.75,
        liveError: 'synthetic fallback detail',
        records: [
          NetFeeRecord(
            payId: 7,
            businessType: '充值',
            feeType: '校园网',
            payMoney: 20,
            account: account,
            paidAt: DateTime.utc(2026, 11, 20, 9, 30),
            remark: '合成测试记录',
          ),
        ],
      );

      final beforeWrite = DateTime.now();
      await cache.write(account, guid, summary);
      final afterWrite = DateTime.now();
      final envelope = jsonDecode(box.get(box.keys.single)!)
          as Map<String, dynamic>;
      expect(envelope['version'], 1);
      final payload = envelope['payload'] as Map<String, dynamic>;
      expect(payload, summary.toJson());
      expect(payload, isNot(contains('liveError')));
      final savedAt = DateTime.parse(envelope['savedAt'] as String);
      expect(savedAt.isBefore(beforeWrite), isFalse);
      expect(savedAt.isAfter(afterWrite), isFalse);

      final restored = await cache.read(account, guid);

      expect(restored, isNotNull);
      expect(restored!.source, NetFeeSource.wxLive);
      expect(restored.hasGuid, isTrue);
      expect(restored.balance, 42.75);
      expect(restored.username, account);
      expect(restored.fetchedAt, savedAt);
      expect(restored.liveError, isNull);
      expect(restored.isCached, isTrue);
      final record = restored.records.single;
      expect(record.payId, 7);
      expect(record.businessType, '充值');
      expect(record.feeType, '校园网');
      expect(record.payMoney, 20);
      expect(record.account, account);
      expect(record.paidAt, DateTime.utc(2026, 11, 20, 9, 30));
      expect(record.remark, '合成测试记录');
    });

    test('快照时间损坏时安全降级为无缓存', () async {
      await cache.write(account, guid, liveSummary);
      expect((await cache.read(account, guid))?.balance, 31);

      await _editSnapshot(box, (snapshot) => snapshot['savedAt'] = 'not-a-date');

      expect(await cache.read(account, guid), isNull);
    });

    test('24 小时内的快照可读，超过 24 小时则忽略', () async {
      await cache.write(account, guid, liveSummary);
      final now = DateTime.now().toUtc();
      final fresh = now.subtract(const Duration(hours: 23));
      final expired = now.subtract(const Duration(hours: 25));

      await _editSnapshot(box, (snapshot) {
        snapshot['savedAt'] = fresh.toIso8601String();
      });
      final restored = await cache.read(account, guid);
      expect(restored?.balance, 31);
      expect(restored?.fetchedAt, fresh);

      await _editSnapshot(box, (snapshot) {
        snapshot['savedAt'] = expired.toIso8601String();
      });
      expect(await cache.read(account, guid), isNull);
    });

    test('充值时间损坏时保留记录和余额，时间回退至 Unix epoch', () async {
      await cache.write(account, guid, liveSummary);
      await _editSnapshot(box, (snapshot) {
        final payload = snapshot['payload'] as Map<String, dynamic>;
        payload['records'] = [
          {'pay_id': 8, 'pay_money': 15, 'pay_time': 'not-a-date'},
        ];
      });

      final restored = await cache.read(account, guid);
      expect(restored?.balance, 31);
      final record = restored!.records.single;
      expect(record.payId, 8);
      expect(record.payMoney, 15);
      expect(record.paidAt.millisecondsSinceEpoch, 0);
    });
  });
}

Future<void> _editSnapshot(
  Box<String> box,
  void Function(Map<String, dynamic>) edit,
) async {
  final key = box.keys.single;
  final snapshot = jsonDecode(box.get(key)!) as Map<String, dynamic>;
  edit(snapshot);
  await box.put(key, jsonEncode(snapshot));
}
