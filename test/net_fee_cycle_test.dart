/// 网费「计费周期」术语与口径的守卫（行为/口径修正 · 2026-10-11）。
///
/// 背景（`docs/待办细化-2026-10-11.md` ⑦ 的 7.2 · 详见 §51.3）：
/// 同一个字段学校叫「计费周期」（`/dashboard` 页面的 `<label>`，小程序同页照抄），
/// 而本仓从前叫另一个名字 → 用户在两处找不到同一个东西。本次**统一**，并把
/// `startAt` 一起显示成「起 ~ 止」（从前只显示止）。
///
/// 另一条硬约束：**所有套餐都是 30 个日历日**（《网费充值须知》第 5 条）→
/// 30 天 ≠ 一个自然月，到期日**逐月漂移** → 任何「每月 X 号」的文案都是错的。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_format.dart';
import 'package:smarter_jxufe/features/network_service/domain/network_service_models.dart';
import 'package:smarter_jxufe/features/network_service/presentation/network_profile_screen.dart';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('计费周期文案：起 ~ 止（一头缺就写一头，两头都缺给空串）', () {
    expect(kNetFeeCycleLabel, '计费周期');
    expect(
      netFeeCycleText(
        startAt: DateTime(2026, 9, 13),
        expireAt: DateTime(2027, 2, 27),
      ),
      '2026-09-13 ~ 2027-02-27',
      reason: '⑦ 要求把小程序的「起 ~ 止」显示方式带过来',
    );
    expect(netFeeCycleText(expireAt: DateTime(2027, 2, 27)), '至 2027-02-27');
    expect(netFeeCycleText(startAt: DateTime(2026, 9, 13)), '自 2026-09-13 起');
    expect(netFeeCycleText(), '');
  });

  test('★ 术语：「失效日期」在 lib/ 里一次都不许再出现，统一叫「计费周期」', () {
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.readAsStringSync().contains('失效日期')) hits.add(entity.path);
    }
    expect(hits, isEmpty);
    final services = _read('lib/features/network_service/presentation/network_services_screen.dart');
    expect(services, contains('kNetFeeCycleLabel'));
    expect(services, isNot(contains('networkFormatDate(account.expireAt)')));
  });

  testWidgets('账号设置显示计费周期起止，缺少日期时隐藏该行', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final hasDates in [true, false]) {
      final account = NetworkAccount.fromUserJson({
        if (hasDates) 'startDate': DateTime(2026, 9, 13).millisecondsSinceEpoch,
        if (hasDates) 'stopDate': DateTime(2026, 10, 12).millisecondsSinceEpoch,
      });
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(hasDates),
        overrides: [networkAccountProvider.overrideWith((ref) async => account)],
        child: const MaterialApp(home: NetworkProfileScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('账号信息'), findsOneWidget);
      expect(find.text(kNetFeeCycleLabel), hasDates ? findsOneWidget : findsNothing);
      expect(find.text('2026-09-13 ~ 2026-10-12'), hasDates ? findsOneWidget : findsNothing);
    }
  });

  test('★ 回归：不许出现「每月 X 号」形式的文案（30 个日历日会漂移）', () {
    final rx = RegExp(r'每月\s*\d+\s*[日号]');
    final hits = <String>[];
    for (final dir in const [
      'lib/features/network_service',
      'lib/features/net_fee',
    ]) {
      for (final entity in Directory(dir).listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        for (final line in entity.readAsStringSync().split('\n')) {
          if (rx.hasMatch(line)) hits.add('${entity.path}: $line');
        }
      }
    }
    expect(hits, isEmpty);
  });

  test('网络服务的模型注释也写清「止 = 零点 = 周期最后一天」', () {
    final models = _read(
      'lib/features/network_service/domain/network_service_models.dart',
    );
    expect(models.contains('计费周期止'), isTrue);
    expect(models.contains('30 个日历日'), isTrue);
  });
}
