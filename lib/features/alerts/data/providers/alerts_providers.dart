/// 「通知与预警」的 providers（偏好 store / 账本 / 运行期实现 / 取数口）。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_runtime.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';
import 'package:smarter_jxufe/features/ims/auth/data/providers/ims_auth_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/grades_html_parser_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/grades_remote_datasource_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_local_datasource_provider.dart';
import 'package:smarter_jxufe/features/network_service/data/providers/network_service_providers.dart';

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
      readAccount: () => ref.read(currentAccountProvider),
      readPrefs: () => ref.read(alertPrefsStoreProvider).prefs,
      electricityReader: () => ref.read(alertElectricityReaderProvider)(),
      netFeeReader: () => ref.read(alertNetFeeReaderProvider)(),
      gradeReader: () => ref.read(alertGradeReaderProvider)(),
    );
    // 桌面那份自己持有 `Timer.periodic`：容器销毁时一定要停，否则测试收尾会报
    // 「A Timer is still pending」（真机上则是白醒）。
    ref.onDispose(runtime.stop);
    return runtime;
  }
  return const AlertsNoopRuntime();
});

/// 桌面端电费取数口：走 App 自己的「数据一览 · 电费余额」（同一份口径）。
///
/// `null`（provider 返回 null）= **未绑定宿舍**；抛异常 = 网络失败 → 由运行期
/// 统一当成「没取到」（两种情况在状态行里说法不同，见 `domain/alert_check.dart`）。
final alertElectricityReaderProvider = Provider<AlertElectricityReader>((ref) {
  return () async {
    final balance = await ref.read(dashboardElectricityProvider.future);
    if (balance == null) return ElectricityReading.unbound;
    return ElectricityReading(
      balance: double.tryParse(balance.balance.trim()),
      unit: balance.unit.isEmpty ? '度' : balance.unit,
      roomNo: balance.roomNo,
    );
  };
});

/// 桌面端网费取数口：走「网络服务」账号概览（`account.expireAt` = 计费周期止）。
///
/// 未配置平台标识（GUID）时 provider 会抛 —— 运行期当成「没取到」，
/// 状态行会如实说（不会假装「到期还早」）。
final alertNetFeeReaderProvider = Provider<AlertNetFeeReader>((ref) {
  return () async {
    final account = await ref.read(networkAccountProvider.future);
    return NetFeeReading(
      startAt: account.startAt,
      expireAt: account.expireAt,
      active: account.active,
      balance: account.leftMoney,
      planName: account.planName,
    );
  };
});

/// 桌面端成绩取数口：**直接读远程的课程名集合**。
///
/// ⚠ 刻意**不走 `GradesRepository`**：那个仓库会把结果写进成绩页的 Hive 缓存，
/// 而成绩页自己的「新增 / 撤回」判据正是「远程 vs 缓存」—— 预警每 16 分钟刷一次
/// 缓存的话，用户在成绩页里**永远看不到**变更提示了（2026-10-11 记账）。
/// 这里只取数、不落盘，缓存仍由成绩页自己维护。
final alertGradeReaderProvider = Provider<AlertGradeReader>((ref) {
  return () async {
    final account = ref.read(currentAccountProvider);
    if (account.isEmpty) return null;

    final infoDs = await ref.read(studentInfoLocalDataSourceProvider.future);
    final enrollYear = infoDs.getStudentInfo()?.enrollYear.trim() ?? '';
    if (enrollYear.isEmpty) {
      // 没取到入学年份时**不许猜**（猜错会拿到空列表 → 误判成「全部撤回」）。
      debugPrint('[alerts] 没取到入学年份，本次不检查成绩');
      return null;
    }

    final auth = await ref.read(imsAuthRepositoryProvider.future);
    final result = await auth.getJsessionId();
    final jsession = result.fold((_) => null, (value) => value);
    if (jsession == null || jsession.isEmpty) return null;

    final html = await ref
        .read(gradesRemoteDataSourceProvider)
        .fetchGradesHtml(
          jsessionId: jsession,
          params: GradesQueryParams(
            enrollYear: enrollYear,
            timeLimit: TimeLimit.sinceEnrollment,
          ),
        );
    final parsed = ref.read(gradesHtmlParserProvider).parseHtml(html);
    return [for (final grade in parsed.grades) grade.courseName];
  };
});

/// 缺省偏好（未加载完 / 存档损坏时用；三个开关全关）。
const AlertPrefs kDefaultAlertPrefs = AlertPrefs();
