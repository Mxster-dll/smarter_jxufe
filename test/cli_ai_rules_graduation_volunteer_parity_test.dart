import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_options.dart';
import 'package:smarter_jxufe/cli/commands/ai_cli_tools.dart';
import 'package:smarter_jxufe/cli/commands/graduation_commands.dart';
import 'package:smarter_jxufe/cli/commands/rules_commands.dart';
import 'package:smarter_jxufe/cli/commands/ssp_commands.dart';
import 'package:smarter_jxufe/features/ai/data/ai_rule_index.dart' as gui;
import 'package:smarter_jxufe/features/ai/domain/ai_message.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/models/volunteer_activity.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/volunteer_hours_repository.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/data/graduation_credit_service.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/graduation_requirement.dart';
import 'package:smarter_jxufe/features/rules/domain/doc_blocks.dart';
import 'package:smarter_jxufe/features/rules/domain/rule_doc.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _account = '2202500001';
const _docs = [
  RuleDoc(id: 'r01', file: 'a.md', pdf: 'a.pdf', title: '合成规定附表', group: '制度',
      template: RuleTemplate.catalog),
  RuleDoc(id: 'r02', file: 'b.md', pdf: 'b.pdf', title: '合成规定', group: '制度',
      template: RuleTemplate.regulation),
];
final _markdown = [
  '前言${'甲' * 2100}不可见尾句',
  '# 总则', '章首正文',
  '## 范围', '仅本节正文', '### 细则', '含 **粗体** 和 [链接](example)。',
  '### 细则', '第三段示例', '### 细则', '第四段不应传回',
  '## 长节', '乙' * 5000 + '丙' * 5000 + '丁' * 5000 + '戊' * 500,
  for (var i = 0; i < 60; i++) '## 其余$i\n其他正文$i',
].join('\n');
const _catalogMarkdown =
    '目录前言\n# 分类甲\n| **类别** | 内容 |\n| --- | --- |\n'
    '| 甲 | [示例](example) |\n## 分类乙\n目录尾句';
const _catalogBody = '目录前言\n# 分类甲\n| 类别 | 内容 |\n| 甲 | 示例 |\n## 分类乙\n目录尾句';

class _VolunteerRepository extends Fake implements VolunteerHoursRepository {
  List<VolunteerActivity> activities = [];
  int reads = 0;

  @override
  Future<List<VolunteerActivity>> fetchActivities(String account) async {
    expect(account, _account);
    reads++;
    return activities;
  }
}

class _Kernel extends Fake implements AppKernel {
  final volunteers = _VolunteerRepository();
  final unreadable = <String>{};
  GraduationRequirementsStatus? requirementsFailure;

  @override
  Future<String> resolveAccount({String? explicit}) async {
    expect(explicit, _account);
    return _account;
  }

  @override
  Future<Account?> savedAccount(String account) async {
    expect(account, _account);
    return const Account(cardNumber: _account, password: '');
  }

  @override
  Future<VolunteerHoursRepository> volunteerHoursRepository(String account) async {
    expect(account, _account);
    return volunteers;
  }

  @override
  Future<GraduationCreditReport> graduationCreditReport({
    required String account, required DateTime now, bool cacheOnly = false,
  }) async {
    expect(account, _account);
    expect(cacheOnly, isTrue);
    if (requirementsFailure != null) {
      return GraduationCreditReport(progress: GraduationCreditProgress.empty,
          requirementsFailure: requirementsFailure);
    }
    return GraduationCreditReport(progress: buildGraduationCreditProgress(
      requirements: const [
        GraduationRequirement(index: 1, item: '美育选修', credit: 2),
        GraduationRequirement(index: 2, item: '学科开放选修', credit: 3),
        GraduationRequirement(index: 3, item: '合计', credit: 5, isTotal: true),
      ],
      taken: [for (var i = 0; i < 13; i++)
        TakenCourse(code: 'EX-$i', name: '合成课程$i', credit: 1, earned: 1)],
    ));
  }

  @override
  Future<RulesCatalog> rulesCatalog({
    String? assetsDirOverride, Future<String> Function(String)? assetReader,
  }) async => const RulesCatalog(groups: ['制度'], docs: _docs);

  @override
  Future<String> ruleMarkdown(RuleDoc doc, {
    String? assetsDirOverride, Future<String> Function(String)? assetReader,
  }) async {
    if (unreadable.contains(doc.id)) throw const FormatException('合成损坏文件');
    return doc.template == RuleTemplate.catalog ? _catalogMarkdown : _markdown;
  }

  @override
  Future<({String markdown, DocArticle article})> ruleArticle(
    RuleDoc doc, {String? assetsDirOverride, Future<String> Function(String)? assetReader}
  ) async {
    return (markdown: await ruleMarkdown(doc), article: const DocArticle(blocks: [], chapters: []));
  }
}

