/// 学习通 · providers（唯一装配点）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';

import 'chaoxing_dependencies.dart';
import 'chaoxing_controller.dart';

/// 作业题目（打开作业详情页时**自动取**）的 provider。
///
/// - **进入页面即取**（用户 2026-10-17：「我希望打开作业详情页自动获取题目」），
///   成本 = **2~4 个请求**：热缓存时 `/work/isExpire` + 做题页；冷启动还需补课程入口
///   与作业列表页，以取得做题页模板签名（它与课程入口签名不同）。
///   **绝不进刷新链**：一次全扫已经 ~24 个请求，逐份 +1 必然撞 ≈60/窗口 的风控。
/// - `keepAlive()`：**同一个进程内再看同一份作业不再请求**（否则反复进出详情页 = 反复 2 个
///   请求，早晚撞风控）。要看学习通上的最新状态 → 题目卡右上角刷新（`ref.invalidate`）。
/// - ⚠ **门控不是错误**：章节任务点没达标时仓库返回一张 `gate.open == false` 的空卷，
///   界面照学习通原话显示「章节任务点未完成 N%，不能做作业。」——别写成「加载失败」。
typedef ChaoxingWorkPaperKey = ({
  String courseId,
  String workId,
  String answerId,
  String redit,
});

final chaoxingWorkPaperProvider =
    FutureProvider.family<ChaoxingWorkPaper, ChaoxingWorkPaperKey>((
      ref,
      key,
    ) async {
      ref.keepAlive();
      final repository = await ref.watch(chaoxingRepositoryProvider.future);
          // The controller reads the disk cache asynchronously. Wait for its
          // first snapshot rather than treating the initial loading state as
          // an empty course list.
          final snapshot = await ref.watch(chaoxingControllerProvider.future);
          final course = snapshot.courses
              .where((c) => c.courseId == key.courseId)
              .firstOrNull;
          if (course == null) {
            throw ChaoxingPageException(
              '这门课不在本次扫描范围（当下学期之外）——先刷新一次学习通再试',
            );
          }
          // 快照里没有这条作业也能取（从通知页跳进来时就是这种情形）：
          // 用 key 里的字段把 work 还原出来（做题页只用到这几个值）。
          final work =
              snapshot.works
                  .where(
                    (w) =>
                        w.workId == key.workId && w.courseId == key.courseId,
                  )
                  .firstOrNull ??
              ChaoxingWork(
                workId: key.workId,
                title: '',
                courseId: key.courseId,
                courseName: course.name,
                answerId: key.answerId,
                redit: key.redit,
              );
          return repository.workPaper(course, work);
        });

/// 课程页的**章节与任务点进度**（打开课程页时自动取；2026-10-17 立）。
///
/// - 成本 = **1 个请求**（`/mooc2-ans/mycourse/studentcourse`，HTML），**不进刷新链**；
/// - `keepAlive()`：同一进程内再看同一门课不再请求（要看最新进度点卡片右上角刷新）；
/// - ⚠ 学习通这一页**一次只返回一章** —— 界面必须如实写（别让人以为「这门课只有一章」）。
final chaoxingCourseProgressProvider =
    FutureProvider.family<ChaoxingCourseProgress, String>((ref, courseId) async {
      ref.keepAlive();
      final repository = await ref.watch(chaoxingRepositoryProvider.future);
      final snapshot =
          ref.read(chaoxingControllerProvider).valueOrNull ??
          ChaoxingSnapshot.empty;
      final course = snapshot.courses
          .where((c) => c.courseId == courseId)
          .firstOrNull;
      if (course == null) {
        throw ChaoxingPageException('这门课不在本次扫描范围 —— 先刷新一次学习通再试');
      }
      return repository.courseProgress(course);
    });

/// 课程页的**资料清单**（打开课程页的「资料」分类时取；2026-10-17 立）。
///
/// - 成本 = **1 个请求**（`/mooc2-ans/coursedata/stu-datalist`，HTML 表格），**不进刷新链**；
/// - `keepAlive()`：同进程内再看同一门课不再请求（要看最新点卡片右上角刷新）；
/// - ⚠ 只读：那一页的「移动 / 删除」按钮对应的接口**永不调用**。
final chaoxingCourseMaterialProvider =
    FutureProvider.family<ChaoxingCourseMaterial, String>((ref, courseId) async {
      ref.keepAlive();
      final repository = await ref.watch(chaoxingRepositoryProvider.future);
      final snapshot =
          ref.read(chaoxingControllerProvider).valueOrNull ??
          ChaoxingSnapshot.empty;
      final course = snapshot.courses
          .where((c) => c.courseId == courseId)
          .firstOrNull;
      if (course == null) {
        throw ChaoxingPageException('这门课不在本次扫描范围 —— 先刷新一次学习通再试');
      }
      return repository.courseMaterial(course);
    });

/// 课程页的**学习记录**（打开课程页的「学习记录」分类时取；2026-10-17 立）。
///
/// - 成本 = **页面 + 四个统计请求**，首次可能额外取一次章节页取得stuenc；
///   **不进刷新链**；`keepAlive()`：同进程内再看同一门课不再请求；
/// - contextPath/pEnc来自页面HTML，XHR使用该页面的真实Referer；统计异常时不显示占位数据；
final chaoxingCourseStudyProvider =
    FutureProvider.family<ChaoxingCourseStudy, String>((ref, courseId) async {
      ref.keepAlive();
      final repository = await ref.watch(chaoxingRepositoryProvider.future);
      final snapshot =
          ref.read(chaoxingControllerProvider).valueOrNull ??
          ChaoxingSnapshot.empty;
      final course = snapshot.courses
          .where((c) => c.courseId == courseId)
          .firstOrNull;
      if (course == null) {
        throw ChaoxingPageException('这门课不在本次扫描范围 —— 先刷新一次学习通再试');
      }
      return repository.courseStudy(course);
    });
