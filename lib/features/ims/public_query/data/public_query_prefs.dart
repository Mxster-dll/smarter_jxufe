/// 公共查询（找空闲教室 / 找无课时间）的用户偏好持久化 —— Hive `publicQueryPrefs` 单 key。
///
/// 目前只有一项：**默认教学楼**（用户 2026-09-19：「教学楼默认选哪个是可以设置的」）。
/// GUI 设置入口 = 设置页「公共查询」节；CLI 通过内核写入同一份偏好。
///
/// 用 [ChangeNotifier] 而非 FutureProvider：设置页一改，找空闲教室页下次打开（乃至
/// 本次打开时若还没落定）就要用上新值，中间不能有异步空窗（照
/// `lib/features/campus_address/data/my_campus_prefs.dart`）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/storage/hive_prefs_store.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs_storage.dart';

export 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs_storage.dart'
    show PublicQueryBuilding, PublicQueryPrefs, publicQueryPrefsBoxName;

/// 公共查询偏好存储（内存缓存 + Hive 落盘）。
///
/// 落盘「尽力而为」：Hive 打不开时仅本次会话生效，不抛异常、不影响界面。
/// 混入 [BoxReloadWatcher]：**外部写入**（云同步「从云端恢复」）也要反映到界面。
class PublicQueryPrefsStore extends HivePrefsStore {
  PublicQueryPrefsStore() : super(publicQueryPrefsBoxName);

  PublicQueryPrefs _prefs = PublicQueryPrefs.empty;

  /// 当前偏好（永不返回 null）。
  PublicQueryPrefs get prefs => _prefs;

  /// 默认教学楼（`null` = 没设过）。
  PublicQueryBuilding? get defaultBuilding => _prefs.building;

  /// 从 box 重读（首载与外部写入共用）；值没变就不通知。
  @override
  void readPrefs(String? Function(String key) get) {
    final parsed = decodePublicQueryPrefs(get(publicQueryPrefsKey));
    if (parsed == _prefs) return;
    _prefs = parsed;
    notifyListeners();
  }

  /// 写入默认教学楼（`null` = 清除）。绝不抛异常。
  Future<void> saveBuilding(PublicQueryBuilding? next) async {
    await ensureLoaded();
    if (next == _prefs.building) return;
    _prefs = _prefs.copyWith(building: next, clearBuilding: next == null);
    notifyListeners();
    await writePref(publicQueryPrefsKey, encodePublicQueryPrefs(_prefs));
  }
}

/// 公共查询偏好（改动即时通知，页面直接 watch）。
final publicQueryPrefsStoreProvider =
    ChangeNotifierProvider<PublicQueryPrefsStore>((ref) {
      final store = PublicQueryPrefsStore();
      unawaited(store.ensureLoaded());
      return store;
    });
