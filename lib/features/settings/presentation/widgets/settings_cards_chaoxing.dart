/// 学习通消息推送卡（设置页「学习通推送」节）。
///
/// 用户 2026-10-11：「我希望接收学习通的消息推送」→ 拍板：落点 = 手机系统通知、
/// 范围 = 全部通知、频率 = 每 15 分钟。口径全文见
/// `docs/agents/46-学习通消息推送（后台轮询·本地通知）.md`。
///
/// ⚠ 卡里**不许判平台**（`Platform.isAndroid`）：门控下沉在
/// `ChaoxingNoticePushSync`（排程）与原生桥（`isSupported`）里，这里只在文案里
/// 说明「Android」——与 §35 的上课提醒卡同一口径（守卫盯着）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_sync.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_runtime.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_notice_push_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/design/app_card.dart';

class SettingsChaoxingNoticeCard extends ConsumerStatefulWidget {
  const SettingsChaoxingNoticeCard({super.key});

  @override
  ConsumerState<SettingsChaoxingNoticeCard> createState() =>
      _SettingsChaoxingNoticeCardState();
}

class _SettingsChaoxingNoticeCardState
    extends ConsumerState<SettingsChaoxingNoticeCard> {
  /// 「立即检查一次」正在等原生受理（按钮短暂置灰，避免连点排一串任务）。
  bool _checking = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final store = ref.watch(chaoxingNoticePushPrefsStoreProvider);
    final config = store.config;
    final accent = fp(context).cardAccent;
    final state =
        ref.watch(chaoxingNoticePushStateProvider).valueOrNull ??
        const ChaoxingNoticePushState();
    // 「是不是系统排程的后台任务」由运行期实现回答 —— **卡片自己不判平台**
    // （Android = 系统任务，关掉 App 也能收到；桌面 = 本应用运行期间轮询）。
    final background = ref
        .watch(chaoxingNoticePushRuntimeProvider)
        .runsInBackground;

    return AppCard(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: geCardShape(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const Key('chaoxingNoticeSwitch'),
            value: config.enabled,
            onChanged: (next) => _setEnabled(context, ref, next),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.tint(context, accent, 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.notifications_active_outlined,
                color: accent,
                size: 22,
              ),
            ),
            title: const Text(
              '学习通消息推送',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              background
                  ? '定时检查学习通的通知收件箱，有新消息就发一条系统通知'
                        '（系统后台任务，关掉 App 也能收到）'
                  : '定时检查学习通的通知收件箱，有新消息就弹一条桌面通知'
                        '（本应用运行期间检查；关掉就收不到）',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),
          // 关掉开关时「检查频率」整行置灰且点不动（值仍然保留，开回来还在）。
          Opacity(
            opacity: config.enabled ? 1 : 0.45,
            child: IgnorePointer(
              ignoring: !config.enabled,
              child: ListTile(
                key: const Key('chaoxingNoticeIntervalRow'),
                contentPadding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                leading: Icon(
                  Icons.schedule_outlined,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                title: const Text('检查频率', style: TextStyle(fontSize: 14)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      chaoxingNoticePushIntervalLabel(config.safeIntervalMinutes),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                    Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                  ],
                ),
                onTap: () => _pickInterval(context, ref, config.safeIntervalMinutes),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                TextButton.icon(
                  key: const Key('chaoxingNoticeCheckNow'),
                  onPressed: config.enabled && !_checking
                      ? () => _checkNow(context)
                      : null,
                  icon: const Icon(Icons.sync_outlined, size: 18),
                  label: const Text('立即检查一次'),
                ),
                // 手机与电脑都能自测：手机走原生通知、桌面弹托盘气泡（不碰账本）。
                // 这条正是「通知到底通不通」的唯一自助入口（同 §35 的测试提醒）。
                TextButton.icon(
                  key: const Key('chaoxingNoticeTest'),
                  onPressed: () => _sendTest(context),
                  icon: const Icon(Icons.notifications_active_outlined, size: 18),
                  label: const Text('发送测试通知'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              _statusText(config, state, background),
              key: const Key('chaoxingNoticeStatus'),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Text(
              '· 首次开启只记账、不补推历史通知，避免一次弹一屏；\n'
              '· 学习通有请求配额：撞上安全验证会自动暂停 2 小时，登录态过期会暂停到'
              '你下次打开 App；\n'
              '· 只在 App 里取数、只读通知，不会动学习通上的任何数据；\n'
              '· 桌面端靠本应用运行期间的轮询：关掉 App 就收不到（纯客户端没有服务端'
              '推送）；手机端是系统后台任务，需要在系统设置里允许本应用自启动 / '
              '后台活动，并允许发送通知。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 状态行：开关 / 上次检查 / 冷却，**如实说**（不许把「没检查」写成「没有新消息」）。
  String _statusText(
    ChaoxingNoticePushConfig config,
    ChaoxingNoticePushState state,
    bool background,
  ) {
    if (!config.enabled) return '未开启 —— 打开后会在后台定时检查，不会动学习通上的任何数据。';
    final challenge = state.challengeUntil;
    final now = DateTime.now();
    if (challenge != null && challenge.isAfter(now)) {
      return '撞上学习通安全验证，已暂停到 ${chaoxingMomentText(challenge)}。';
    }
    final blocked = state.sessionBlockedUntil;
    if (blocked != null && blocked.isAfter(now)) {
      return '${state.lastResult.isEmpty ? '登录态需要刷新' : state.lastResult}'
          '（${chaoxingMomentText(blocked)} 之后重试）';
    }
    final last = state.lastCheckAt;
    if (last == null) {
      return background
          ? '还没检查过：首次检查会在后台建立会话，之后每 '
                '${config.safeIntervalMinutes} 分钟一次。'
          : '还没检查过：本应用运行期间每 ${config.safeIntervalMinutes} 分钟检查一次，'
                '首次只记账不补推。';
    }
    final result = state.lastResult.isEmpty ? '检查完成' : state.lastResult;
    return '上次检查 ${chaoxingMomentText(last)} · $result';
  }

  /// 开关：写偏好 → 立刻重排（关掉时取消排程）→ 开启时顺手跑一次播种。
  Future<void> _setEnabled(BuildContext context, WidgetRef ref, bool next) async {
    final store = ref.read(chaoxingNoticePushPrefsStoreProvider);
    final sync = ref.read(chaoxingNoticePushSyncProvider);
    final background = ref.read(chaoxingNoticePushRuntimeProvider).runsInBackground;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await store.save(store.config.copyWith(enabled: next));
    final scheduled = await sync.syncNow();
    // 开启后**立刻跑一次**：这一趟只播种不推送，好让「下一趟」真的能推。
    if (next) {
      unawaited(sync.checkNow());
      _refreshStateLater();
    }
    if (!mounted) return;
    ref.invalidate(chaoxingNoticePushStateProvider);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('chaoxingNoticeSnack'),
          duration: const Duration(seconds: 3),
          content: Text(_enabledHint(next, scheduled, background)),
        ),
      );
  }

  String _enabledHint(bool next, bool scheduled, bool background) {
    if (!next) return '已关闭学习通消息推送';
    if (scheduled) {
      return background ? '已开启学习通消息推送' : '已开启学习通消息推送（应用运行期间检查）';
    }
    // 排程没排上（系统拒绝 / 托盘图标没挂上）时不许说「已开启」，否则用户白等。
    return '偏好已保存，但本机没能挂上通知（检查系统通知设置）';
  }

  /// 发一条测试通知：手机走原生通知、桌面弹托盘气泡（不碰账本，也不改开关）。
  Future<void> _sendTest(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final enabled = ref.read(chaoxingNoticePushPrefsStoreProvider).config.enabled;
    final ok = await ref.read(chaoxingNoticePushSyncProvider).presentTest();
    if (!mounted) return;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('chaoxingNoticeSnack'),
          duration: const Duration(seconds: 3),
          content: Text(
            ok
                ? '测试通知已发出（没看到就检查系统通知设置）'
                // 关着开关时桌面端还没有托盘图标（气泡依附于它）→ 说清是「先开开关」，
                // 而不是含糊的「系统拒收」。
                : enabled
                ? '系统没接受本次通知（托盘图标 / 通知权限被关掉了）'
                : '先打开上面的开关再试（通知要先挂上）',
          ),
        ),
      );
  }

  /// 频率：底部弹层选一个（15 / 30 / 60 分钟）。
  Future<void> _pickInterval(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        key: const Key('chaoxingNoticeIntervalSheet'),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '多久检查一次',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              for (final minutes in chaoxingNoticePushIntervals)
                ListTile(
                  key: Key('chaoxingNoticeInterval-$minutes'),
                  dense: true,
                  title: Text(chaoxingNoticePushIntervalLabel(minutes)),
                  trailing: minutes == current
                      ? Icon(
                          Icons.check,
                          size: 20,
                          color: fp(sheetContext).cardAccent,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(minutes),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  'Android 后台任务的周期下限就是 15 分钟，再短系统也会抬到 15 分钟；'
                  '实际触发时间由系统在省电策略下决定，可能推迟。',
                  style: TextStyle(fontSize: 11.5, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;

    final store = ref.read(chaoxingNoticePushPrefsStoreProvider);
    await store.save(store.config.copyWith(intervalMinutes: picked));
    await ref.read(chaoxingNoticePushSyncProvider).syncNow();
    if (!mounted) return;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('chaoxingNoticeSnack'),
          duration: const Duration(seconds: 3),
          content: Text('已改为${chaoxingNoticePushIntervalLabel(picked)}检查'),
        ),
      );
  }

  /// 立即检查一次。
  ///
  /// ⚠ 两个平台语义不同（由运行期实现决定）：Android 只是把一次性任务排给系统，
  /// **排上≠跑完**（取数在另一个 isolate 里）；桌面端当场跑完，结果立刻可见。
  Future<void> _checkNow(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final background = ref.read(chaoxingNoticePushRuntimeProvider).runsInBackground;
    setState(() => _checking = true);
    final ok = await ref.read(chaoxingNoticePushSyncProvider).checkNow();
    if (!mounted) return;
    setState(() => _checking = false);
    if (ok) {
      if (background) {
        _refreshStateLater();
      } else {
        // 桌面端已经跑完了：立刻回读一次，别让用户等那 15 秒。
        ref.invalidate(chaoxingNoticePushStateProvider);
      }
    }
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('chaoxingNoticeSnack'),
          duration: const Duration(seconds: 4),
          content: Text(
            !ok
                ? '本机发不出通知（平台不支持）'
                : background
                ? '已安排一次检查，几秒后看通知栏（结果也会写回这一行）'
                : '检查完成，结果已写回下面这一行',
          ),
        ),
      );
  }

  /// 那条「立即检查」是一次性后台任务：**排上≠跑完**（真实取数在另一个 isolate 里，
  /// 要换证 + 拉列表，几秒到十几秒）。这里十几秒后再读一次状态，好让「上次检查」
  /// 那一行自己刷新 —— 否则用户会以为没生效。
  ///
  /// ⚠ 定时器**只在用户真的点了按钮 / 开了开关时**才创建（不是 build 里），
  /// 所以整页渲染型的 widget 测试不会因此多出一个 pending timer 把 `pumpAndSettle` 挂住。
  void _refreshStateLater() {
    Future<void>.delayed(const Duration(seconds: 15), () {
      if (!mounted) return;
      ref.invalidate(chaoxingNoticePushStateProvider);
    });
  }
}