VolunteerActivity _activity(String name, {String start = '', String end = ''}) =>
    VolunteerActivity(index: 1, activityName: name, initiator: '示例发起人',
        responsiblePerson: '示例负责人', department: '示例部门', activityCategory: '示例类别',
        recognizedHours: '2', applicationStatus: '申请状态', recognitionStatus: '已认定',
        detailId: '示例内部编号', detailType: '', startDate: start, endDate: end);

void main() {
  late _Kernel kernel;
  setUp(() => kernel = _Kernel());
  final rules = RulesCommand();
  final graduation = GraduationCommand();
  final volunteer = VolunteerCommand();

  CliRunContext context(List<String> positionals, {bool cached = false}) => CliRunContext(
    kernel: kernel, verbose: false, diagnostics: StringBuffer(), now: DateTime(2026, 10, 15),
    commandRegistry: [rules, graduation, volunteer],
    options: CliOptions(positionals: positionals, flags: {
      if (cached) 'cached': 'true', 'account': _account,
    }),
  );

  Future<AiToolResult> call(String name, Map<String, Object?> args, {String? account = _account}) =>
      AiCliToolSet(parent: context(['ai'], cached: name != 'get_volunteer_hours'), account: account)
          .execute(AiToolCall(id: 'synthetic', name: name, arguments: jsonEncode(args)));

  Map<String, dynamic> data(AiToolResult r) {
    expect(r.ok, isTrue, reason: r.content);
    return jsonDecode(r.content) as Map<String, dynamic>;
  }

  test('GUI 索引通过原入口暴露有序小节，catalog 的标题保留在正文中', () async {
    final catalog = await kernel.rulesCatalog();
    final index = await gui.loadAiRuleIndex(catalog, loader: (key) =>
        kernel.ruleMarkdown(catalog.docs.singleWhere((doc) => doc.mdAsset == key)));
    final List<gui.RuleSection> sections = index.byId('r02')!.sections;
    expect(sections.take(6).map((s) => (s.index, s.path, s.body)), [
      (0, '', '前言${'甲' * 2100}不可见尾句'),
      (1, '总则', '章首正文'),
      (2, '总则 › 范围', '仅本节正文'),
      (3, '总则 › 范围 › 细则', '含 粗体 和 链接。'),
      (4, '总则 › 范围 › 细则', '第三段示例'),
      (5, '总则 › 范围 › 细则', '第四段不应传回'),
    ]);
    final table = index.byId('r01')!.sections.single;
    expect((table.index, table.path, table.body), (0, '', _catalogBody));
  });

  test('read_rule 标题精确优先，ID 优先及无效 ID 回退，嵌套同名小节按文档顺序返回', () async {
    final result = data(await call('read_rule',
        {'doc_id': 'missing', 'title': ' 合成规定 ', 'section': '范围'}, account: null));
    expect(result['id'], 'r02');
    expect(result['sections'], ['总则 › 范围', '总则 › 范围 › 细则', '总则 › 范围 › 细则']);
    expect(result['markdown'], '仅本节正文\n含 粗体 和 链接。\n第三段示例');
    expect(result, isNot(contains('originalAsset')));
    expect(result, isNot(contains('blocks')));
    expect(data(await call('read_rule', {'doc_id': 'r02', 'title': '附表'}))['id'], 'r02');
    expect(data(await call('read_rule', {'title': '附表'}))['id'], 'r01');
    expect(data(await call('read_rule', {'title': 'r02'}))['id'], 'r02');
    kernel.unreadable.add('r02');
    expect(data(await call('read_rule', {'doc_id': 'r02', 'title': '合成规定'}))['id'], 'r01');
    expect((await call('read_rule', {'section': '总则'})).ok, isFalse);
    expect((await call('read_rule', {'title': '没有这份文档'})).ok, isFalse);
  });

  test('read_rule 开头与长节限长、目录限量，未命中只提示目录；直接命令保留全文', () async {
    final paths = [
      '', '总则', '总则 › 范围', for (var i = 0; i < 3; i++) '总则 › 范围 › 细则',
      for (var i = 1; i <= 4; i++) '总则 › 长节（第 $i 段）',
      for (var i = 0; i < 60; i++) '总则 › 其余$i',
    ];
    final overview = data(await call('read_rule', {'doc_id': 'r02'}));
    expect(overview['sectionCount'], 70);
    expect(overview['openingSection'], '');
    expect(overview['markdown'], '前言${'甲' * 1998}…（本节较长，已被截断）');
    expect(overview['sections'], [...paths.take(40), '…（其余省略）']);
    final long = data(await call('read_rule', {'doc_id': 'r02', 'section': '长节'}));
    expect(long['sections'], ['总则 › 长节（第 1 段）', '总则 › 长节（第 2 段）', '总则 › 长节（第 3 段）']);
    expect(long['markdown'], [
      for (final char in ['乙', '丙', '丁']) '${char * 4000}…（本节较长，已被截断）',
    ].join('\n'));
    final miss = await call('read_rule', {'doc_id': 'r02', 'section': '仅本节正文'});
    expect(miss.ok, isFalse);
    expect(miss.content, '《合成规定》里没有标题含「仅本节正文」的小节。\n章节目录：\n'
        '${paths.take(60).join('\n')}\n…（其余省略）');
    final catalog = data(await call('read_rule', {'doc_id': 'r01'}));
    expect(catalog['sectionCount'], 1);
    expect(catalog['sections'], ['']);
    expect(catalog['markdown'], _catalogBody);
    expect((await rules.run(context(['rules', 'read', 'r02']))).data['markdown'], _markdown);
  });

  test('get_graduation_credits 只筛分项标题，仍报全量汇总和缺项，未归类最多十门', () async {
    final filtered = data(await call('get_graduation_credits', {'item': ' 美育 ', 'account': '2202500002'}));
    final row = (filtered['electives'] as List).single as Map;
    expect(row, containsPair('title', '美育选修'));
    expect(row, containsPair('required', 2));
    expect(row['rule'], isNotEmpty);
    expect(filtered['electiveRequired'], 5);
    expect(filtered['earnedTotal'], 13);
    expect(filtered['requirementsStatus'], 'available');
    expect(filtered['missing'], contains('curriculum'));
    expect(filtered['unmatchedCount'], 13);
    expect(filtered['unmatched'], hasLength(10));
    final none = data(await call('get_graduation_credits', {'item': '合成课程'}));
    expect(none['electives'], isEmpty);
    expect(none['message'], contains('没有分项名'));
    final direct = await graduation.run(context(['graduation'], cached: true));
    expect(data(await call('get_graduation_credits', {})), direct.data);
    expect(direct.data['electives'], hasLength(2));
    expect(direct.data['unmatched'], hasLength(13));
    kernel.requirementsFailure = GraduationRequirementsStatus.cacheMiss;
    final unavailable = await call('get_graduation_credits', {'item': '美育'});
    expect(unavailable.ok, isFalse);
    expect(unavailable.content, contains('本账号没有毕业学分要求快照'));
  });

  test('get_volunteer_hours 先统计全部，再按起始日（缺则用结束日）排序，限量返回', () async {
    kernel.volunteers.activities = [
      _activity('无日期'), _activity('上学年', start: '2025-12-10'),
      _activity('早开始', start: '2026-09-15', end: '2026-11-01'),
      _activity('最近的活动', start: '未填', end: '2026年10月3日'),
    ];
    final result = data(await call('get_volunteer_hours', {'limit': 1}));
    expect(result['activityCount'], 4);
    expect(result['totalHours'], 8);
    expect(result['currentYear'], 4);
    expect(result['previousYear'], 2);
    expect((result['activities'] as List).single, {
      'name': '最近的活动', 'category': '示例类别', 'recognizedHours': '2',
      'activityTimeText': '未填 ~ 2026年10月3日', 'recognitionStatus': '已认定',
    });
    final all = data(await call('get_volunteer_hours', {}))['activities'] as List;
    expect(all.map((a) => a['name']), ['最近的活动', '早开始', '上学年', '无日期']);
    final direct = (await volunteer.run(context(['volunteer']))).data['activities'] as List;
    expect(direct.first['name'], '无日期');
    expect(direct.first['responsiblePerson'], '示例负责人');
  });

  test('志愿默认 20、上限 100、无日期与空数据，越界或无账号均不读仓库', () async {
    kernel.volunteers.activities = [for (var i = 0; i < 101; i++) _activity('活动$i')];
    final defaultRows = data(await call('get_volunteer_hours', {}));
    expect(defaultRows['activities'], hasLength(20));
    expect(defaultRows['yearKnown'], false);
    expect(defaultRows['currentYear'], isNull);
    expect(defaultRows['totalHours'], 202);
    expect(data(await call('get_volunteer_hours', {'limit': 100}))['activities'], hasLength(100));
    final reads = kernel.volunteers.reads;
    for (final invalid in [0, 101, '2']) {
      expect((await call('get_volunteer_hours', {'limit': invalid})).ok, isFalse);
    }
    expect((await call('get_volunteer_hours', {}, account: null)).ok, isFalse);
    expect(kernel.volunteers.reads, reads);
    kernel.volunteers.activities = [];
    final empty = data(await call('get_volunteer_hours', {}));
    expect(empty['activities'], isEmpty);
    expect(empty['emptyState']['reason'], 'no_activities');
  });
}
