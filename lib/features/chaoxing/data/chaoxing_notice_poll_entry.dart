/// 学习通**后台通知轮询**的执行体（跑在原生拉起的 headless isolate 里）。
///
/// 入口点在 **root library** `lib/main.dart` 的 `chaoxingNoticePollMain`
/// （`@pragma('vm:entry-point')`）—— Flutter 只在 root library 里解析命名入口点，
/// 定义在子库会得到「Could not resolve main entrypoint function」并**静默失效**
/// （§10.2 踩过一次，守卫测试盯着这条）。
///
/// 链路（与桌面小组件同一条，见 §10）：
/// ```
/// 原生 JobScheduler（15 分钟周期，job 8810）
///   → NoticePollJobService（headless FlutterEngineGroup.createAndRunEngine）
///   → chaoxingNoticePollMain → runChaoxingNoticePoll()
///   → 桥 smarter_jxufe/notice_poll（读偏好镜像 / 账本 / 认证快照，发通知，回报完成）
/// ```
///
/// ⚠ **成本口径**：后台每趟要重新走一遍换证链（学习通会话**不落盘**，见 §30），
/// 所以一趟 ≈ 6~7 个请求（换证 5 + 收件箱列表 1），比 App 内的「1 个请求」贵 ——
/// 这是「无人值守也必须能拿到会话」的必然代价。因此本文件**只取通知**：
/// 绝不在这里跑课程 / 作业 / 签到（那是几十个请求，会直接撞风控）。
library;

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_bridge.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

/// 后台入口实现（真正被原生调用的入口在 `lib/main.dart`）。
Future<void> runChaoxingNoticePoll() async {
  debugPrint('[chaoxing_push] 后台入口 chaoxingNoticePollMain 已启动');
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await pollChaoxingNoticesInBackground();
  } catch (e, s) {
    // 后台不能抛：异常只会留在日志里，用户侧的「上次结果」由状态里的文案负责。
    debugPrint('[chaoxing_push] 后台检查异常: $e\n$s');
  } finally {
    await ChaoxingNoticePushBridge.backgroundDone();
    debugPrint('[chaoxing_push] 后台检查结束，已回报原生');
  }
}

