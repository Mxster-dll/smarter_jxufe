/// 「通知与预警」的 providers（偏好 store / 账本 / 运行期实现 / 取数口）。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_check_readers.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_state_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_runtime.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 「通知与预警」偏好（Hive `alertsPrefs` / key `alerts`）。
///
/// ⚠ 只读不写：**唯一写入点 = 设置页「通知与预警」节**（§3 铁律，同 §35 / §46）。
/// **非 autoDispose**：开关状态要跨页面重建活着。
final alertPrefsStoreProvider = ChangeNotifierProvider<AlertPrefsStore>((ref) {
  final store = AlertPrefsStore();
  unawaited(store.ensureLoaded());
  return store;
});

/// 运行状态（余量历史 / 已提醒标记 / 成绩账本 / 三类状态行）—— 给设置页显示。
///
/// **按平台取**：Android 读原生 SharedPreferences 那份（后台 isolate 写的），
/// 桌面端读 Hive 那份（主 isolate 的定时器写的）。**界面层因此不必判平台。**
final alertsStateProvider = FutureProvider.autoDispose<AlertState>((ref) async {
  return ref.watch(alertsRuntimeProvider).readState();
});

/// 按平台挑实现（**界面层不许判平台**，这条分支就是唯一出处）。
final alertsRuntimeProvider = Provider<AlertsRuntime>((ref) {
  if (kIsWeb) return const AlertsNoopRuntime();
  if (Platform.isAndroid) return const AlertsAndroidRuntime();
  if (Platform.isWindows) {
    final runtime = AlertsDesktopRuntime(
      store: AppKernel.current?.desktopAlertStateStore() ?? const AlertStateStore(),
      readAccount: () => ref.read(currentAccountProvider),
      readPrefs: () => ref.read(alertPrefsStoreProvider).prefs,
      readersFor: ref.read(desktopAlertReadersProvider),
    );
    // 桌面那份自己持有 `Timer.periodic`：容器销毁时一定要停，否则测试收尾会报
    // 「A Timer is still pending」（真机上则是白醒）。
    ref.onDispose(runtime.stop);
    return runtime;
  }
  return const AlertsNoopRuntime();
});

/// Windows frontend binds the check to the account captured by its runtime.
final desktopAlertReadersProvider =
    Provider<AlertCheckReaders Function(String, DateTime)>((ref) {
  return (account, now) => AppKernel.instance.desktopAlertReaders(account, now);
});

/// 缺省偏好（未加载完 / 存档损坏时用；三个开关全关）。
const AlertPrefs kDefaultAlertPrefs = AlertPrefs();
