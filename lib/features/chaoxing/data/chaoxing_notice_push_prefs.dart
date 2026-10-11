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

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

/// 学习通模块的偏好 box（与快照缓存 `chaoxing_<账号>` 分开放：那个是按账号隔离的数据，
/// 这个是设备级偏好）。
const String chaoxingPrefsBoxName = 'chaoxingPrefs';

/// 消息推送偏好的键（后续本模块再加偏好时另起键，互不覆盖）。
const String chaoxingNoticePushPrefsKey = 'noticePush';

/// 消息推送偏好存储。
class ChaoxingNoticePushPrefsStore extends ChangeNotifier {
  /// [initial] 用于测试或预览直接给定偏好（此时不再读 Hive，也不落盘）。
  ChaoxingNoticePushPrefsStore({ChaoxingNoticePushConfig? initial})
    : _config = initial ?? const ChaoxingNoticePushConfig(),
      _loaded = initial != null;

  ChaoxingNoticePushConfig _config;
  bool _loaded;
  Box<String>? _box;

  ChaoxingNoticePushConfig get config => _config;

  bool get isLoaded => _loaded;

  /// 首次读取落盘值（幂等；失败保持默认值）。
  ///
  /// ⚠ 必须把 `Hive.openBox` 包在 try/catch 里：设置页的整页渲染型测试只初始化
  /// 少数几个 box，未初始化时 `openBox` 会抛 `HiveError`，而那个异常会顺着
  /// widget 的 build 冒成「zone 级未处理异步异常」把**别人的**用例打红。
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final box = await Hive.openBox<String>(chaoxingPrefsBoxName);
      _box = box;
      final raw = box.get(chaoxingNoticePushPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _config = ChaoxingNoticePushConfig.fromJson(
          decoded.map((k, v) => MapEntry('$k', v)),
        );
        notifyListeners();
      }
    } catch (_) {
      // 存档不可用 / 损坏：保留默认值（关 + 15 分钟）。
    }
  }

  /// 写入新偏好（设置页每次改动调用）。绝不抛异常。
  Future<void> save(ChaoxingNoticePushConfig next) async {
    if (next == _config) return;
    _config = next;
    notifyListeners();
    final box = _box;
    if (box == null) return; // 存储不可用 → 仅本次会话生效
    try {
      await box.put(chaoxingNoticePushPrefsKey, jsonEncode(next.toJson()));
    } catch (_) {
      // 落盘失败不影响本次会话内的开关状态。
    }
  }
}
