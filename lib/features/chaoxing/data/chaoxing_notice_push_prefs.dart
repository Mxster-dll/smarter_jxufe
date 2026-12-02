/// 学习通消息推送的用户偏好（Hive `chaoxingPrefs` / 单键 `noticePush`）。
///
/// 口径与 §35 的 `ClassReminderPrefsStore` 逐条一致（那个文件是同族模板）：
/// - **唯一写入点 = 设置页「学习通推送」节**（§3：新增偏好一律收拢到设置页）；
/// - `ChangeNotifier` + 内存缓存 + Hive 落盘，`save()` 绝不抛异常；
/// - 存档坏了回落默认值（**默认关**：后台轮询要花请求额度与电量，必须用户明确开启）。
///
/// ⚠ 这份是**用户偏好**；原生 SharedPreferences 里那份（`smarter_notice_poll`）是
/// 它的**运行期镜像**，由 `ChaoxingNoticePushSync` 写过去 —— 后台 isolate 不能碰 Hive
/// （两个 isolate 争同一个 box 会写冲突，见 §10.2）。
library;

import 'package:smarter_jxufe/core/storage/hive_json_prefs_store.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_storage_keys.dart';
export 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_storage_keys.dart';

/// 学习通模块的偏好 box（与快照缓存 `chaoxing_<账号>` 分开放：那个是按账号隔离的数据，
/// 这个是设备级偏好）。
/// 消息推送偏好存储。
class ChaoxingNoticePushPrefsStore extends HiveJsonPrefsStore<ChaoxingNoticePushConfig> {
  /// [initial] 用于测试或预览；给定时不读 Hive，也不落盘。
  ChaoxingNoticePushPrefsStore({ChaoxingNoticePushConfig? initial})
    : super(
        chaoxingPrefsBoxName,
        chaoxingNoticePushPrefsKey,
        defaults: const ChaoxingNoticePushConfig(),
        decode: ChaoxingNoticePushConfig.fromJson,
        encode: (value) => value.toJson(),
        initial: initial,
      );

  ChaoxingNoticePushConfig get config => value;
}
