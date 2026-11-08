/// 「通知与预警」卡（设置页最后一节）。
///
/// 口径出处 = `docs/待办细化-2026-10-11.md` ⑦（用户 2026-10-11 拍板）+
/// 2026-11-09 追加的四条（成绩分数 / 排名 / 体测 / 志愿，见 §51.14）：
/// 电费四种模式（默认 a、阈值 20 度、时间阈值 2 天）/ 网费「距计费周期截止 ≤ N 天」
/// （一级取数 = `account.expireAt`，二级兜底 = 手动设置的到期日）/ 出成绩了 /
/// 成绩分数更新 / 排名更新 / 体测成绩更新 / 志愿时长更新。
/// 全文见 `docs/agents/51-四类通知与预警.md`。
///
/// ⚠ 卡里**不许判平台**（`dart:io` 那套）：门控下沉在 `AlertsSync` 与运行期
/// 实现里，这里只在文案里说明差异（与 §35 上课提醒 / §46 学习通推送同一口径，守卫盯着）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_sync.dart';
import 'package:smarter_jxufe/features/alerts/data/providers/alerts_providers.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/design/app_card.dart';

/// 电费阈值的可选档（度）—— 「按你宿舍自己调」（⑦ 原文）。
const List<double> kAlertElectricityThresholds = [5, 10, 20, 30, 50, 100];

/// 电费时间阈值的可选档（天）。
const List<double> kAlertElectricityDays = [1, 2, 3, 5, 7];

/// 网费提前天数的可选档（天）。
const List<int> kAlertNetFeeDays = [3, 5, 7, 14, 30];

class SettingsAlertsCard extends ConsumerStatefulWidget {
  const SettingsAlertsCard({super.key});

  @override
  ConsumerState<SettingsAlertsCard> createState() => _SettingsAlertsCardState();
}

class _SettingsAlertsCardState extends ConsumerState<SettingsAlertsCard> {
  /// 「立即检查一次」正在等运行期受理（按钮短暂置灰，避免连点排一串任务）。
  bool _checking = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final store = ref.watch(alertPrefsStoreProvider);
    final prefs = store.prefs;
    final accent = fp(context).cardAccent;
    final state =
        ref.watch(alertsStateProvider).valueOrNull ?? const AlertState();
    // 「是不是系统排程的后台任务」由运行期实现回答 —— **卡片自己不判平台**
    // （Android = 系统任务，关掉 App 也可能检查；桌面 = 本应用运行期间定时检查）。
    final background = ref.watch(alertsRuntimeProvider).runsInBackground;

