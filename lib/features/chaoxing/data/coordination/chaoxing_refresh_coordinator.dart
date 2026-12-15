import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/coordination/chaoxing_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_scan.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

/// Course selection, rotating scan window, bounded workers and lossless merging.
/// Read callbacks are the test seam; HTTP, session renewal and Hive stay outside.
class ChaoxingRefreshCoordinator {
  ChaoxingRefreshCoordinator({
    required Future<List<ChaoxingWork>> Function(ChaoxingCourse) readWorks,
    required Future<List<ChaoxingSign>> Function(ChaoxingCourse) readSigns,
    required this.concurrency,
    required this.scanWindow,
    required this.currentTermCode,
  }) : _readWorks = readWorks, _readSigns = readSigns;

  final Future<List<ChaoxingWork>> Function(ChaoxingCourse) _readWorks;
  final Future<List<ChaoxingSign>> Function(ChaoxingCourse) _readSigns;
  final int concurrency;
  final int scanWindow;
  final String currentTermCode;
  int _scanCursor = 0;

  /// 逐课扫描（**作业 + 签到**，只扫当下学期 + 并发 + 逐课容错）。
  ///
  /// 合并口径（本轮结果与旧数据的关系，**唯一实现，别在别处再拼**）：
  /// - 本轮**扫过**的课 → 一律采信本轮结果（哪怕它是「真空课」的空列表）；
  /// - 本轮**没跑到**的课（窗口外，一学期选课 > 20 门才会出现）→ 沿用旧作业，
  ///   记进 `pendingCourseKeys`；
  /// - 本轮**失败**的课 → 沿用旧作业，记进 `failedCourseKeys`；
  /// - **不在扫描范围内**的课（非当下学期）→ 沿用旧作业，记进 `skippedCourseKeys`。
  ///
  /// ⚠ 每门课两个请求：作业 2 个（课程详情 + 作业列表）、签到 1 个（统计列表含个人状态）。
  /// **两者各自容错**：签到失败不影响该课的作业（反之亦然），失败分别记进
  /// `failedSignCourseKeys` / `failedCourseKeys` —— 合成一句话会把
  /// 「作业拿到了但签到没拿到」说成整门课失败。
  ///
  /// ⚠ [currentTermCode] 非空时课程池先按学期筛一遍（实测 35 门 → 12 门 = 24 个请求，
  /// 一次扫完、不再轮转）—— 这是「刷新一次拿全」的关键，见 `chaoxing_scan.dart`。
  /// 当下学期一门课都没有（暑假/新学期课程还没建）时**不筛**，否则会变成什么都不扫。
  ///
  /// ⚠ 一旦某门课**命中风控**（[ChaoxingChallengedException]）立刻**收手**：
  /// 实测风控窗口内后续请求会全部失败（60 秒内 60/60 全中），继续打完剩下的请求
  /// 既白等、又可能延长窗口。此时 `challenged = true`，剩下的课全部按「没跑到」处理
  /// —— **本轮已经拿到的数据照样算数**（不再整次作废）。
  Future<ChaoxingScanResult> scan(
    List<ChaoxingCourse> courses, {
    ChaoxingSnapshot? previous,
    void Function(ChaoxingProgress progress)? onProgress,
  }) async {
    if (courses.isEmpty) {
      return const ChaoxingScanResult(works: [], failedCourseKeys: []);
    }

    // 课程池：当下学期（+ 学期认不出的课）。判不出学期或一门都不匹配时**不筛**。
    final plan = chaoxingScanPlan(courses, currentTermCode: currentTermCode);
    final skipped = plan.skipped;
    final pool = plan.targets;
    final total = pool.length;

    // 这一轮要扫的下标：从游标开始按顺序取 window 个（绕回），然后游标前进。
    // ⚠ 窗口装得下整个课程池时（只扫当下学期时的常态）`window == total`，
    // 游标推回 0 → **每轮都是同一批全量**，不再有两轮才凑齐的问题。
    final window = scanWindow <= 0 || scanWindow >= total ? total : scanWindow;
    final targets = [for (var i = 0; i < window; i++) (_scanCursor + i) % total];
    _scanCursor = (_scanCursor + window) % total;

    onProgress?.call(
      ChaoxingProgress(phase: ChaoxingPhase.works, done: 0, total: targets.length),
    );

    final works = <ChaoxingWork>[];
    final signs = <ChaoxingSign>[];
    final failed = <String>[];
    final failedSigns = <String>[];
    /// **扫成功**的课（只有这些课的数据才允许替换旧数据）。
    final okIds = <String>{};
    // 签到按课班，不按 courseId：同课另一班失败时仍须保留其数据。
    final okSignKeys = <String>{};
    final okSignCourseIds = <String>{};
    var challenged = false;
    var done = 0;
    var next = 0;

    Future<void> worker() async {
      while (true) {
        if (challenged) return; // 已撞风控：不再发新请求
        final index = next;
        next += 1;
        if (index >= targets.length) return;
        final course = pool[targets[index]];
        try {
          works.addAll(await _readWorks(course));
          okIds.add(course.courseId);
        } on ChaoxingChallengedException catch (e) {
          challenged = true;
          failed.add(course.key);
          appLog('[chaoxing] 命中风控，作业扫描提前收手：$e');
        } catch (e) {
          failed.add(course.key);
          appLog('[chaoxing] 课程 ${course.key} 作业扫描失败：$e');
        }
        // 签到清单（1 个请求）：作业那一步撞了风控就不再发。
        if (!challenged) {
          try {
            signs.addAll(await _readSigns(course));
            okSignKeys.add(course.key);
            okSignCourseIds.add(course.courseId);
          } on ChaoxingChallengedException catch (e) {
            challenged = true;
            failedSigns.add(course.key);
            appLog('[chaoxing] 命中风控，签到扫描提前收手：$e');
          } catch (e) {
            failedSigns.add(course.key);
            appLog('[chaoxing] 课程 ${course.key} 签到清单失败：$e');
          }
        }
        done += 1;
        onProgress?.call(
          ChaoxingProgress(phase: ChaoxingPhase.works, done: done, total: targets.length),
        );
      }
    }

    final lanes = concurrency < 1 ? 1 : (concurrency > targets.length ? targets.length : concurrency);
    await Future.wait([for (var i = 0; i < lanes; i++) worker()]);

    // ⚠ 兜底口径（本 bug 的修复要点）：**只要某门课本轮没扫成功，它的旧作业就原样搬过来**
    // —— 无论是「窗口外没轮到」还是「扫了但失败/被风控拦下」。所以刷新永远不会让
    // 作业凭空消失；只有「扫成功 + 页面确认」才允许替换（哪怕是替换成空）。
    // 签到用**另一套**成功键（两个请求各自成功/失败）。
    if (previous != null) {
      if (previous.works.isNotEmpty) {
        works.addAll([
          for (final w in previous.works)
            if (!okIds.contains(w.courseId)) w,
        ]);
      }
      if (previous.signs.isNotEmpty) {
        signs.addAll([
          for (final s in previous.signs)
            if (s.classId.isEmpty ? !okSignCourseIds.contains(s.courseId)
                : !okSignKeys.contains('${s.courseId}/${s.classId}')) s,
        ]);
      }
    }

    // 待补齐 = **课程池里**本轮既没扫成功、也没记失败的课（窗口外 + 撞风控后没发出去的）。
    // ⚠ 只数课程池：非当下学期的课不在池里，它们是**有意不扫**（记 skipped），
    // 不该被说成「下一轮会扫」。
    final failedIds = {for (final key in failed) key.split('/').first};
    final pending = <String>[
      for (final c in pool)
        if (!okIds.contains(c.courseId) && !failedIds.contains(c.courseId)) c.key,
    ];
    final knownKeys = {for (final course in courses) course.key};
    final failedSignKeys = failedSigns.toSet();
    bool keepSignCoverage(String key) => knownKeys.contains(key) &&
        !okSignKeys.contains(key) && !failedSignKeys.contains(key);
    return ChaoxingScanResult(
      works: works,
      signs: signs,
      failedCourseKeys: failed,
      failedSignCourseKeys: [
        ...failedSigns,
        ...?previous?.failedSignCourseKeys.where(keepSignCoverage),
      ],
      confirmedSignCourseKeys: [
        ...okSignKeys,
        ...?previous?.confirmedSignCourseKeys.where(keepSignCoverage),
      ],
      pendingCourseKeys: pending,
      skippedCourseKeys: [for (final c in skipped) c.key],
      challenged: challenged,
    );
  }

}

