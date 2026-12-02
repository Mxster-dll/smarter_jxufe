/// 首页作业卡「距截止时间」显示偏好。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/storage/hive_json_prefs_store.dart';

import 'homework_deadline_prefs_storage.dart';

export 'homework_deadline_prefs_storage.dart';

class HomeworkDeadlinePrefsStore extends HiveJsonPrefsStore<HomeworkDeadlinePrefs> {
  HomeworkDeadlinePrefsStore({this.skipPersistence = false})
    : super(
        homeworkDeadlinePrefsBoxName,
        homeworkDeadlinePrefsKey,
        defaults: const HomeworkDeadlinePrefs(),
        decode: HomeworkDeadlinePrefs.fromJson,
        encode: (value) => value.toJson(),
        persist: !skipPersistence,
      );

  /// 测试可只验证内存偏好交互，不依赖全局 Hive 初始化。
  final bool skipPersistence;

  @override
  Future<void> save(HomeworkDeadlinePrefs next) async {
    await ensureLoaded();
    await super.save(next);
  }
}

final homeworkDeadlinePrefsProvider =
    ChangeNotifierProvider<HomeworkDeadlinePrefsStore>((ref) {
  final store = HomeworkDeadlinePrefsStore();
  store.ensureLoaded();
  return store;
});
