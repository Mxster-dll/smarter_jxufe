/// 学习通 · 消息推送的 providers（偏好 store + 运行状态）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_prefs.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_runtime.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

/// 消息推送偏好（Hive `chaoxingPrefs` / key `noticePush`）。
///
/// ⚠ 只读不写：**唯一写入点 = 设置页「学习通推送」节**（§3 铁律，同 §35）。
/// **非 autoDispose**：开关状态要跨页面重建活着。
final chaoxingNoticePushPrefsStoreProvider =
    ChangeNotifierProvider<ChaoxingNoticePushPrefsStore>((ref) {
      final store = ChaoxingNoticePushPrefsStore();
      unawaited(store.ensureLoaded());
      return store;
    });

/// 运行状态（已推账本 / 上次检查时刻 / 冷却）—— 只给设置页显示用。
///
/// **按平台取**：Android 读原生 SharedPreferences 那份（后台 isolate 写的），
/// 桌面端读 Hive 那份（主 isolate 的轮询器写的）。**界面层因此不必判平台。**
///
/// `autoDispose`：这是「打开设置页时读一次」的快照，用户点「立即检查一次」后
/// 用 `ref.invalidate` 重取即可。
final chaoxingNoticePushStateProvider =
    FutureProvider.autoDispose<ChaoxingNoticePushState>((ref) async {
      final account = ref.watch(currentAccountProvider);
      if (account.isEmpty) return const ChaoxingNoticePushState();
      final state = await ref.watch(chaoxingNoticePushRuntimeProvider)
          .readState(account: account);
      return chaoxingNoticePushStateForAccount(state, account);
    });
