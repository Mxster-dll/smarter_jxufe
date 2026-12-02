import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_json_cache.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/practice_stage.dart';

const practiceCurriculumBoxName = 'practiceCurriculums';

/// 实践环节的本地缓存：**`Box<String>` 单 key JSON 整表读写**（§3「模型」的口径）。
///
/// 刻意**不复用** `curriculums` 那个 `Box<Curriculum>`：`Curriculum` 是 Hive 对象
/// 类型，往里加字段要走 schema 迁移 + 重跑 build_runner；实践环节是一张**独立的表**，
/// 单开一个 box 更省事也更安全（旧缓存不受影响）。
class PracticeCurriculumLocalDataSource {
  final Box<String> _box;
  late final CurriculumJsonCache _cache =
      CurriculumJsonCache(_box, namespace: 'practice');

  PracticeCurriculumLocalDataSource(this._box);

  /// 缓存键：与 `CurriculumLocalDataSource.keyString` 同形，但加 `practice_` 前缀。
  String keyString(int year, String collegeName, String majorName) =>
      _cache.keyString(year, collegeName, majorName);

  Future<void> save({
    required int year,
    required String collegeName,
    required String majorName,
    required PracticeCurriculum curriculum,
  }) => _cache.save(
    year,
    collegeName,
    majorName,
    curriculum,
    (value) => value.toMap(),
  );

  /// 读缓存；缺失或损坏一律返回 null（不让旧数据把页面打崩）。
  PracticeCurriculum? get(int year, String collegeName, String majorName) =>
      _cache.get(year, collegeName, majorName, PracticeCurriculum.fromMap);

  Future<void> clearAll() => _cache.clearAll();
}
