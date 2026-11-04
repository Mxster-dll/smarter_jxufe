/// 培养方案命令：`curriculum`（本专业教学计划：课程 + 学分 + 开课学期）。
///
/// 「本专业」怎么定位 = 与 GUI **同一套**：学籍缓存 → 学院按**名字**在教务列表里
/// 对上号 → 专业按名字对上号（`AppKernel.myPlanKey()`，口径抄自
/// `my_curriculum_provider.dart` 的 `myPlanKeyProvider`）。
///
/// 缓存优先：命中 `curriculums` / `curriculumTerms` 两个 box 就不联网；
/// `--refresh` 强制重抓。
library;

import 'package:smarter_jxufe/cli/cli_command.dart';
import 'package:smarter_jxufe/cli/cli_error.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';

/// `sjxufe curriculum` —— 本专业培养方案。
class CurriculumCommand extends CliCommand {
  @override
  String get name => 'curriculum';

  @override
  String get summary => '本专业培养方案（课程 + 学分 + 开课学期，缓存优先）';

  @override
  String get usage =>
      'sjxufe curriculum [--refresh] [--with-terms]\n'
      '  --refresh     强制联网重抓（默认命中本地缓存就不发请求）\n'
      '  --with-terms  一并返回每门课的开课学期（另一次教务请求；取不到就省略）';

  @override
  Future<CliCommandResult> run(CliRunContext ctx) async {
    final account = await ctx.ensureAccount();
    final key = await ctx.kernel.myPlanKey(account: account);
    if (key == null) {
      throw CliException(
        CliErrorCode.unavailable,
        '定位不到本专业（需要学籍缓存里的入学年级 / 学院 / 专业，且教务列表里能对上号）。',
        hint: '先跑一次 `sjxufe student --refresh` 把学籍缓存补上，再试。',
      );
    }

    final refresh = ctx.options.boolOf('refresh');
    final repo = await ctx.kernel.curriculumRepository(account: account);
    final result = await repo.getCurriculumIn(
      key.year,
      key.college,
      key.major,
      forceRefresh: refresh,
    );
    final failure = result.fold<Object?>((f) => f, (_) => null);
    if (failure != null) {
      throw CliException(
        CliErrorCode.network,
        '取培养方案失败：${(failure as dynamic).message ?? failure}',
        hint: '教务会话过期时先 `sjxufe login`；也可以先打开一次 App 的培养方案页把缓存建起来。',
      );
    }
    final curriculum = result.fold((_) => null, (c) => c);
    if (curriculum == null) {
      throw CliException(CliErrorCode.internal, '培养方案为空（解析可能失败）。');
    }

    List<String> terms = const [];
    Object? termsError;
    if (ctx.options.boolOf('with-terms')) {
      try {
        final r = await repo.getCourseSemestersIn(
          key.year,
          key.college,
          key.major,
          forceRefresh: refresh,
        );
        terms = r.fold((_) => const [], (list) => list);
      } catch (e) {
        termsError = '$e';
      }
    }

    final courses = _coursesJson(curriculum, terms: terms);
    final totalCredits = curriculum.courses.fold<double>(
      0,
      (sum, c) => sum + c.credit,
    );

    final data = <String, Object?>{
      'plan': {
        'year': key.year,
        'college': key.college.name,
        'collegeCode': key.college.code,
        'major': key.major.name,
        'majorCode': key.major.code,
      },
      'lastUpdated': curriculum.lastUpdated?.toIso8601String(),
      'courseCount': courses.length,
      'totalCredits': (totalCredits * 100).round() / 100,
      'courses': courses,
      if (termsError != null) 'termsError': termsError,
    };

    return CliCommandResult(
      data,
      meta: {
        'source': refresh ? 'network' : 'cache-or-network',
        'withTerms': ctx.options.boolOf('with-terms'),
      },
      human: [
        '${key.college.name} · ${key.major.name} · ${key.year} 级培养方案',
        '共 ${courses.length} 门 / ${(totalCredits * 100).round() / 100} 学分',
        '',
        for (final c in courses.take(40))
          '${(c['term'] as String?)?.padRight(10) ?? '          '}${c['name']}（${c['credit']} 学分）',
        if (courses.length > 40) '…还有 ${courses.length - 40} 门',
      ].join('\n'),
    );
  }

  /// 课程 → JSON。字段取「有信息量且稳定」的那几个；
  /// 课程类别（`mainCategory` 等）保留原文，方便 agent 自己归类。
  static List<Map<String, Object?>> _coursesJson(
    Curriculum curriculum, {
    required List<String> terms,
  }) {
    final out = <Map<String, Object?>>[];
    for (var i = 0; i < curriculum.courses.length; i++) {
      final c = curriculum.courses[i];
      out.add({
        'code': c.code,
        'name': c.name,
        'credit': c.credit,
        if (i < terms.length && terms[i].trim().isNotEmpty)
          'term': terms[i].trim(),
        'category': [
          c.mainCategory,
          c.subCategory,
          if (c.tertiaryCategory != null && c.tertiaryCategory!.isNotEmpty)
            c.tertiaryCategory!,
        ].where((s) => s.isNotEmpty).join('/'),
        'requirement': c.requirement.name,
        'nature': c.nature.name,
        'assessment': c.assessmentMethod.name,
      });
    }
    return out;
  }
}
