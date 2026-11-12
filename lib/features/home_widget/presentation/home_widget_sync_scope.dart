import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_provider.dart';
import 'package:smarter_jxufe/features/splash/presentation/home_startup_scope.dart';

import 'package:smarter_jxufe/features/alerts/data/alerts_sync.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_sync.dart';
import 'package:smarter_jxufe/features/home_widget/data/home_widget_sync.dart';
import 'package:smarter_jxufe/features/home_widget/presentation/home_widget_launcher.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/class_reminder_sync.dart';
import 'package:smarter_jxufe/features/library_sync/data/providers/libsp_providers.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_deadline_reminders.dart';
import 'package:smarter_jxufe/features/score_estimate/data/ge_providers.dart';

/// 桌面小组件同步触发点（包在首页外层）。
///
/// 首页与仪表盘都是无状态 Widget，挂不了生命周期回调，因此单独做一层
/// 极薄的有状态包装：
/// - 首帧后：消费「点小组件唤起」的待处理路由，并推一次快照；
/// - 每次回到前台（含解锁后打开 App）：重推快照（电费余额与成绩都可能变了）。
///
/// 真正的实时刷新由原生侧负责（解锁广播 + 周期任务 → headless 引擎），
/// 这里只保证「用户看得见 App 的时刻」数据是最新的。
class HomeWidgetSyncScope extends ConsumerStatefulWidget {
  const HomeWidgetSyncScope({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<HomeWidgetSyncScope> createState() =>
      _HomeWidgetSyncScopeState();
}

class _HomeWidgetSyncScopeState extends ConsumerState<HomeWidgetSyncScope>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync(initial: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  Future<void> _sync({bool initial = false}) async {
    if (!mounted) return;
    if (HomeStartupScope.isActive(context)) {
      final startup = ref.read(homeStartupProvider);
      if (startup.account == ref.read(currentAccountProvider) &&
          startup.phase != HomeStartupPhase.ready) {
        return;
      }
    }
    // 冷启动由小组件唤起时，先把目标页面推上去，再同步数据。
    if (initial) {
      await HomeWidgetLauncher.consumePendingRoute();
      if (!mounted) return;
      // 平台标识（GUID）落盘后的**镜像接线**（用户 2026-10-11 拍板的例外，见 §51.7）：
      // 保存 GUID 时立刻重推一次认证快照，好让后台那趟马上能真取网费 ——
      // 光靠本方法的首帧 / 回前台兜底，会让「刚填完 GUID 就切后台」的用户缺一段。
      // ⚠ 幂等（`??=`）：这里只是安装钩子，**不**代替首帧那次 `pushAuthSnapshot()`。
      platformGuidMirrorHook ??= () {
        unawaited(ref.read(homeWidgetSyncProvider).pushAuthSnapshot());
      };
    }
    // 课程截止提醒与小组件同一时机重排（首帧 + 回前台）：重复条目要往后滚动，
    // 否则「每周作业」的提醒只覆盖到下一个月就断了。幂等，数据没变时不做任何事。
    unawaited(_syncDeadlineReminders());
    // 课前提醒（上课前 X 分钟起的常驻通知）同样在首帧 + 回前台重排：预排窗口是
    // 「未来一周」，不重排就会在第 7 天断掉。幂等。
    unawaited(_syncClassReminders());
    // 图书馆订阅词云同步：首帧 + 回前台各对账一次（Q12）。
    // 是否真的上传由控制器判（未开启 / 未登录 / 60s 窗口内 / 今日超额都会直接返回）。
    unawaited(_syncLibraryCloud());
    final sync = ref.read(homeWidgetSyncProvider);
    await sync.pushAuthSnapshot();
    // 学习通消息推送（后台每 15 分钟轮询通知）的排程同步：排在认证快照**之后**
    // ——后台那趟要读快照里的 TGC，首帧就把排程挂上时它已经就位了。
    unawaited(_syncChaoxingNoticePush());
    // 「通知与预警」的运行期同步（Android = 写偏好镜像给后台那趟；桌面 = 起停定时器
    // 与托盘图标）。同样排在认证快照之后：后台那趟还要快照里的 GUID / 入学年。
    unawaited(_syncAlerts());
    await sync.syncAll(force: initial);
  }

  /// 「通知与预警」的运行期同步（幂等；平台门控与开关判断都在 sync 里）。
  Future<void> _syncAlerts() async {
    try {
      await ref.read(alertsSyncProvider).syncNow();
    } catch (e) {
      debugPrint('[alerts] 运行期同步失败：$e');
    }
  }

  /// 学习通消息推送的排程同步（幂等；平台门控与开关判断都在 sync 里）。
  Future<void> _syncChaoxingNoticePush() async {
    try {
      await ref.read(chaoxingNoticePushSyncProvider).syncNow();
    } catch (e) {
      debugPrint('[chaoxing_push] 排程同步失败：$e');
    }
  }

  /// 云同步的自动触发点；失败只打日志（同步坏了不该影响首页任何功能）。
  Future<void> _syncLibraryCloud() async {
    try {
      await ref.read(libspSyncControllerProvider).syncNow(auto: true);
    } catch (e) {
      debugPrint('[libsp] 自动同步失败：$e');
    }
  }

  /// 按当前账号的课程重排截止提醒；失败只打日志（提醒不该影响首页任何功能）。
  Future<void> _syncDeadlineReminders() async {
    try {
      final store = await ref.read(geStoreProvider.future);
      final courses = await store.loadCourses();
      await syncGeDeadlineReminders(courses: courses);
    } catch (e) {
      debugPrint('[deadline] 截止提醒同步失败：$e');
    }
  }

  /// 按当前课表重排**课前提醒**（上课前 X 分钟起的常驻通知）。
  ///
  /// 平台门控 / 偏好开关 / 数据装配都在 `ClassReminderSync` 里（桌面端直接返回 0）；
  /// 这里只负责在首帧与回前台各触发一次，失败同样只打日志。
  Future<void> _syncClassReminders() async {
    try {
      await ref.read(classReminderSyncProvider).syncNow();
    } catch (e) {
      debugPrint('[classReminder] 课前提醒同步失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homeStartupProvider, (previous, next) {
      if (HomeStartupScope.isActive(context) &&
          next.phase == HomeStartupPhase.ready &&
          previous?.phase != HomeStartupPhase.ready) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _sync(initial: true));
      }
    });
    return widget.child;
  }
}
