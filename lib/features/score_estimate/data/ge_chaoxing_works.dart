/// 分数估计 · 学习通作业成绩的来源（只读）。
///
/// 数据来源：**学习通页写下的 Hive 快照缓存**（box `chaoxing_<账号>` 的单 key
/// `snapshot`，见 `features/chaoxing/data/chaoxing_store.dart` 与 §30）。
///
/// ⚠ **本文件一个网络请求都不发**：超星有累计请求预算（≈60 个/窗口，超了就回
/// 「请输入图片中的验证码」的 202 页），作业数据只能沿用「学习通」页最近一次取数的
/// 结果 —— 所以界面上必须显示快照的取数时刻（[GeChaoxingHomework.fetchedAt]），
/// 不能假装它是最新的。
///
/// 口径：
/// - 只有「**已完成**」且有分数的作业参与平均（待做 / 待批阅 / 认不出的状态一律不算，
///   否则会把「还没批」当成 0 分）；
/// - 均分 = 已批作业分数的算术平均（学习通作业分是百分制，越界值 clamp 到 0~100）；
/// - 课程名匹配：教务课程名 ↔ 学习通课程名（已去掉学期前缀），先全等、再包含，
///   多门命中时取「已评分作业最多」的那门，并合并**同学期**的多教学班。
library;

import 'package:flutter/foundation.dart';

import '../../chaoxing/data/chaoxing_store.dart';
import '../../chaoxing/domain/chaoxing_course.dart';
import '../../chaoxing/domain/chaoxing_snapshot.dart';
import '../../chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/domain/entities/course_ref.dart';

/// 一门课在学习通里的作业成绩。
class GeChaoxingHomework {
  const GeChaoxingHomework({
    required this.courseId,
    required this.courseIds,
    required this.courseName,
    required this.average,
    required this.works,
    this.fetchedAt,
  });

  /// 主课程 id（展示用；多教学班合并时取第一条）。
  final String courseId;

  /// 参与的课程 id（同课多教学班时会多于一条）。
  final List<String> courseIds;

  /// 学习通里的课程名（已去学期前缀）。
  final String courseName;

  /// 作业均分（百分制）。
  final double average;

  /// 参与平均的作业（已完成且有分数），按截止时间升序。
  final List<ChaoxingWork> works;

  /// 快照取数时刻（null = 缓存里没记）。
  final DateTime? fetchedAt;

  /// 参与平均的作业条数。
  int get count => works.length;

  @override
  String toString() =>
      'GeChaoxingHomework($courseName, ${works.length} 条, 均分 $average)';
}

/// 课程名归一的**唯一实现**已搬到实体层 `lib/domain/entities/course_ref.dart` 的
/// `normalizeCourseNameOf`（课程身份要它当归一键，而实体层不许 import feature）。
///
/// ⚠ **本文件不再留 `geNormalizeCourseName` 转发**（2026-10-11 二刀）：
/// 匹配改用 [matchCourseName] 之后，那个旧名**一个调用方都没有了** ——
/// 留着一个没人用的转发就是本仓最反对的「陈旧件」。测试也已改用新名。
/// 口径一个字没变，只是名字与位置搬了家。

/// 按课程分组「已批阅且有分数」的作业；空快照 → 空表。
///
/// ⚠ 只认 [ChaoxingWorkStatus.done]：把「待批阅」当成 0 分会把均分算低。
Map<String, List<ChaoxingWork>> geScoredWorksByCourse(
  ChaoxingSnapshot? snapshot,
) {
  final out = <String, List<ChaoxingWork>>{};
  if (snapshot == null) return out;
  for (final w in snapshot.works) {
    if (w.status != ChaoxingWorkStatus.done) continue;
    final s = w.score;
    if (s == null || !s.isFinite) continue;
    if (w.courseId.isEmpty) continue;
    (out[w.courseId] ??= <ChaoxingWork>[]).add(w);
  }
  return out;
}

