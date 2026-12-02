/// 分数估计 · providers：Hive box 与 store 装配。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import '../../../core/network/current_account_provider.dart';
import '../../ims/grades/data/providers/grades_box_provider.dart';
import '../../ims/grades/data/providers/practice_course_filter_provider.dart';
import '../domain/ge_models.dart';
import 'ge_curriculum.dart';
import 'ge_prior_grades.dart';
import 'ge_store.dart';

/// 分数估计的本地 box（**按账号隔离**：本人录的课程与预估分不该跨账号串）。
///
/// 见 `core/storage/account_scoped_box.dart`：box 名 = `score_estimate_<账号>`，
/// 账号未确定时用 `score_estimate__none`；旧的全局 box 会被第一个打开的账号
/// 迁移认领一次。切号 → `currentAccountProvider` 变化 → 本 provider 重跑。
final geBoxProvider = FutureProvider<Box<String>>((ref) async =>
    (await ref.watch(geStoreProvider.future)).box);

final geStoreProvider = FutureProvider<GeStore>(
  (ref) => AppKernel.instance.geStore(ref.watch(currentAccountProvider)),
);

/// 全部课程（按创建先后）；写库后在 UI 侧同步本地列表/重新 load 保持一致。
final geCoursesProvider = FutureProvider<List<GeCourse>>((ref) async {
  final store = await ref.watch(geStoreProvider.future);
  return store.loadCourses();
});

/// 教务成绩缓存中的「已出成绩」（离线可读），用于与估计分合计总加权平均。
///
/// 复用成绩页的 `gradesBoxProvider`（同一 Hive box 实例），并已按成绩页的
/// 排除课程口径过滤（见 ge_prior_grades.dart）。若该 provider 链路异常，
/// 回退到直接按 box 名打开，避免「合计里没有教务成绩」的静默失败。
final gePriorGradesProvider = FutureProvider<List<GePriorGrade>>((ref) async {
  // 实践类课程由**本专业实践环节表**推导（拿不到 = 历史那份名单，行为不变）。
  final filter = ref.watch(practiceCourseFilterProvider);
  try {
    final box = await ref.watch(gradesBoxProvider.future);
    return gePriorGradesFromBox(box, filter: filter);
  } catch (e) {
    debugPrint('[score_estimate] gradesBoxProvider 链路失败，回退直连 box：$e');
    return loadGePriorGrades(
      account: ref.read(currentAccountProvider),
      filter: filter,
    );
  }
});

/// 本专业培养方案的学分索引（课程代码 / 课程名 → 学分）。
///
/// 与成绩页共用本专业培养方案查询。培养方案命中本地
/// 缓存时**不发网络**（CurriculumRepository.getCurriculumIn 先查缓存），
/// 因此离线也能拿到学分。任一步失败都返回空索引，不阻塞课程列表与加权计算
/// （此时界面回退到课程自身记录的学分）。
final geCurriculumIndexProvider = FutureProvider<GeCurriculumIndex>(
  (ref) => AppKernel.instance.geCurriculumIndex(ref.watch(currentAccountProvider)),
);