    return AppCard(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: geCardShape(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---------- 电费 ----------
          SwitchListTile(
            key: const Key('alertsElectricitySwitch'),
            value: prefs.electricityEnabled,
            onChanged: (next) => _save(
              context,
              prefs.copyWith(electricityEnabled: next),
              next ? '已开启电费预警' : '已关闭电费预警',
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: _iconBox(context, accent, Icons.bolt_outlined),
            title: const Text(
              '电费预警',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '宿舍余量跌破阈值 / 按最近 7 天日均算「还能用几天」时提醒。'
              '阈值默认 ${_trim(alertElectricityDefaultThreshold)} 度，'
              '按你宿舍自己调。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _detail(
            context,
            enabled: prefs.electricityEnabled,
            children: [
              _row(
                context,
                key: const Key('alertsElectricityModeRow'),
                icon: Icons.tune_outlined,
                title: '判断方式',
                value: prefs.electricityMode.label,
                accent: accent,
                onTap: () => _pickMode(context, prefs),
              ),
              _row(
                context,
                key: const Key('alertsElectricityThresholdRow'),
                icon: Icons.speed_outlined,
                title: '余量阈值',
                value: '${_trim(prefs.safeElectricityThreshold)} 度',
                accent: accent,
                onTap: () => _pickThreshold(context, prefs),
              ),
              // 只有涉及「按日均算时间」的模式才显示时间阈值，免得用户以为它总生效。
              if (prefs.electricityMode != ElectricityAlertMode.threshold)
                _row(
                  context,
                  key: const Key('alertsElectricityDaysRow'),
                  icon: Icons.hourglass_bottom_outlined,
                  title: '时间阈值',
                  value: '还能用 ${_trim(prefs.safeElectricityDaysThreshold)} 天时提醒',
                  accent: accent,
                  onTap: () => _pickDaysThreshold(context, prefs),
                ),
              _status(context, '电费', state.electricityStatus),
            ],
          ),

          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),

          // ---------- 网费 ----------
          SwitchListTile(
            key: const Key('alertsNetFeeSwitch'),
            value: prefs.netFeeEnabled,
            onChanged: (next) => _save(
              context,
              prefs.copyWith(netFeeEnabled: next),
              next ? '已开启网费预警' : '已关闭网费预警',
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: _iconBox(context, accent, Icons.wifi_outlined),
            title: const Text(
              '网费预警',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '距「计费周期」截止还有几天时提醒。到期日取网络服务的权威值，'
              '取不到就用下面手动设置的那个。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _detail(
            context,
            enabled: prefs.netFeeEnabled,
            children: [
              _row(
                context,
                key: const Key('alertsNetFeeDaysRow'),
                icon: Icons.notifications_active_outlined,
                title: '提前提醒',
                value: '还剩 ${prefs.safeNetFeeDays} 天时提醒',
                accent: accent,
                onTap: () => _pickNetFeeDays(context, prefs),
              ),
              _row(
                context,
                key: const Key('alertsNetFeeManualRow'),
                icon: Icons.event_outlined,
                title: '手动设置到期日',
                value: prefs.safeManualExpireOn == null
                    ? '未设置（取不到权威值时用它兜底）'
                    : '${alertDateText(prefs.safeManualExpireOn)}（手动值）',
                accent: accent,
                onTap: () => _pickManualExpire(context, prefs),
              ),
              if (prefs.safeManualExpireOn != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const Key('alertsNetFeeManualClear'),
                    onPressed: () => _save(
                      context,
                      prefs.copyWith(clearManualExpire: true),
                      '已清除手动设置的到期日',
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('清除手动到期日'),
                  ),
                ),
              _status(context, '网费', state.netFeeStatus),
            ],
          ),

          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),

          // ---------- 出成绩了 ----------
          SwitchListTile(
            key: const Key('alertsGradeSwitch'),
            value: prefs.gradeEnabled,
            onChanged: (next) => _save(
              context,
              prefs.copyWith(gradeEnabled: next),
              next ? '已开启「出成绩了」' : '已关闭「出成绩了」',
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: _iconBox(context, accent, Icons.school_outlined),
            title: const Text(
              '出成绩了',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '课程集合多了一门就提醒（不是分数变了）；成绩被撤回也提醒，'
              '同一门课原地更新、不刷屏。首次检查只记账、不补推历史成绩。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _detail(
            context,
            enabled: prefs.gradeEnabled,
            children: [_status(context, '成绩', state.gradeStatus)],
          ),

          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),

          // ---------- 成绩分数更新（已出成绩的课，分数变了） ----------
          SwitchListTile(
            key: const Key('alertsGradeScoreSwitch'),
            value: prefs.gradeScoreEnabled,
            onChanged: (next) => _save(
              context,
              prefs.copyWith(gradeScoreEnabled: next),
              next ? '已开启「成绩分数更新」' : '已关闭「成绩分数更新」',
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: _iconBox(context, accent, Icons.edit_note_outlined),
            title: const Text(
              '成绩分数更新',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '已经出过成绩的课**分数变了**也提醒（成绩更正 / 重修刷分转正 / '
              '老师改分）。与上面「出成绩了」分工：那条管新出与撤回。'
              '同一门课原地更新，不刷屏。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _detail(
            context,
            enabled: prefs.gradeScoreEnabled,
            children: [_status(context, '分数', state.gradeScoreStatus)],
          ),

          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),

          // ---------- 排名更新（加权成绩的班级 / 专业 / 年级） ----------
          SwitchListTile(
            key: const Key('alertsRankSwitch'),
            value: prefs.rankEnabled,
            onChanged: (next) => _save(
              context,
              prefs.copyWith(rankEnabled: next),
              next ? '已开启「排名更新」' : '已关闭「排名更新」',
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: _iconBox(context, accent, Icons.leaderboard_outlined),
            title: const Text(
              '排名更新',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '教务加权成绩的**班级 / 专业 / 年级**名次变了就提醒。'
              '你的分数没变、但别人的成绩变了导致名次变动，也会提醒。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _detail(
            context,
            enabled: prefs.rankEnabled,
            children: [_status(context, '排名', state.rankStatus)],
          ),

          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),

          // ---------- 体测成绩更新（学年总评） ----------
          SwitchListTile(
            key: const Key('alertsTiceSwitch'),
            value: prefs.ticeEnabled,
            onChanged: (next) => _save(
              context,
              prefs.copyWith(ticeEnabled: next),
              next ? '已开启「体测成绩更新」' : '已关闭「体测成绩更新」',
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: _iconBox(context, accent, Icons.directions_run_outlined),
            title: const Text(
              '体测成绩更新',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '国家学生体质健康测试的**学年总评**（分数 / 等级）有变化就提醒，'
              '分项单项变了不单独提醒。体测服务只在 9:00–21:00 提供查询，'
              '时段外那一趟只记账不判定。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _detail(
            context,
            enabled: prefs.ticeEnabled,
            children: [_status(context, '体测', state.ticeStatus)],
          ),

          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),

          // ---------- 志愿时长更新（累计认定） ----------
          SwitchListTile(
            key: const Key('alertsVolunteerSwitch'),
            value: prefs.volunteerEnabled,
            onChanged: (next) => _save(
              context,
              prefs.copyWith(volunteerEnabled: next),
              next ? '已开启「志愿时长更新」' : '已关闭「志愿时长更新」',
            ),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
            secondary: _iconBox(context, accent, Icons.volunteer_activism_outlined),
            title: const Text(
              '志愿时长更新',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '综合管理平台认定的**累计志愿时长**变了就提醒'
              '（按活动列表的认定时长求和，不看活动日期）。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          _detail(
            context,
            enabled: prefs.volunteerEnabled,
            children: [_status(context, '志愿', state.volunteerStatus)],
          ),

          Divider(height: 1, thickness: 1, color: AppColors.stroke(context)),

          // ---------- 动作与状态 ----------
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                TextButton.icon(
                  key: const Key('alertsCheckNow'),
                  onPressed: prefs.anyEnabled && !_checking
                      ? () => _checkNow(context)
                      : null,
                  icon: const Icon(Icons.sync_outlined, size: 18),
                  label: const Text('立即检查一次'),
                ),
                TextButton.icon(
                  key: const Key('alertsTest'),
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
              _statusText(prefs, state, background),
              key: const Key('alertsStatus'),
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
              background
                  ? '· 手机端是**系统后台任务**（搭现成的桌面小组件那趟，约 16 分钟一次），'
                        '关掉 App 也可能检查；实际触发时间由系统省电策略决定。\n'
                        '· 电费接口免鉴权，后台直接读你绑定的宿舍；网费 / 成绩要凭据，'
                        '平台标识（GUID）与入学年会镜像一份到后台那份快照里'
                        '（用户 2026-10-11 拍板的例外，见 §51）。\n'
                        '· 体测只要学号（登录账号就是体测学号）；志愿时长会用一次'
                        '综合管理平台的单点登录换证（手机端不需要多存任何凭据）。'
                  : '· 桌面端**只在 App 运行期间**能检查（纯客户端没有服务端推送），'
                        '关掉 App 就收不到。\n'
                        '· 检查周期约 16 分钟，与手机端那趟同频；桌面通知走托盘气泡。',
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

  // ---------- 小件 ----------

  Widget _iconBox(BuildContext context, Color accent, IconData icon) =>
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: AppColors.tint(context, accent, 0.10),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: accent, size: 22),
      );

  /// 关掉开关时细则整块置灰且点不动（值仍然保留，开回来还在）。
  Widget _detail(
    BuildContext context, {
    required bool enabled,
    required List<Widget> children,
  }) => Opacity(
    opacity: enabled ? 1 : 0.45,
    child: IgnorePointer(
      ignoring: !enabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _row(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String title,
    required String value,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: key,
      dense: true,
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
      leading: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
      title: Text(title, style: const TextStyle(fontSize: 13.5)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
          ),
          Icon(Icons.chevron_right, size: 20, color: scheme.onSurfaceVariant),
        ],
      ),
      onTap: onTap,
    );
  }

  /// 状态行（上一次检查的判据与结果；**如实说**「数据不足 / 取不到 / 未绑定」）。
  Widget _status(BuildContext context, String label, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 34,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              text.isEmpty ? '还没检查过' : text,
              key: Key('alertsStatus-$label'),
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 状态行：开关 / 上次检查（**不许把「没检查」写成「没有新消息」**）。
  String _statusText(
    AlertPrefs prefs,
    AlertState state,
    bool background,
  ) {
    if (!prefs.anyEnabled) {
      return '开关都关着 —— 打开后会在${background ? '后台' : '本应用运行期间'}定时检查。';
    }
    final last = state.lastCheckAt;
    final where = background ? '后台' : '本应用运行期间';
    if (last == null) {
      return '还没检查过：$where每 $alertDesktopIntervalMinutes 分钟检查一次'
          '（手机端搭现成的桌面小组件那趟）。';
    }
    final result = state.lastResult.isEmpty ? '检查完成' : state.lastResult;
    return '上次检查 ${_clock(last)} · $result';
  }

  // ---------- 写入（唯一写入点 = 本卡） ----------

  Future<void> _save(
    BuildContext context,
    AlertPrefs next,
    String hint,
  ) async {
    final store = ref.read(alertPrefsStoreProvider);
    final sync = ref.read(alertsSyncProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await store.save(next);
    final ready = await sync.syncNow();
    if (!mounted) return;
    ref.invalidate(alertsStateProvider);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('alertsSnack'),
          duration: const Duration(seconds: 3),
          content: Text(
            next.anyEnabled && !ready
                // 运行期没挂上（系统拒了排程 / 托盘图标没挂上）时不许说「已开启」。
                ? '$hint（但本机没能挂上通知，检查系统通知设置）'
                : hint,
          ),
        ),
      );
  }

  Future<void> _pickMode(BuildContext context, AlertPrefs prefs) async {
    final picked = await _pickFrom<ElectricityAlertMode>(
      context,
      title: '电费怎么判断',
      keyPrefix: 'alertsElectricityMode',
      sheetKey: const Key('alertsElectricityModeSheet'),
      options: [
        for (final mode in ElectricityAlertMode.values) (mode, mode.label),
      ],
      current: prefs.electricityMode,
      note: 'a 最省事；b 需要后台先记几天余量（样本不足会如实说「数据不足」，不硬算）；'
          'c / d 是两者的或 / 与。',
    );
    if (picked == null) return;
    // ⚠ 弹层返回后 context 已跨过一次异步：`_save` 里要用它弹 SnackBar，
    // 所以按 lint 的口径先确认**这个** context 还挂在树上。
    if (!context.mounted) return;
    await _save(
      context,
      prefs.copyWith(electricityMode: picked),
      '电费判断方式：${picked.label}',
    );
  }

  Future<void> _pickThreshold(BuildContext context, AlertPrefs prefs) async {
    final picked = await _pickFrom<double>(
      context,
      title: '余量低于多少度提醒',
      keyPrefix: 'alertsElectricityThreshold',
      sheetKey: const Key('alertsElectricityThresholdSheet'),
      options: [for (final v in kAlertElectricityThresholds) (v, '${_trim(v)} 度')],
      current: prefs.safeElectricityThreshold,
      note: '按你宿舍的用电速度自己调（默认 ${_trim(alertElectricityDefaultThreshold)} 度）。',
    );
    if (picked == null) return;
    if (!context.mounted) return;
    await _save(
      context,
      prefs.copyWith(electricityThreshold: picked),
      '余量阈值：${_trim(picked)} 度',
    );
  }

  Future<void> _pickDaysThreshold(
    BuildContext context,
    AlertPrefs prefs,
  ) async {
    final picked = await _pickFrom<double>(
      context,
      title: '还能用几天时提醒',
      keyPrefix: 'alertsElectricityDays',
      sheetKey: const Key('alertsElectricityDaysSheet'),
      options: [for (final v in kAlertElectricityDays) (v, '${_trim(v)} 天')],
      current: prefs.safeElectricityDaysThreshold,
      note: '按最近 7 天的线性斜率估算（默认 ${_trim(alertElectricityDefaultDays)} 天）。',
    );
    if (picked == null) return;
    if (!context.mounted) return;
    await _save(
      context,
      prefs.copyWith(electricityDaysThreshold: picked),
      '时间阈值：还能用 ${_trim(picked)} 天时提醒',
    );
  }

  Future<void> _pickNetFeeDays(BuildContext context, AlertPrefs prefs) async {
    final picked = await _pickFrom<int>(
      context,
      title: '距计费周期截止几天时提醒',
      keyPrefix: 'alertsNetFeeDays',
      sheetKey: const Key('alertsNetFeeDaysSheet'),
      options: [for (final v in kAlertNetFeeDays) (v, '还剩 $v 天')],
      current: prefs.safeNetFeeDays,
      note: '所有套餐都是 30 个日历日，到期日逐月漂移 —— 所以只按「还剩几天」提醒。',
    );
    if (picked == null) return;
    if (!context.mounted) return;
    await _save(
      context,
      prefs.copyWith(netFeeDays: picked),
      '网费提醒线：还剩 $picked 天',
    );
  }

  Future<void> _pickManualExpire(
    BuildContext context,
    AlertPrefs prefs,
  ) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: prefs.safeManualExpireOn ?? now.add(const Duration(days: 30)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
      helpText: '设置网费到期日（手动兜底值）',
    );
    if (picked == null) return;
    if (!context.mounted) return;
    await _save(
      context,
      prefs.copyWith(netFeeManualExpireOn: alertDateOnly(picked)),
      '已手动设置到期日：${alertDateText(alertDateOnly(picked))}',
    );
  }

  /// 通用「从一组预设里挑一个」弹层（唯一实现：四行设置共用）。
  Future<T?> _pickFrom<T>(
    BuildContext context, {
    required String title,
    required String keyPrefix,
    required Key sheetKey,
    required List<(T, String)> options,
    required T current,
    required String note,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        key: sheetKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final (value, label) in options)
                ListTile(
                  key: Key('$keyPrefix-${_keyOf(value)}'),
                  dense: true,
                  title: Text(label),
                  trailing: value == current
                      ? Icon(
                          Icons.check,
                          size: 20,
                          color: fp(sheetContext).cardAccent,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(value),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  note,
                  style: const TextStyle(fontSize: 11.5, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 发一条测试通知（手机走原生通知、桌面弹托盘气泡；不碰账本、不改开关）。
  Future<void> _sendTest(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final enabled = ref.read(alertPrefsStoreProvider).prefs.anyEnabled;
    final ok = await ref.read(alertsSyncProvider).presentTest();
    if (!mounted) return;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('alertsSnack'),
          duration: const Duration(seconds: 3),
          content: Text(
            ok
                ? '测试通知已发出（没看到就检查系统通知设置）'
                : enabled
                ? '系统没接受本次通知（通知权限 / 托盘图标被关掉了）'
                : '先打开上面任意一个开关再试（通知要先挂上）',
          ),
        ),
      );
  }

  /// 立即检查一次。
  ///
  /// ⚠ 两个平台语义不同（由运行期实现决定）：Android 只是把一次性后台刷新排给系统，
  /// **排上≠跑完**；桌面端当场跑完，结果立刻可见。
  Future<void> _checkNow(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final background = ref.read(alertsRuntimeProvider).runsInBackground;
    setState(() => _checking = true);
    final ok = await ref.read(alertsSyncProvider).checkNow();
    if (!mounted) return;
    setState(() => _checking = false);
    if (ok) {
      if (background) {
        _refreshStateLater();
      } else {
        ref.invalidate(alertsStateProvider);
      }
    }
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('alertsSnack'),
          duration: const Duration(seconds: 4),
          content: Text(
            !ok
                ? '本机跑不了检查（平台不支持）'
                : background
                ? '已安排一次后台检查，几秒后看通知栏（结果也会写回状态行）'
                : '检查完成，结果已写回上面的状态行',
          ),
        ),
      );
  }

  /// 那条「立即检查」是一次性后台任务：**排上≠跑完**（取数在另一个 isolate 里）。
  /// 十几秒后再读一次状态，好让状态行自己刷新。
  ///
  /// ⚠ 定时器**只在用户真的点了按钮时**才创建（不是 build 里），
  /// 所以整页渲染型的 widget 测试不会因此多出一个 pending timer。
  void _refreshStateLater() {
    Future<void>.delayed(const Duration(seconds: 15), () {
      if (!mounted) return;
      ref.invalidate(alertsStateProvider);
    });
  }
}

/// 预设值的稳定 key（小数去掉多余的小数点：`2.0` → `2`）。
String _keyOf(Object? value) {
  if (value is double) return _trim(value);
  return '$value';
}

/// 数字显示：整数不带小数点（20 而不是 20.0）。
String _trim(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

/// `HH:mm`（状态行用；页脚那种要秒的场景在别处）。
String _clock(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(at.hour)}:${two(at.minute)}';
}
