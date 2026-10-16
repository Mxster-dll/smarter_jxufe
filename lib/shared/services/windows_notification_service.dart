import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:smarter_jxufe/shared/domain/grade_change_text.dart';
import 'package:smarter_jxufe/shared/services/notification_service.dart';

class WindowsNotificationService extends NotificationService {
  FlutterLocalNotificationsPlugin? _plugin;
  bool _ready = false;

  @override
  Future<void> init() async {
    try {
      const windows = WindowsInitializationSettings(
        appName: '智慧er江财',
        appUserModelId: 'com.example.smarter_jxufe',
        guid: 'e8f3a2b1-6c4d-5e7f-8a9b-0c1d2e3f4a5b',
      );
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        settings: const InitializationSettings(windows: windows),
      );
      _plugin = plugin;
      _ready = true;
      debugPrint('✅ Windows 通知已就绪');
    } catch (e) {
      debugPrint('⚠ Windows 通知初始化失败');
      _ready = false;
    }
  }

  @override
  void showGradeChanges({
    required List<String> addedNames,
    required List<String> removedNames,
  }) {
    if (!_ready || _plugin == null) {
      debugPrint('Windows 通知未就绪');
      return;
    }

    // ⚠ 文案的**唯一实现**在 `features/alerts/domain/grade_alert.dart`
    // （`gradeChangeText`）：接口 / Android / Windows / Noop 四处与成绩页共用它，
    // 别再在这里拼第二份（那正是本次要收敛掉的东西）。
    final text = gradeChangeText(
      addedNames: addedNames,
      removedNames: removedNames,
    );
    if (text.isEmpty) return;

    try {
      _plugin!.show(
        id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title: text.title,
        body: text.summary,
        notificationDetails: const NotificationDetails(
          windows: WindowsNotificationDetails(),
        ),
      );
    } catch (_) {
      // 通知发不出去不是致命错误（插件未就绪、用户关了通知权限、Windows 侧
      // activator 注册失败等）——成绩页该刷还是刷，不能因为推送失败报错。
      // ⚠ 桌面端 `initialize()` 曾原生 abort（见 notification_service.dart），
      // 所以这里连「失败」都不该往上冒。
    }
  }

  /// Windows 通知不支持常驻/进度/计时器，实况窗在桌面端为**空操作**。
  ///
  /// 桌面端仅用于开发期验证界面与状态机（`flutter run -d windows`），
  /// 实况窗的真实形态需在 Android 设备上验证。
  @override
  void showLiveClass({
    required String title,
    required String body,
    required DateTime countdownTo,
    int elapsedMinutes = 0,
    int totalMinutes = 0,
  }) {
    debugPrint('🪟 Windows 不支持实况窗（$title · $body）');
  }

  @override
  void cancelLiveClass() {}

  /// 排定一条定时通知。
  ///
  /// ⚠ Windows 的定时通知由系统 toast 调度器投递，**App 未运行时能否触发取决于
  /// 应用是否已注册快捷方式**（本工程的 `WindowsInitializationSettings` 已给
  /// appUserModelId + guid）；桌面端主要用于开发期验证，真机提醒以 Android 为准。
  ///
  /// [ongoing] / [autoDismissAfter] / [countdown] 是 Android 专属形态（常驻 +
  /// 自动撤下 + 系统计时器），Windows toast 没有对应能力 → **刻意忽略**，
  /// 排出来就是一条普通提醒；课前提醒的排期本身也只跑在 Android 上。
  @override
  Future<bool> scheduleAt({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
    bool ongoing = false,
    Duration? autoDismissAfter,
    bool countdown = false,
    bool preferExact = false,
  }) async {
    if (!_ready || _plugin == null) return false;
    // 插件对「过去的时刻」直接抛 ArgumentError，这里先挡住。
    if (!when.isAfter(DateTime.now())) return false;
    try {
      await _plugin!.zonedSchedule(
        id: id,
        title: title,
        body: body,
        payload: payload,
        scheduledDate: tz.TZDateTime.from(when.toUtc(), tz.UTC),
        notificationDetails: const NotificationDetails(
          windows: WindowsNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      return true;
    } catch (e) {
      debugPrint('🪟 Windows 定时通知排期失败: $e');
      return false;
    }
  }

  @override
  Future<void> cancelScheduled(Iterable<int> ids) async {
    if (!_ready || _plugin == null) return;
    for (final id in ids) {
      try {
        await _plugin!.cancel(id: id);
      } catch (_) {
        // 取消一条失败就跳过这一条：要么它已经消失，要么过期后由系统清理，
        // 不能让一条取消失败挡住后面所有提醒的取消。
      }
    }
  }

  @override
  Future<List<ScheduledNotificationInfo>> pendingScheduled() async {
    if (!_ready || _plugin == null) return const [];
    try {
      final list = await _plugin!.pendingNotificationRequests();
      return [
        for (final p in list)
          ScheduledNotificationInfo(id: p.id, payload: p.payload),
      ];
    } catch (_) {
      return const [];
    }
  }
}
