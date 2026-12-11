import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_cli_tools.dart';
import 'package:smarter_jxufe/cli/commands/score_estimate_commands.dart';
import 'package:smarter_jxufe/cli/commands/zongce_commands.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_summary.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_memo.dart';
import 'package:smarter_jxufe/features/score_estimate/domain/ge_models.dart';
import 'package:smarter_jxufe/features/zongce/data/zc_store.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_catalog.dart';
import 'package:smarter_jxufe/features/zongce/domain/zc_models.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _attachment = 'synthetic-attachment.jpg';
const _memo = '合成备忘录正文';

class _Store extends Fake implements ZcStore {
  final materials = <ZcMaterial>[
    const ZcMaterial(id: 'one', typeId: ZcTypeId.deed, name: '示例甲',
        dateIso: '2025-09-02', files: [_attachment], note: '合成材料备注'),
    const ZcMaterial(id: 'two', typeId: ZcTypeId.deed, name: '示例乙',
        level: 2, dateIso: '2025-03-08'),
    const ZcMaterial(id: 'three', typeId: ZcTypeId.foreign, name: '示例证书',
        dateIso: '2026-01-01'),
    const ZcMaterial(id: 'four', typeId: ZcTypeId.deed, name: '日期未知',
        dateIso: '2025-无日期'),
  ];

  @override
  Future<List<ZcMaterial>> loadMaterials() async => materials;

  @override
  Future<ZcManual> loadManual(int year) async => ZcManual(
    weight: year == 2025 ? 81 : 75, volunteerHours: 12, openAccumulate: year == 2024,
  );
}

class _Kernel extends Fake implements AppKernel {
  final store = _Store();

  @override
  Future<String> resolveAccount({String? explicit}) async => explicit ?? '';

  @override
  Future<Account?> savedAccount(String account) async => account == _account
      ? const Account(cardNumber: _account, password: 'Test123456', displayName: '同学甲')
      : null;

  @override
  Future<ZcStore> zcStore(String account, {String? filesDir}) async {
    expect(account, _account);
    return store;
  }

  @override
  Future<({List<GeCourse> courses, GeSummaryData data, bool hasCurriculumCredits})>
      scoreEstimateReport(String account, {String? compareCourseId, bool cacheOnly = true}) async {
    expect(account, _account);
    expect(cacheOnly, isTrue);
    const courses = [
      GeCourse(id: 'a', name: '示例数学', courseCode: 'MATH', finalScore: 80,
          parts: [GePart(id: 'p', name: '模拟作业', target: 4, current: 3, cap: 20)],
          note: '合成课程备注',
          memo: GeMemo(text: _memo, images: [GeMemoImage(fileName: _attachment)])),
      GeCourse(id: 'b', name: '示例英语', finalScore: 90),
    ];
    return (courses: courses, data: geSummarize(prior: [], courses: courses),
        hasCurriculumCredits: false);
  }
}

