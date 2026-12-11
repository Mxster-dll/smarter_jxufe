import 'package:smarter_jxufe/features/ai/domain/ai_tool_result.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_browse.dart';
import 'package:smarter_jxufe/features/ims/graduation_requirements/domain/credit_progress.dart' show creditTextOf;

const aiCurriculumDefaultLimit = 80;
const aiCurriculumMaxLimit = 300;
const aiCurriculumProperties = {
  'course': {'type': 'string', 'description': '只看课程名或课程代码包含该关键词的课'},
  'requirement': {
    'type': 'string', 'description': '按修读性质过滤',
    'enum': ['必修课', '选修课', '限选课', '任选课', '专业方向'],
  },
  'category': {'type': 'string', 'description': '按课程类别（大类）包含匹配'},
  'limit': {
    'type': 'integer', 'description': '最多列多少门，按学分从高到低',
    'default': aiCurriculumDefaultLimit, 'minimum': 1, 'maximum': aiCurriculumMaxLimit,
  },
};

/// Both assistants render the same ranked list. The CLI can also supply its
/// existing browse selection (including term assignments and quick filters).
AiToolResult describeAiCurriculum(
  Curriculum plan, {
  String? course,
  String? requirement,
  String? category,
  int limit = aiCurriculumDefaultLimit,
  CurriculumBrowseResult? browse,
  CurriculumSummary? summary,
  CurriculumGroupMode groupMode = CurriculumGroupMode.flat,
}) {
  if (limit < 1 || limit > aiCurriculumMaxLimit) {
    return const AiToolResult.fail('limit 须为 1 到 $aiCurriculumMaxLimit 的整数。');
  }
  if (plan.courses.isEmpty) {
    return AiToolResult.fail('培养方案里没有课程条目（${plan.majorName}，${plan.year} 级）。');
  }
  final totals = summary ?? summarizeCurriculum(plan.courses);
  final counts = <String, int>{};
  for (final c in plan.courses) {
    final label = c.mainCategory.trim().isEmpty ? '未分类' : c.mainCategory.trim();
    counts[label] = (counts[label] ?? 0) + 1;
  }
  final buffer = StringBuffer()
    ..writeln('【培养方案】${plan.majorName}（${plan.year} 级 · ${plan.collegeName}）')
    ..writeln('共 ${totals.totalCount} 门课 / ${creditTextOf(totals.totalCredits)} 学分。');
  if (browse != null) {
    buffer.writeln('必修 ${totals.compulsoryCount} 门 / ${creditTextOf(totals.compulsoryCredits)} 学分，'
        '非必修 ${totals.otherCount} 门 / ${creditTextOf(totals.otherCredits)} 学分，主干 ${totals.coreCount} 门。');
  }
  final categories = [...totals.categoryShares]..sort((a, b) => a.label.compareTo(b.label));
  for (final share in categories) {
    buffer.writeln('· ${share.label}：${counts[share.label]} 门 / ${creditTextOf(share.credits)} 学分');
  }

  final candidates = browse == null
      ? plan.courses.indexed.map((entry) => CurriculumCourseItem(
          index: entry.$1 + 1, course: entry.$2,
        ))
      : browse.sections.expand((section) => section.groups).expand((group) => group.items);
  final matches = <CurriculumCourseItem>[];
  var matchedCredits = 0.0;
  for (final row in candidates) {
    final c = row.course;
    if (course != null && !c.name.contains(course) && !c.code.contains(course)) continue;
    if (requirement != null && c.requirement.displayName != requirement) continue;
    if (category != null && !c.mainCategory.contains(category)) continue;
    matches.add(row);
    matchedCredits += c.credit;
  }
  matches.sort((a, b) {
    final byCredit = b.course.credit.compareTo(a.course.credit);
    return byCredit == 0 ? a.index.compareTo(b.index) : byCredit;
  });
  final filters = [
    if (course != null) '名称或代码含「$course」',
    ?requirement,
    if (category != null) '类别含「$category」',
  ];
  final suffix = filters.isEmpty ? '' : '（${filters.join('，')}）';
  buffer.writeln();
  if (matches.isEmpty) {
    buffer.writeln('没有符合条件的课程$suffix。');
    return AiToolResult.ok(buffer.toString());
  }
  buffer.writeln('课程清单$suffix：${matches.length} 门'
      '${browse == null ? '' : ' / ${creditTextOf(matchedCredits)} 学分'}'
      '${matches.length > limit ? '，下面只列学分最高的 $limit 门' : ''}');
  final ranks = <int, int>{};
  final grouped = browse != null && groupMode != CurriculumGroupMode.flat;
  for (final row in matches.take(limit)) {
    if (grouped) ranks[row.index] = ranks.length + 1;
    final c = row.course;
    buffer.writeln('· ${c.name}（${c.code}）${creditTextOf(c.credit)} 学分'
        ' · ${c.requirement.displayName} · ${c.mainCategory}'
        '${c.subCategory.trim().isEmpty ? '' : ' / ${c.subCategory}'}'
        '${(c.tertiaryCategory ?? '').trim().isEmpty ? '' : ' / ${c.tertiaryCategory}'}'
        ' · ${c.nature.displayName} · ${c.importance.displayName} · ${c.assessmentMethod.displayName}'
        '${grouped ? ' [${ranks[row.index]}]' : ''}');
  }
  // Reference the displayed rows once, even when groups interleave by credit.
  if (grouped) {
    buffer.writeln('${groupMode.label}（清单序号）：');
    for (final section in browse.sections) {
      for (final group in section.groups) {
        final listed = [for (final item in group.items) ?ranks[item.index]]..sort();
        if (listed.isNotEmpty) {
          buffer.writeln('· ${section.title} / ${group.title}：${listed.join('、')}');
        }
      }
    }
  }
  return AiToolResult.ok(buffer.toString(), ui: {
    'kind': 'curriculum', 'count': matches.length, 'credits': totals.totalCredits,
  });
}
