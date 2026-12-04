import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/dio_providers.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/auth/data/providers/account_local_datasource_provider.dart';
import 'package:smarter_jxufe/features/auth/data/providers/auth_local_datasource_provider.dart';
import 'package:smarter_jxufe/features/electricity/data/models/electricity_models.dart';
import 'package:smarter_jxufe/features/electricity/data/providers/electricity_providers.dart';
import 'package:smarter_jxufe/features/home/data/providers/dashboard_providers.dart';
import 'package:smarter_jxufe/features/home_widget/data/home_widget_bridge.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_dashboard.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_single_value.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_snapshot.dart';
import 'package:smarter_jxufe/features/ims/auth/data/providers/ims_auth_local_datasource_provider.dart';
import 'package:smarter_jxufe/features/ims/grades/data/providers/weighted_grade_repository_provider.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_local_datasource_provider.dart';
import 'package:smarter_jxufe/features/net_fee/data/providers/net_fee_providers.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';

/// 桌面小组件数据同步：App 侧算好 → 原生只负责渲染。
///
/// 口径与首页「数据一览」完全一致（电费走 [dashboardElectricityProvider]、
/// 成绩走 [weightedGradeRankingProvider]、网费 / 志愿 / 今日课程与面板同源），
/// 避免 App 与桌面两处数字打架。
///
/// 触发时机：登录成功、进入首页、回到前台、点击小组件唤起；
/// 后台定时/解锁刷新由原生 headless 引擎走
/// `home_widget_background.dart` 的入口，不复用本类（那里没有 Hive）。
class HomeWidgetSync {
  HomeWidgetSync(this._ref);

  final Ref _ref;

  /// 同一内容在 [maxAge] 内不重复推送（避免每次重建都打一次通道）。
  static const Duration maxAge = Duration(minutes: 10);
  static final Map<HomeWidgetMetric, String> _lastKey = {};
  static final Map<HomeWidgetMetric, DateTime> _lastPushAt = {};

  static String _contentKey(HomeWidgetSnapshot s) =>
      '${s.state.key}|${s.label}|${s.value}|${s.unit}|${s.sub1}|${s.message}'
      '|${s.cells.join(',')}';

  bool _shouldPush(
    HomeWidgetMetric metric,
    HomeWidgetSnapshot snapshot,
    bool force,
  ) {
    if (force) return true;
    final key = _contentKey(snapshot);
    final prevKey = _lastKey[metric];
    final prevAt = _lastPushAt[metric];
    if (prevKey == null || prevAt == null) return true;
    if (prevKey != key) return true;
    return DateTime.now().difference(prevAt) > maxAge;
  }

  Future<bool> _push(HomeWidgetSnapshot snapshot, {required bool force}) async {
    if (!_shouldPush(snapshot.metric, snapshot, force)) return false;
    final ok = await HomeWidgetBridge.updateSnapshot(snapshot);
    if (ok) {
      _lastKey[snapshot.metric] = _contentKey(snapshot);
      _lastPushAt[snapshot.metric] = DateTime.now();
    }
    return ok;
  }

  /// 电费快照：口径 = 首页「数据一览 · 电费余额」。
  Future<bool> syncElectricity({bool force = false}) async {
    // 未登录不推送：避免在桌面留下「未绑定宿舍」这类误导性空态。
    final account = _ref.read(currentAccountProvider);
    if (account.isEmpty) return false;
    final snapshot = await homeWidgetElectricity(
      read: () async {
        final balance = await _ref.read(dashboardElectricityProvider.future);
        if (balance == null) return null;
        return (roomNo: balance.roomNo, balance: balance.balance, unit: balance.unit);
      },
      clock: DateTime.now,
      accent: _accentElectricity,
      onReadFailure: _logReadFailure,
    );
    if (_ref.read(currentAccountProvider) != account) return false;
    return _push(snapshot, force: force);
  }

  /// 成绩快照：口径 = 首页「数据一览 · 课程加权 + 专业排名」。
  Future<bool> syncGrades({bool force = false}) async {
    // 未登录不推送（同上）。
    final account = _ref.read(currentAccountProvider);
    if (account.isEmpty) return false;
    final snapshot = await homeWidgetGrades(
      read: () => _ref.read(weightedGradeRankingProvider(1).future),
      clock: DateTime.now,
      accent: _accentGrades,
      onReadFailure: _logReadFailure,
    );
    if (_ref.read(currentAccountProvider) != account) return false;
    return _push(snapshot, force: force);
  }

  /// 仪表盘快照：口径 = 首页「数据一览」的 5 项（电费 / 校园网 / 课程加权 /
  /// 志愿时长 / 今日课程）。
  ///
  /// 每一项独立容错：单项失败只让该格显示 `—`，不牵连整卡；网格容量小的档位
  /// （2×1 / 2×2 / 3×1 …）由原生按尺寸取前 N 格。
  Future<bool> syncDashboard({bool force = false}) async {
    final account = _ref.read(currentAccountProvider);
    if (account.isEmpty) return false;
    final snapshot = await homeWidgetDashboard(
      electricity: () async => (await _ref.read(dashboardElectricityProvider.future))?.balance,
      netBalance: () async => (await _ref.read(netFeeSummaryProvider.future)).balance,
      weightedGrade: () async => (await _ref.read(weightedGradeRankingProvider(1).future))?.grade,
      volunteerHours: () async => (await _ref.read(dashboardVolunteerHoursProvider.future)).total,
      todayCount: () async => (await _ref.read(dashboardTodayCoursesProvider.future)).length,
      accent: _accentDashboard,
      clock: DateTime.now,
      onReadFailure: _logReadFailure,
    );
    if (_ref.read(currentAccountProvider) != account) return false;
    return _push(snapshot, force: force);
  }