void main() {
  final commands = [ScoreEstimateCommand(), ZongceCommand(), MaterialsCommand()];
  late _Kernel kernel;
  setUp(() => kernel = _Kernel());

  CliRunContext context(String command, [Map<String, String> flags = const {}]) =>
      CliRunContext(kernel: kernel, commandRegistry: commands, verbose: false,
        diagnostics: StringBuffer(), now: DateTime(2026, 12, 1),
        options: CliOptions(positionals: [command],
            flags: {'cached': 'true', 'account': _account, ...flags}));

  AiCliToolSet toolSet([String? account = _account]) =>
      AiCliToolSet(parent: context('ai'), account: account);
  Future<AiToolResult> call(String name, Map<String, dynamic> args) =>
      toolSet().execute(AiToolCall(id: 'call', name: name, arguments: jsonEncode(args)));
  Future<Map<String, dynamic>> read(String name, Map<String, dynamic> args) async {
    final result = await call(name, args);
    expect(result.ok, isTrue, reason: result.content);
    for (final value in [_memo, _attachment, _account, '同学甲', 'Test123456']) {
      expect(result.content, isNot(contains(value)));
    }
    return jsonDecode(result.content) as Map<String, dynamic>;
  }
  List<Map> rows(Map data, String key) => (data[key] as List).cast<Map>();
  Future<Map<String, Object?>> direct(String name, [Map<String, String> flags = const {}]) async =>
      (await executeCliCommand(commands.singleWhere((c) => c.name == name),
          context(name, flags))).data;

  test('估分保留按课程代码匹配和全局加权，显式 detail 只展开计分分项', () async {
    final legacy = await read('get_score_estimate', {'course': ' MATH '});
    expect(rows(legacy, 'courses').single['memo'], {'imageCount': 1});
    final original = await direct('score-estimate', {'query': 'MATH'});
    expect(rows(original, 'courses').single['memo'], {'text': _memo, 'imageCount': 1});
    for (final detail in [false, true]) {
      final data = await read('get_score_estimate', {'course': 'MATH', 'detail': detail});
      expect(data['weighted'], original['weighted']);
      expect(data['weighted']['count'], 2);
      final course = rows(data, 'courses').single;
      expect(course['name'], '示例数学');
      expect(course['score']['dailyMean'], 75);
      expect(course.containsKey('parts'), detail);
      expect(course.keys, isNot(contains('note')));
      expect(course.keys, isNot(contains('id')));
      if (detail) {
        final part = rows(course, 'parts').single;
        expect(part['name'], '模拟作业');
        expect(part['earnedPoints'], 15);
        expect(part.keys, isNot(contains('note')));
      }
    }
    final miss = await read('get_score_estimate', {'course': '未匹配', 'detail': true});
    expect(miss['courses'], isEmpty);
    expect(miss['weighted'], original['weighted']);
  });

  test('综测按所选结束年取数，摘要 12 行，展开包含材料贡献且限制 40 条', () async {
    final original = await direct('zongce', {'year-end': '2025'});
    expect(await read('get_zongce', {'year': 2025}), original);
    final summary = await read('get_zongce', {'year': 2025, 'detail': false});
    expect(summary['yearEnd'], 2025);
    expect(summary['weight']['value'], 81);
    expect(summary['details'], (original['details'] as List).take(12).toList());
    expect(summary.keys, isNot(contains('materials')));
    kernel.store.materials.addAll(List.generate(39, (i) =>
      ZcMaterial(id: 'extra-$i', typeId: ZcTypeId.foreign, name: '证书$i')));
    final full = await read('get_zongce', {'year': 2025, 'detail': true});
    expect(full['details'], (await direct('zongce', {'year-end': '2025'}))['details']);
    expect(rows(full, 'materials'), hasLength(40));
    expect(full['omittedMaterialCount'], 3);
    expect(rows(full, 'materials').first['counted'], isTrue);
    expect(rows(full, 'materials')[1]['counted'], isFalse);
    expect(rows(full, 'materials')[1]['points'], 3);
    expect(jsonEncode(full), isNot(contains('合成材料备注')));
    final open = await read('get_zongce', {'year': 2024, 'detail': true});
    expect(open['weight']['value'], 75);
    expect(rows(open, 'materials')[1]['counted'], isTrue);
  });

  test('展开预取的综测仅包含既有白名单', () async {
    final pack = await toolSet().buildDataPack(expanded: true, isCancelled: () => false);
    final zongce = jsonDecode(pack.split('【综测】\n').last) as Map;
    expect(zongce.keys, unorderedEquals(['yearLabel', 'scores', 'total', 'overallGrade', 'weights']));
  });

  test('直接命令增加嵌套字段时，显式 AI 投影仍只发送许可字段', () async {
    const extra = 'synthetic-private/source.jpg';
    final scoreCommand = commands.first;
    final scope = context(scoreCommand.name);
    final score = await executeCliCommand(scoreCommand, scope);
    final course = rows(score.data, 'courses').first;
    rows(course, 'parts').first['path'] = extra;
    (course['score'] as Map)['owner'] = _account;
    score.data['weighted'] = {...score.data['weighted'] as Map, 'images': [extra]};
    final zcCommand = commands.singleWhere((c) => c.name == 'zongce');
    final zc = await executeCliCommand(zcCommand, context('zongce'));
    rows(zc.data, 'details').first['path'] = extra;
    ((zc.data['scores'] as Map)['deyu'] as Map)['owner'] = _account;
    for (final (command, result) in [(scoreCommand, score), (zcCommand, zc)]) {
      final projection = command.aiToolDescriptor!.projectResult!(result, {'detail': true}, scope.now)!;
      expect(projection.content, isNot(contains(extra)));
      expect(projection.content, isNot(contains(_account)));
    }
  });

  test('材料按显示名或类型名和日期自然年取交集，组内顺序及计数随筛选变化', () async {
    final original = await direct('materials');
    expect(await read('list_materials', {}), original);
    expect(await read('list_materials', {'type': '  '}), original);
    final byName = await read('list_materials', {'type': '例甲'});
    expect(rows(byName, 'items').single['name'], '示例甲');
    final byType = await read('list_materials', {'type': '优秀事迹'});
    expect(rows(byType, 'items'), hasLength(3));
    final byYear = await read('list_materials', {'year': 2026});
    expect(rows(byYear, 'items').single['name'], '示例证书');
    final filtered = await read('list_materials', {'type': ' 优秀事迹 ', 'year': 2025});
    expect(filtered['count'], 2);
    expect(filtered['totalCount'], 4);
    expect(rows(filtered, 'items').map((r) => r['id']), ['one', 'two']);
    expect(rows(filtered, 'items').first['attachmentCount'], 1);
    expect(jsonEncode(filtered), isNot(contains('合成材料备注')));
    expect(rows(filtered, 'groups').single, {
      'typeId': 'deed', 'label': '优秀事迹', 'count': 2, 'materialIds': ['one', 'two'],
    });
    final none = await read('list_materials', {'type': '外语', 'year': 2025});
    expect(none['items'], isEmpty);
    expect(none['groups'], isEmpty);
  });

  test('无效参数与未保存的账号均不能读取', () async {
    for (final (name, args) in [
      ('get_score_estimate', {'detail': 'true'}),
      ('get_zongce', {'detail': 1}),
      ('list_materials', {'type': 1}),
      ('list_materials', {'year': '2025'}),
      ('list_materials', {'year': 1999}),
    ]) {
      expect((await call(name, args)).ok, isFalse);
    }
    for (final name in ['get_score_estimate', 'get_zongce', 'list_materials']) {
      expect((await toolSet('2202500002').execute(AiToolCall(id: 'call', name: name))).ok, isFalse);
      expect(toolSet(null).specs.map((s) => s.name), isNot(contains(name)));
    }
  });
}
