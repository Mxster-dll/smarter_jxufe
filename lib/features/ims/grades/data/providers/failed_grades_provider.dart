/// 挂科记录（成绩表里获得学分为 0 的行）—— 推免页与毕业学分页共用。
///
/// 2026-10-08 立。判据见 `domain/failed_grade.dart`；数据源 = 成绩页写入的
/// Hive `Box<String>`（`grades|<enrollYear>|...` 键，值与成绩页**同一份缓存**）。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/ims/grades/data/failed_grades.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/grades_box_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/failed_grade.dart';

/// 从成绩缓存里挑出全部挂科记录；[box] 为 null 时返回空列表。
///
/// ⚠ **不去重**：同一门课挂过两次就是两条记录（推免看的是「有没有挂过」）。
List<FailedGrade> failedGradesFromBox(Box<String>? box) {
  return readFailedGrades(box).records;
}

/// 挂科记录（读不到就是空表 —— 页面据此**不显示**警示，而不是报错）。
final failedGradesProvider = FutureProvider<List<FailedGrade>>((ref) async {
  try {
    final box = await ref.watch(gradesBoxProvider.future);
    return failedGradesFromBox(box);
  } catch (e) {
    debugPrint('[failed_grades] 取挂科记录失败：$e');
    return const [];
  }
});