/// 作业扫描结果。
class ChaoxingScanResult {
  const ChaoxingScanResult({
    required this.works,
    this.signs = const [],
    required this.failedCourseKeys,
    this.failedSignCourseKeys = const [],
    this.confirmedSignCourseKeys = const [],
    this.pendingCourseKeys = const [],
    this.skippedCourseKeys = const [],
    this.challenged = false,
  });

  final List<ChaoxingWork> works;

  /// 本轮扫到的签到（扫成功的课采用本轮；其余沿用旧数据）。
  final List<ChaoxingSign> signs;

  final List<String> failedCourseKeys;

  /// 签到清单失败的课程键（与 [failedCourseKeys] 分开记）。
  final List<String> failedSignCourseKeys;

  /// 已成功确认签到清单的课班（未尝试的课班沿用之前的确认）。
  final List<String> confirmedSignCourseKeys;

  /// 本轮窗口外（或撞风控后收手）而**没跑到**的课程键 —— 数据用的是上一次的。
  final List<String> pendingCourseKeys;

  /// **不在扫描范围内**的课程键（非当下学期）—— 下一轮也不会扫。
  final List<String> skippedCourseKeys;

  /// 扫描中途撞上风控（请求被验证码页拦下）→ 后续课程一律沿用旧数据。
  final bool challenged;
}
