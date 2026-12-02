import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_box.dart';
import 'package:smarter_jxufe/core/storage/account_scoped_json_list.dart';
import 'package:smarter_jxufe/features/competition_award/data/competition_award_data.dart';
import 'package:smarter_jxufe/features/competition_award/data/competition_award_store.dart';
import 'package:smarter_jxufe/features/competition_award/domain/award_coefficient.dart';
import 'package:smarter_jxufe/features/recommendation/data/recommendation_store.dart';

void main() {
  const account = '2202500001';
  const otherAccount = '2202500002';
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('material_award_storage_');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('既有记录按原 key、顺序读取，跳过坏条目，写回仍是 JSON 数组', () async {
    final rec = await openAccountScopedBox('recommendationData', account);
    final award = await openAccountScopedBox('competitionAwardData', account);
    await rec.put('items', '''[
      {"id":"rec-b","category":"contest","optionId":"contest#1"},
      {"id":"invalid","category":"unknown","optionId":"contest#1"},
      {"id":"rec-a","category":"honor","optionId":"honor#1"}
    ]''');
    await award.put('records', '''[
      {"id":"award-b","competitionName":"示例竞赛","klass":"ii","scope":"national"},
      null,
      {"id":"award-a","competitionName":"示例竞赛","klass":"iii","scope":"provincial"}
    ]''');
    await award.put('coefficients', '[{"name":" 示例竞赛 ","factor":0.6}, {}]');

    final items = await loadRecommendationItems(account: account);
    final records = await loadCompetitionAwardRecords(account: account);
    final coefficients = await loadCompetitionAwardCoefficients(account: account);
    expect(items.map((item) => item.id), ['rec-b', 'rec-a']);
    expect(records.map((record) => record.id), ['award-b', 'award-a']);
    expect(coefficients.single.competitionName, '示例竞赛');
    expect(coefficients.single.factor, 0.6);

    await saveRecommendationItems(account: account, items: items);
    await saveCompetitionAwardRecords(account: account, records: records);
    await saveCompetitionAwardCoefficients(account: account, coefficients: [
      const AwardCoefficient(competitionName: '示例竞赛', factor: 0.5),
    ]);
    expect(jsonDecode(rec.get('items')!), [for (final item in items) item.toJson()]);
    expect(jsonDecode(award.get('records')!), [for (final record in records) record.toJson()]);
    expect(jsonDecode(award.get('coefficients')!), [{'name': '示例竞赛', 'factor': 0.5}]);
    expect(await loadRecommendationItems(account: otherAccount), isEmpty);
    expect(await loadCompetitionAwardRecords(), isEmpty);
  });

  test('忽略名单按账号和功能隔离，恢复不改另一页名单', () async {
    final rec = await openAccountScopedBox('recommendationData', account);
    final award = await openAccountScopedBox('competitionAwardData', account);
    await rec.put('excludedMaterials', '["material-a",42,"material-a"]');
    await award.put('excludedMaterials', '["material-a","material-b"]');
    final recommendation = RecommendationStore(account: account);
    final competition = CompetitionAwardStore(account: account);
    addTearDown(recommendation.dispose);
    addTearDown(competition.dispose);

    await recommendation.ensureLoaded();
    await competition.ensureLoaded();
    expect(recommendation.excludedMaterialIds, {'material-a'});
    expect(competition.excludedMaterialIds, {'material-a', 'material-b'});
    await recommendation.includeMaterial('material-a');
    await competition.excludeMaterial('material-c');
    expect(jsonDecode(rec.get('excludedMaterials')!), isEmpty);
    expect(jsonDecode(award.get('excludedMaterials')!), ['material-a', 'material-b', 'material-c']);
    expect(await loadCompetitionAwardExcluded(account: otherAccount), isEmpty);
  });

  test('整表 JSON 损坏或形状不对时视为空表', () async {
    final rec = await openAccountScopedBox('recommendationData', account);
    final award = await openAccountScopedBox('competitionAwardData', account);
    await rec.put('items', '{');
    await award.put('records', '{}');
    await award.put('coefficients', '   ');
    expect(await loadRecommendationItems(account: account), isEmpty);
    expect(await loadCompetitionAwardRecords(account: account), isEmpty);
    expect(await loadCompetitionAwardCoefficients(account: account), isEmpty);
  });

  test('从不同入口同时更新时不覆盖；损坏时拒绝更新并保留原值', () async {
    final box = await openAccountScopedBox(competitionAwardBoxBase, account);
    final gui = CompetitionAwardStore(account: account);
    addTearDown(gui.dispose);
    await gui.ensureLoaded();
    const data = CompetitionAwardData(account);
    await Future.wait<void>([
      data.setMaterialExcluded('from-kernel', excluded: true).then((_) {}),
      gui.excludeMaterial('from-gui'),
    ]);
    expect(await data.loadExcluded(), {'from-kernel', 'from-gui'});
    expect(gui.excludedMaterialIds, {'from-kernel', 'from-gui'});
    await box.put(competitionAwardExcludedKey, '{');
    await expectLater(
      gui.includeMaterial('from-kernel'),
      throwsA(isA<AccountScopedListWriteException>()),
    );
    expect(box.get(competitionAwardExcludedKey), '{');
    expect(gui.excludedMaterialIds, {'from-kernel', 'from-gui'});
  });
}