  /// 三路一起推。
  Future<void> syncAll({bool force = false}) async {
    await syncElectricity(force: force);
    await syncGrades(force: force);
    await syncDashboard(force: force);
  }

  /// 把后台刷新所需的最小认证快照写给原生。
  ///
  /// 后台 isolate 不能碰 Hive（与主 isolate 争用 box），
  /// 因此学号 / 密码 / TGC / JSESSIONID / 房间号都走这里落盘；
  /// 这份快照同时也是后台静默续期的凭据来源。
  ///
  /// ⚠⚠ **2026-10-11 用户拍板的例外：GUID 也镜像一份**（`guid` 键）。
  ///
  /// 这**破了 §46 那句「同一份凭据在磁盘上只存一处」**，是用户明确点头的例外
  /// （`docs/待办细化-2026-10-11.md` ⑦ 的 7.6 第 1 条：「愿意让 GUID 多存一份」）。
  /// 原因：网络服务 / 网费全都要 GUID，不镜像的话**后台那趟取不到网费**，
  /// 「网费预警」就只能在打开 App 时才算数（与电费不同构）。
  ///
  /// ⚠ **镜像的是 GUID（一个持久标识），不是 TGC / 密码 / 会话票据** ——
  /// 后面三样**一律不许**跟着搬过来（它们短命、泄漏面大，且用户没有点头）。
  /// 下一个读到这里的人：想再镜像别的东西之前，先去问用户。
  ///
  /// 写入时机 = ① 本方法（App 首帧 + 回前台，兜住老用户升级）；
  /// ② 平台标识的**保存动作**（`savePlatformGuid` 的镜像钩子，见 `guid_providers.dart`）。
  Future<void> pushAuthSnapshot() async {
    try {
      final account = _ref.read(currentAccountProvider);
      if (account.isEmpty) return;

      final accountDs = await _ref.read(accountLocalDataSourceProvider.future);
      final authDs = await _ref.read(authLocalDataSourceProvider.future);
      final imsDs = await _ref.read(imsAuthLocalDataSourceProvider.future);

      final current = accountDs.getCurrentAccount();
      var password = current?.cardNumber == account
          ? (current?.password ?? '')
          : '';
      if (password.isEmpty) {
        for (final a in accountDs.getAccounts()) {
          if (a.cardNumber == account) {
            password = a.password;
            break;
          }
        }
      }

      var roomId = 0;
      var roomName = '';
      try {
        final box = await _ref.read(electricityBindingBoxProvider.future);
        final raw = box.get(account);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final record = RoomBindingRecord.fromJson(
              decoded.map((k, v) => MapEntry(k.toString(), v)),
            );
            roomId = record.roomId;
            roomName = record.roomName;
          }
        }
      } catch (e) {
        debugPrint('[home_widget] 读取宿舍绑定失败: $e');
      }

      // GUID（用户拍板的镜像例外，见上面的长注释）+ 入学年份（成绩预警要用它，
      // 而成绩接口的 rxnj/nj 参数就是入学年）—— 两者都是**持久标识**，不是票据。
      var guid = '';
      try {
        guid = await _ref.read(platformGuidProvider.future) ?? '';
      } catch (e) {
        debugPrint('[home_widget] 读取平台标识失败: $e');
      }
      var enrollYear = '';
      try {
        final infoDs = await _ref.read(studentInfoLocalDataSourceProvider.future);
        enrollYear = infoDs.getStudentInfo()?.enrollYear.trim() ?? '';
      } catch (e) {
        debugPrint('[home_widget] 读取学籍入学年失败: $e');
      }

      await HomeWidgetBridge.setAuthSnapshot({
        'username': account,
        'password': password,
        'tgc': authDs.getTgc(account) ?? '',
        'jsessionid': await imsDs.read(account) ?? '',
        'trustDevice': authDs.isTrustDevice(account),
        'roomId': roomId,
        'roomName': roomName,
        'guid': guid,
        'enrollYear': enrollYear,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      debugPrint('[home_widget] 认证快照失败: $e');
    }
  }

  /// 退出登录：清掉桌面残留（快照 + 认证信息）。
  Future<void> clearAll() => HomeWidgetBridge.clearSnapshots();

  /// 点缀色唯一来源 = `lib/design/feature_palette.dart`，转为 `#RRGGBB`。
  static String _hex(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static final String _accentElectricity = _hex(FeaturePalette.electricity);
  static final String _accentGrades = _hex(FeaturePalette.grade);
  static final String _accentDashboard = _hex(FeaturePalette.dashboard);

  static void _logReadFailure(String label, Object error) =>
      debugPrint('[home_widget] 「$label」获取失败（${error.runtimeType}）');
}

/// 小组件同步服务（界面层用 `ref.read(homeWidgetSyncProvider)`）。
final homeWidgetSyncProvider = Provider<HomeWidgetSync>(
  (ref) => HomeWidgetSync(ref),
);
