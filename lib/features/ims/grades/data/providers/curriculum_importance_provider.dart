import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/curriculum/data/providers/my_curriculum_provider.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';

/// 课程代码 → 课程地位（主干 / 非主干），来自**本专业培养方案**。
///
/// 2026-09-17 从 `grades_screen.dart` 的私有 `_curriculumImportanceMapProvider`
/// 原样迁出并公开：推免成绩页要用同一份口径算推免加权（主干×0.7 + 非主干×0.3），
/// 各写一份必然漂移。
///
/// 链路（与 §5「教务数据来源速查」一致）：学籍 → 学院按名匹配 → 专业按名匹配
/// → 培养方案（**命中本地缓存直接返回，离线可用**）。未定位到专业返回 null，
/// 已定位但仓库取表失败返回空映射。调用方按「无课程地位信息」处理（此时推免加权降级为全部按非主干算，
/// 页面必须提示而不是静默给一个错数）。
final curriculumImportanceMapProvider =
    FutureProvider<Map<String, CourseImportance>?>((ref) async {
      final curriculumResult = await loadMyCurriculum(ref);
      if (curriculumResult == null) return null;
      return curriculumResult.fold((_) => {}, curriculumImportanceOf);
    });
