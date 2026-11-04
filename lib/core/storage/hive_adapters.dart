/// Hive 类型适配器注册（**纯 Dart**，GUI 与 CLI 共用）。
///
/// 原先这段在 `core/storage/hive_initializer.dart` 的私有方法里，而那个文件依赖
/// `hive_flutter`（只为 `initFlutter`），因此 CLI 入口用不了。适配器本身只依赖
/// `hive` 与领域模型，搬出来后两边都调它。
///
/// ⚠ **必须幂等**：`Hive.registerAdapter` 对同一 typeId 重复注册会抛
/// `already registered`。GUI 的 `HiveInitializer.init()` 与内核的
/// `AppKernel.open()` 可能先后都调一次（例如 GUI 里为 CLI 用例造内核），
/// 因此这里用静态标记兜住。
library;

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/function_type.dart';
import 'package:smarter_jxufe/features/college/domain/college.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/assessment_method.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_importance.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_nature.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/course_requirement.dart';
import 'package:smarter_jxufe/features/ims/course/data/models/credit_hour.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum.dart';
import 'package:smarter_jxufe/features/major/domain/major.dart';

bool _registered = false;

/// 注册全部 Hive 适配器（幂等）。
void registerHiveAdapters() {
  if (_registered) return;
  _registered = true;
  Hive.registerAdapter(AssessmentMethodAdapter());
  Hive.registerAdapter(CourseImportanceAdapter());
  Hive.registerAdapter(CourseNatureAdapter());
  Hive.registerAdapter(CourseRequirementAdapter());
  Hive.registerAdapter(CreditHourAdapter());
  Hive.registerAdapter(CourseAdapter());
  Hive.registerAdapter(CurriculumAdapter());
  Hive.registerAdapter(MajorAdapter());
  Hive.registerAdapter(CollegeAdapter());
  Hive.registerAdapter(FunctionTypeAdapter());
}