/// 后台检查主体（可被测试直接调用 —— 它只依赖注入进来的桥与 HTTP）。
Future<void> pollChaoxingNoticesInBackground() async {
  final config = await ChaoxingNoticePushBridge.readConfig();
  if (!config.enabled) {
    debugPrint('[chaoxing_push] 开关已关闭，跳过');
    return;
  }

  final interval = Duration(minutes: config.safeIntervalMinutes);
  var state = await ChaoxingNoticePushBridge.readState();

  // 认证快照先读（纯本地、零请求）：它决定账本归谁。
  final auth = await ChaoxingNoticePushBridge.readAuth();
  // ⚠ **对齐账号要排在防抖闸门之前**：换了账号时那份账本整体作废，
  // 否则新账号会继承上一个账号的 lastCheckAt（额外地等一个间隔）与「已播种」标记
  // （把它的历史通知一次性推出来）。
  state = chaoxingNoticePushStateForAccount(state, auth.account);

  // 「这一趟是不是首轮」要在计划算出来之前记下来：`plan.seeded` 无论哪条分支
  // 都是 true（它的语义是「跑完之后账本处于已播种状态」），拿它判会永远判不出首轮。
  final firstRun = !state.seeded;
  final now = DateTime.now();
  if (!chaoxingNoticePollDue(state: state, now: now, interval: interval)) {
    debugPrint('[chaoxing_push] 未到下一次检查时刻（或冷却中），跳过');
    return;
  }

  if (auth.tgc.isEmpty) {
    await ChaoxingNoticePushBridge.writeState(
      state.copyWith(
        lastCheckAt: now,
        lastResult: '没取到统一认证票据，已暂停检查（打开 App 登录一次即可恢复）',
        sessionBlockedUntil: now.add(chaoxingNoticePushSessionCooldown),
      ),
    );
    debugPrint('[chaoxing_push] 无 TGC，本轮跳过并冷却');
    return;
  }

  final http = ChaoxingHttpClient(_chaoxingDio());
  try {
    final ticketUrl = await AuthRemoteDataSource(
      _casDio(),
    ).getCasRedirectUrl(auth.tgc, ChaoxingEndpoints.casServiceUrl);
    final session = await ChaoxingAuthRemoteDataSource(
      http,
    ).establishSession(ticketUrl);
    final notices = await ChaoxingNoticeRemoteDataSource(http).list(session);

    final plan = chaoxingNoticePushPlan(notices: notices, state: state);
    for (final notice in plan.fresh) {
      final text = chaoxingNoticePushText(notice, now: now);
      await ChaoxingNoticePushBridge.postNotice(
        id: chaoxingNoticePushNotifyId(chaoxingNoticePushKey(notice)),
        title: text.title,
        body: text.body,
      );
    }
    if (plan.overflow > 0) {
      final text = chaoxingNoticePushOverflowText(plan.overflow);
      await ChaoxingNoticePushBridge.postNotice(
        id: chaoxingNoticePushOverflowNotifyId,
        title: text.title,
        body: text.body,
      );
    }

    final pushed = plan.fresh.length + plan.overflow;
    state = state.copyWith(
      seenIds: plan.seenIds,
      seeded: plan.seeded,
      lastCheckAt: now,
      lastNewCount: pushed,
      lastResult: firstRun
          ? '首次检查只记账（不补推历史通知）'
          : pushed == 0
          ? '本次没有新通知'
          : '抓到 $pushed 条新通知',
      clearChallenge: true,
      clearSessionBlock: true,
    );
    debugPrint(
      '[chaoxing_push] 检查完成：通知 ${notices.length} 条，'
      '新推 $pushed 条（${plan.fresh.length} 条单发 + ${plan.overflow} 条汇总）',
    );
  } on TgcExpiredException {
    // 统一认证票据过期：只有「用户回 App 重新登录」能解，冷却一段时间别再敲。
    state = state.copyWith(
      lastCheckAt: now,
      lastResult: '统一认证已过期，已暂停检查（打开 App 登录一次即可恢复）',
      sessionBlockedUntil: now.add(chaoxingNoticePushSessionCooldown),
    );
    debugPrint('[chaoxing_push] TGC 过期，进入登录冷却');
  } on ChaoxingChallengedException {
    // 风控（202 + 验证码页）：换票没用，冷却期间一个请求都不发。
    state = state.copyWith(
      lastCheckAt: now,
      lastResult: '撞上学习通安全验证，已暂停检查 2 小时',
      challengeUntil: now.add(chaoxingNoticePushChallengeCooldown),
    );
    debugPrint('[chaoxing_push] 命中风控，进入冷却');
  } on ChaoxingSessionExpiredException {
    state = state.copyWith(
      lastCheckAt: now,
      lastResult: '学习通会话失效，已暂停检查（打开 App 登录一次即可恢复）',
      sessionBlockedUntil: now.add(chaoxingNoticePushSessionCooldown),
    );
    debugPrint('[chaoxing_push] 会话失效，进入登录冷却');
  } catch (e) {
    state = state.copyWith(
      lastCheckAt: now,
      lastResult: '本次检查失败：${_brief(e)}',
    );
    debugPrint('[chaoxing_push] 检查失败: $e');
  }

  await ChaoxingNoticePushBridge.writeState(state);
}

/// 一句能放进设置页的错误摘要（**不许夹带凭据**：只留异常类型与短消息）。
String _brief(Object error) {
  final flat = error.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length <= 60 ? flat : '${flat.substring(0, 60)}…';
}

/// 学习通专用 Dio（与 App 内 `chaoxingDioProvider` **同参数**：
/// 换证链要逐跳看 `Set-Cookie` / `Location`，所以不跟跳转）。
Dio _chaoxingDio() => createAppDio(
  connectTimeout: const Duration(seconds: 15),
  receiveTimeout: const Duration(seconds: 25),
  sendTimeout: const Duration(seconds: 25),
  followRedirects: false,
);

/// 学校 CAS 侧 Dio（只用来拿换证回跳地址）。
Dio _casDio() => createAppDio(
  connectTimeout: const Duration(seconds: 10),
  receiveTimeout: const Duration(seconds: 20),
  followRedirects: false,
);
