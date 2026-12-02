import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/ims/curriculum/data/datasources/curriculum_json_cache.dart';
import 'package:smarter_jxufe/features/ims/curriculum/domain/curriculum_terms.dart';

/// 开课学期侧表的本地缓存：**`Box<String>` 单 key JSON 整表读写**（§3「模型」口径）。
///
/// 键与 `CurriculumLocalDataSource.keyString` 同形、加 `terms_` 前缀
/// （实践环节那条是 `practice_` 前缀，别混）。
class CurriculumTermsLocalDataSource {
  final Box<String> _box;
  late final CurriculumJsonCache _cache =
      CurriculumJsonCache(_box, namespace: 'terms');

  CurriculumTermsLocalDataSource(this._box);

  String keyString(int year, String collegeName, String majorName) =>
      _cache.keyString(year, collegeName, majorName);

  Future<void> save({
    required int year,
    required String collegeName,
    required String majorName,
    required CurriculumTerms terms,
  }) => _cache.save(year, collegeName, majorName, terms, (value) => value.toMap());

  /// 读缓存；缺失或损坏一律返回 null（不让旧数据把页面打崩）。
  CurriculumTerms? get(int year, String collegeName, String majorName) =>
      _cache.get(year, collegeName, majorName, CurriculumTerms.fromMap);

  Future<void> clearAll() => _cache.clearAll();
}
