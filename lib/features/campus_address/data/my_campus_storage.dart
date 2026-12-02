import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';

const myCampusPrefsBoxName = 'myCampusPrefs';

enum MyCampusSource {
  manual,
  center;

  static MyCampusSource? fromName(String? name) =>
      values.where((source) => source.name == name).firstOrNull;
}

/// GUI 与 CLI 共用同一份偏好键、来源和存档格式。
class MyCampusStorage {
  MyCampusStorage(this.box);

  static const _campusKey = 'campus';
  static const _sourceKey = 'campusSource';

  final Box<String> box;

  ({MyCampus? campus, MyCampusSource? source}) read() {
    final campus = MyCampus.fromName(box.get(_campusKey));
    return (
      campus: campus,
      source: campus == null ? null : MyCampusSource.fromName(box.get(_sourceKey)),
    );
  }

  Future<void> save(MyCampus? campus, MyCampusSource source) => campus == null
      ? box.deleteAll(const [_campusKey, _sourceKey])
      : box.putAll({_campusKey: campus.name, _sourceKey: source.name});

  /// 数据中心只补空；校验和发起本地写入间不等待其他操作。
  Future<bool> fillIfEmpty(MyCampus? campus) async {
    if (campus == null || read().campus != null) return false;
    await save(campus, MyCampusSource.center);
    return true;
  }
}