/// 教务课程名 → 学习通课程（可能多条：同课多教学班）。
///
/// 匹配顺序：① 归一后全等；② 归一后互相包含（`线性代数` ↔ `线性代数(工)`）；
/// 都没命中 → 空表（**宁可不要，也不要猜错课**）。多门命中时先按「已评分作业条数」
/// 排序，再取与它**同学期**的全部课程（合并重复教学班，避免跨学期混算）。
///
/// ⚠ **2026-10-11 起这两档判据改用实体层的 [matchCourseName]**（课程身份的唯一口径）：
/// 原先是本文件内联写的 `n == target` / `n.contains(target) || target.contains(n)` ——
/// 与 `CourseRef` 的 `matchCourseName` 是**同一套逻辑的第二份实现**。
/// 收口后「教务 ↔ 学习通」这门课的认法只有一个出处，改一次两处生效。
List<ChaoxingCourse> geMatchChaoxingCourses(
  List<ChaoxingCourse> courses,
  String courseName, {
  Map<String, List<ChaoxingWork>> scored = const {},
}) {
  if (courses.isEmpty) return const [];
  final exact = <ChaoxingCourse>[];
  final loose = <ChaoxingCourse>[];
  for (final c in courses) {
    switch (matchCourseName(courseName, c.displayName)) {
      case CourseNameMatch.exact:
        exact.add(c);
      case CourseNameMatch.fuzzy:
        loose.add(c);
      case CourseNameMatch.none:
        continue; // 认不出就不进池 —— 「宁可不要，也不要猜错课」
    }
  }
  final pool = exact.isNotEmpty ? exact : loose;
  if (pool.isEmpty) return const [];
  if (pool.length == 1) return pool;

  final sorted = [...pool]..sort((a, b) {
    final d =
        (scored[b.courseId]?.length ?? 0) - (scored[a.courseId]?.length ?? 0);
    if (d != 0) return d;
    return a.courseId.compareTo(b.courseId);
  });
  final best = sorted.first;
  final sameTerm = [
    for (final c in pool)
      if (c.termCode == best.termCode) c,
  ]..sort((a, b) => a.courseId.compareTo(b.courseId));
  return sameTerm.isEmpty ? [best] : sameTerm;
}

/// 从快照里取这门课的作业成绩；null = 没缓存 / 名字对不上 / 没有已评分作业。
GeChaoxingHomework? geChaoxingHomeworkFor(
  ChaoxingSnapshot? snapshot,
  String courseName,
) {
  if (snapshot == null) return null;
  final scored = geScoredWorksByCourse(snapshot);
  final matched = geMatchChaoxingCourses(
    snapshot.courses,
    courseName,
    scored: scored,
  );
  if (matched.isEmpty) return null;

  final works = <ChaoxingWork>[];
  final seen = <String>{};
  for (final c in matched) {
    for (final w in scored[c.courseId] ?? const <ChaoxingWork>[]) {
      // 同课多教学班时同一份作业会出现多次（workId 相同）→ 只算一次。
      if (w.workId.isEmpty || seen.add(w.workId)) works.add(w);
    }
  }
  if (works.isEmpty) return null;
  works.sort((a, b) {
    final da = a.dueAt;
    final db = b.dueAt;
    if (da == null && db == null) return a.title.compareTo(b.title);
    if (da == null) return 1;
    if (db == null) return -1;
    return da.compareTo(db);
  });

  var sum = 0.0;
  for (final w in works) {
    sum += w.score!.clamp(0.0, 100.0);
  }
  return GeChaoxingHomework(
    courseId: matched.first.courseId,
    courseIds: [for (final c in matched) c.courseId],
    courseName: matched.first.displayName,
    average: sum / works.length,
    works: works,
    fetchedAt: snapshot.fetchedAt,
  );
}

/// 读学习通快照缓存（离线；任何异常 → null，不抛）。
Future<ChaoxingSnapshot?> loadGeChaoxingSnapshot({String? account}) async {
  try {
    final store = await ChaoxingStore.open(account);
    return await store.load();
  } catch (e) {
    debugPrint('[score_estimate] 读学习通作业缓存失败：$e');
    return null;
  }
}
