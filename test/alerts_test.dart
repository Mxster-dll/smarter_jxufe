/// 「通知与预警」（电费 / 网费 / 出成绩了）的守卫。
///
/// 口径出处 = `docs/待办细化-2026-10-11.md` ⑦ 的 7.1 / 7.2 / 7.3（用户 2026-10-11 拍板），
/// 全文见 `docs/agents/51-四类通知与预警.md`。本文件覆盖：
/// ① 纯领域（四种模式 / 日均斜率与「数据不足」/ 防重复与回升重置 / 计费周期与术语 /
///    成绩首轮播种与逐门比对 / 通知 id 区间）；
/// ② **验收回归**（掉到阈值下推一条 · 继续跌不重复 · 充值回升后能再推 ·
///    `expireAt` 当天算最后一天 · 撤回不刷屏）；
/// ③ 源码守卫（id 区间登记 · 不再有「失效日期」· 不许「每月 X 号」文案 ·
///    卡片里不许判平台 · 后台不碰 Hive · 成绩通知只有一份文案实现）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_store.dart';
import 'package:smarter_jxufe/features/alerts/data/providers/alerts_providers.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_check.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/features/settings/presentation/settings_screen.dart';

import 'helpers/hive_test_helper.dart';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

/// 造一条「每天掉 [perDay] 度」的余量历史（[days] 个采样点、跨度 days-1 天）。
List<ElectricitySample> _samples({
  required DateTime now,
  required double start,
  required double perDay,
  int days = 5,
}) => [
  for (var i = 0; i < days; i++)
    ElectricitySample(
      at: now.subtract(Duration(days: days - 1 - i)),
      balance: start - perDay * i,
    ),
];

final DateTime _t0 = DateTime(2026, 10, 11, 12);

AlertPrefs _electricityPrefs({
  ElectricityAlertMode mode = ElectricityAlertMode.threshold,
  double threshold = 20,
  double days = 2,
}) => AlertPrefs(
  electricityEnabled: true,
  electricityMode: mode,
  electricityThreshold: threshold,
  electricityDaysThreshold: days,
);

/// 跑一趟检查（只关心电费时用）。
AlertCheckResult _runElectricity({
  required AlertPrefs prefs,
  required AlertState state,
  required ElectricityReading reading,
  required DateTime now,
}) => runAlertCheck(
  prefs: prefs,
  state: state,
  electricity: reading,
  netFee: null,
  gradeNames: null,
  now: now,
);

void main() {
  // 设置页那两条 widget 用例要真的起一个 Hive 目录：`SettingsScreen` 会读
  // 「我的校区」等偏好 box，没 `Hive.init` 时 `openBox` 会抛 / 挂住并连累别的用例
  // （口径与 `settings_entry_test.dart` 逐条一致）。
  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync('alerts_settings_test');
    Hive.init(hiveDir.path);
    disableBottomNavPersistence();
    for (final name in const [
      'myCampusPrefs',
      'schoolCalendarPrefs',
      'tsgxsPrefs',
      'homeLayoutPrefs',
      'wxPlatform',
    ]) {
      await Hive.openBox<String>(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      hiveDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('偏好：默认值、夹紧、JSON 容错', () {
    test('默认 = 三个开关全关 + 模式 a + 20 度 + 2 天（用户拍板的默认值）', () {
      const prefs = AlertPrefs();
      expect(prefs.electricityEnabled, isFalse);
      expect(prefs.netFeeEnabled, isFalse);
      expect(prefs.gradeEnabled, isFalse);
      expect(prefs.anyEnabled, isFalse);
      expect(prefs.electricityMode, ElectricityAlertMode.threshold);
      expect(prefs.safeElectricityThreshold, 20);
      expect(alertElectricityDefaultThreshold, 20);
      expect(prefs.safeElectricityDaysThreshold, 2);
      expect(alertElectricityDefaultDays, 2);
      expect(prefs.safeNetFeeDays, alertNetFeeDefaultDays);
      expect(prefs.safeManualExpireOn, isNull);
    });

    test('四种模式各有稳定键（a/b/c/d，别随枚举改名漂移）', () {
      expect(
        [for (final m in ElectricityAlertMode.values) m.key],
        ['a', 'b', 'c', 'd'],
      );
      expect(ElectricityAlertMode.fromKey('c'), ElectricityAlertMode.thresholdOrDaily);
      expect(
        ElectricityAlertMode.fromKey('乱写'),
        ElectricityAlertMode.threshold,
        reason: '认不出就回落默认档（默认 a）',
      );
    });

    test('脏字段各自夹紧 / 回落，不互相牵连', () {
      final prefs = AlertPrefs.fromJson(const {
        'electricityEnabled': 'yes',
        'electricityMode': 'b',
        'electricityThreshold': -5,
        'electricityDaysThreshold': 999,
        'netFeeEnabled': true,
        'netFeeDays': 0,
        'netFeeManualExpireOn': '2027-02-27',
        'gradeEnabled': true,
      });
      expect(prefs.electricityEnabled, isFalse, reason: '字符串 "yes" 不算 true');
      expect(prefs.electricityMode, ElectricityAlertMode.daily);
      expect(prefs.safeElectricityThreshold, greaterThan(0));
      expect(prefs.safeElectricityDaysThreshold, lessThanOrEqualTo(60));
      expect(prefs.safeNetFeeDays, 1, reason: '0 天要夹到最小 1 天');
      expect(prefs.safeManualExpireOn, DateTime(2027, 2, 27));
      expect(prefs.gradeEnabled, isTrue);
    });

    test('JSON 往返 + 手动到期日归一成本地零点', () {
      final prefs = AlertPrefs(
        electricityEnabled: true,
        netFeeManualExpireOn: DateTime(2027, 2, 27, 18, 30),
      );
      final back = AlertPrefs.fromJson(prefs.toJson());
      expect(back, prefs);
      expect(back.safeManualExpireOn, DateTime(2027, 2, 27));
      expect(back.safeManualExpireOn!.hour, 0);
    });
  });

  group('账本：容错、上限、换账号重置', () {
    test('脏样本各自丢弃 + 读回来也截断到上限 + 按时间排序', () {
      final state = AlertState.fromJson({
        'account': '  2202500001 ',
        'electricitySamples': [
          null,
          {'at': '不是时间', 'balance': 1},
          {'at': '2026-10-11T12:00:00.000', 'balance': 20},
          {'at': '2026-10-10T12:00:00.000', 'balance': 21},
          {'at': '2026-10-12T12:00:00.000', 'balance': 'x'},
        ],
        'electricityAlerted': 'true',
        'gradeNames': ['A', null, '', 'B'],
        'gradeSeeded': true,
      });
      expect(state.account, '2202500001');
      expect(state.electricitySamples.length, 2, reason: '坏样本与坏字段各丢各的');
      expect(
        state.electricitySamples.first.balance,
        21,
        reason: '解析后按时间从旧到新排',
      );
      expect(state.electricityAlerted, isFalse, reason: '字符串 "true" 不算 true');
      expect(state.gradeNames, ['A', 'B']);
    });

    test('★ 换账号 → 账本整份重置（否则新账号会继承「已播种」标记）', () {
      final old = AlertState(
        account: '2202500001',
        gradeNames: const ['A'],
        gradeSeeded: true,
        electricitySamples: [
          ElectricitySample(at: _t0, balance: 10),
        ],
        electricityAlerted: true,
        netFeeAlertedFor: '2027-02-27',
      );
      expect(identical(alertStateForAccount(old, '2202500001'), old), isTrue);
      final reset = alertStateForAccount(old, '2202500002');
      expect(reset.account, '2202500002');
      expect(reset.gradeSeeded, isFalse);
      expect(reset.gradeNames, isEmpty);
      expect(reset.electricitySamples, isEmpty);
      expect(reset.electricityAlerted, isFalse);
      expect(reset.netFeeAlertedFor, '');
    });
  });

  group('★ 电费：日均口径与「样本不足不许硬算」', () {
    test('最近 7 天线性斜率 = 日均消耗', () {
      final daily = electricityDailyUsage(
        _samples(now: _t0, start: 100, perDay: 4),
        _t0,
      );
      expect(daily, closeTo(4, 0.001));
    });

    test('样本不足（1~2 个点）→ null，绝不硬算', () {
      expect(
        electricityDailyUsage(
          [ElectricitySample(at: _t0, balance: 100)],
          _t0,
        ),
        isNull,
      );
      expect(
        electricityDailyUsage([
          ElectricitySample(at: _t0.subtract(const Duration(days: 1)), balance: 100),
          ElectricitySample(at: _t0, balance: 96),
        ], _t0),
        isNull,
        reason: '两个点也算「样本不足」（alertElectricityMinSamples = 3）',
      );
    });

    test('样本够但跨度不足一天 → 同样算数据不足', () {
      expect(
        electricityDailyUsage([
          for (var i = 0; i < 5; i++)
            ElectricitySample(
              at: _t0.subtract(Duration(minutes: 10 * (4 - i))),
              balance: 100 - i.toDouble(),
            ),
        ], _t0),
        isNull,
        reason: '几分钟内掉几度会被斜率放大成「一天掉几百度的假结论」',
      );
    });

    test('窗口外的老样本不参与（只算最近 7 天）', () {
      final daily = electricityDailyUsage([
        ElectricitySample(at: _t0.subtract(const Duration(days: 30)), balance: 999),
        ..._samples(now: _t0, start: 100, perDay: 3),
      ], _t0);
      expect(daily, closeTo(3, 0.001));
    });
  });

  group('★ 电费：阈值模式（验收 1 / 2）', () {
    final prefs = _electricityPrefs();

    test('掉到阈值下推一条；继续下跌不重复推', () {
      var state = const AlertState(account: '2202500001');
      // 1) 阈值以上：不推
      var r = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 25, unit: '度'),
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      state = r.state;

      // 2) 掉到阈值以下：推一条
      r = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 19, unit: '度'),
        now: _t0.add(const Duration(hours: 4)),
      );
      expect(r.notifications, hasLength(1));
      expect(r.notifications.single.id, alertElectricityNotifyId);
      expect(r.notifications.single.body, contains('19'));
      expect(r.notifications.single.body, contains('阈值 20'));
      state = r.state;
      expect(state.electricityAlerted, isTrue);

      // 3) 继续跌：一个都不许再推
      for (final balance in [18.0, 15.0, 9.0]) {
        r = _runElectricity(
          prefs: prefs,
          state: state,
          reading: ElectricityReading(balance: balance),
          now: _t0.add(Duration(hours: 4 + balance.toInt())),
        );
        expect(r.notifications, isEmpty, reason: '同一档位不重复轰炸（$balance）');
        state = r.state;
      }
    });

    test('★ 充值回升到阈值以上 → 标记清掉；再次跌破能再推一条', () {
      var state = const AlertState(account: '2202500001');
      var r = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 15),
        now: _t0,
      );
      expect(r.notifications, hasLength(1));
      state = r.state;

      // 充值到 26 度（> 阈值 + 滞回带 5）→ 只是解除标记，不推通知
      r = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 26),
        now: _t0.add(const Duration(days: 1)),
      );
      expect(r.notifications, isEmpty);
      expect(r.state.electricityAlerted, isFalse, reason: '回升这么多才算「充过值」');
      state = r.state;

      r = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 14),
        now: _t0.add(const Duration(days: 2)),
      );
      expect(r.notifications, hasLength(1), reason: '再次跌破要能再提醒一次');
    });

    test('阈值附近的抖动不会反复推（滞回带 5 度）', () {
      var state = const AlertState(account: '2202500001');
      state = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 19),
        now: _t0,
      ).state;
      // 只回升到 21（没超过 20 + 5）→ 标记还在，下一次跌破也不推
      state = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 21),
        now: _t0.add(const Duration(hours: 1)),
      ).state;
      expect(state.electricityAlerted, isTrue);
      final again = _runElectricity(
        prefs: prefs,
        state: state,
        reading: const ElectricityReading(balance: 19.5),
        now: _t0.add(const Duration(hours: 2)),
      );
      expect(again.notifications, isEmpty);
    });

    test('未绑定宿舍 → 状态行说明原因（不是空白），也不推通知', () {
      final r = _runElectricity(
        prefs: prefs,
        state: const AlertState(),
        reading: ElectricityReading.unbound,
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.electricityStatus, isNotEmpty);
      expect(r.electricityStatus, contains('未绑定宿舍'));
    });

    test('没取到数（网络失败）与「未绑定」说法不同', () {
      final r = runAlertCheck(
        prefs: prefs,
        state: const AlertState(),
        electricity: null,
        netFee: null,
        gradeNames: null,
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.electricityStatus, contains('没取到电费'));
      expect(r.state.electricitySamples, isEmpty, reason: '取不到就不许记样本');
    });
  });

  group('★ 电费：四种模式（验收 3 / 4）', () {
    test('b 模式：按日均算「还能用几天」，样本不足时一条都不推且如实说数据不足', () {
      final prefs = _electricityPrefs(mode: ElectricityAlertMode.daily, days: 2);
      // 样本充足：日均 4 度，余量 6 度 → 还能用 1.5 天 ≤ 2 天 → 推
      final enough = _runElectricity(
        prefs: prefs,
        state: AlertState(electricitySamples: _samples(now: _t0, start: 100, perDay: 4)),
        reading: const ElectricityReading(balance: 6),
        now: _t0,
      );
      expect(enough.notifications, hasLength(1));
      expect(enough.notifications.single.body, contains('还能用'));

      // 样本不足：只有 1 个点 → 不硬算、不推，状态行明说「数据不足」
      final poor = _runElectricity(
        prefs: prefs,
        state: AlertState(electricitySamples: _samples(now: _t0, start: 100, perDay: 4, days: 1)),
        reading: const ElectricityReading(balance: 6),
        now: _t0,
      );
      expect(poor.notifications, isEmpty, reason: '样本不足不许硬算，更不许按阈值偷推');
      expect(poor.electricityStatus, contains('数据不足'));
    });

    test('b 模式看的是天数，不看阈值：余量很低但日均也很低时不推', () {
      final prefs = _electricityPrefs(mode: ElectricityAlertMode.daily, days: 2);
      final r = _runElectricity(
        prefs: prefs,
        state: AlertState(electricitySamples: _samples(now: _t0, start: 100, perDay: 0.5)),
        reading: const ElectricityReading(balance: 5),
        now: _t0,
      );
      // 余量 5 度、日均 0.5 度 → 还能用 10 天 > 2 天：b 模式不推（阈值模式才会推）
      expect(r.notifications, isEmpty);
      expect(r.electricityStatus, contains('还能用 10 天'));
    });

    test('c 模式（或）：命中任一侧就推；d 模式（与）：两侧都命中才推', () {
      final orPrefs = _electricityPrefs(
        mode: ElectricityAlertMode.thresholdOrDaily,
        days: 2,
      );
      final andPrefs = _electricityPrefs(
        mode: ElectricityAlertMode.thresholdAndDaily,
        days: 2,
      );
      final samples = _samples(now: _t0, start: 100, perDay: 4);

      // 只命中「天数」（余量 6 / 日均 4 = 1.5 天，但 6 ≤ 20 也命中阈值 —— 换一个
      // 只命中天数的组合：余量 30、日均 20 → 1.5 天，且 30 > 20 不命中阈值）。
      final onlyDays = _samples(now: _t0, start: 200, perDay: 20);
      final orDays = _runElectricity(
        prefs: orPrefs,
        state: AlertState(electricitySamples: onlyDays),
        reading: const ElectricityReading(balance: 30),
        now: _t0,
      );
      expect(orDays.notifications, hasLength(1), reason: 'c：天数命中就推');
      final andDays = _runElectricity(
        prefs: andPrefs,
        state: AlertState(electricitySamples: onlyDays),
        reading: const ElectricityReading(balance: 30),
        now: _t0,
      );
      expect(andDays.notifications, isEmpty, reason: 'd：阈值没命中就不推');

      // 只命中「阈值」（余量 19、日均 0.5 → 还能用 38 天）
      final onlyThreshold = _samples(now: _t0, start: 100, perDay: 0.5);
      expect(
        _runElectricity(
          prefs: orPrefs,
          state: AlertState(electricitySamples: onlyThreshold),
          reading: const ElectricityReading(balance: 19),
          now: _t0,
        ).notifications,
        hasLength(1),
      );
      expect(
        _runElectricity(
          prefs: andPrefs,
          state: AlertState(electricitySamples: onlyThreshold),
          reading: const ElectricityReading(balance: 19),
          now: _t0,
        ).notifications,
        isEmpty,
      );

      // 两侧都命中（余量 6、日均 4 → 1.5 天，且 6 ≤ 20）
      expect(
        _runElectricity(
          prefs: andPrefs,
          state: AlertState(electricitySamples: samples),
          reading: const ElectricityReading(balance: 6),
          now: _t0,
        ).notifications,
        hasLength(1),
      );
    });

    test('c 模式样本不足时仍按阈值那一半判断，且文案写明数据不足', () {
      final prefs = _electricityPrefs(
        mode: ElectricityAlertMode.thresholdOrDaily,
        days: 2,
      );
      final r = _runElectricity(
        prefs: prefs,
        state: AlertState(electricitySamples: _samples(now: _t0, start: 100, perDay: 4, days: 1)),
        reading: const ElectricityReading(balance: 19),
        now: _t0,
      );
      expect(r.notifications, hasLength(1));
      expect(r.notifications.single.body, contains('数据不足'));
    });
  });

  group('★ 网费：计费周期、剩余天数与两条兜底（验收 1~5）', () {
    final prefs = const AlertPrefs(netFeeEnabled: true, netFeeDays: 7);

    NetFeeAlertVerdict verdict({
      NetFeeReading? reading,
      AlertPrefs? override,
      DateTime? now,
      String alertedFor = '',
    }) => evaluateNetFeeAlert(
      reading: reading,
      prefs: override ?? prefs,
      now: now ?? _t0,
      alertedFor: alertedFor,
    );

    test('一级取数：距到期 ≤ N 天推一条，文案含具体日期与剩余天数', () {
      final expire = _t0.add(const Duration(days: 5));
      final v = verdict(
        reading: NetFeeReading(
          startAt: DateTime(2026, 9, 13),
          expireAt: expire,
        ),
      );
      expect(v.shouldAlert, isTrue);
      expect(v.daysLeft, 5);
      final text = netFeeAlertText(verdict: v, prefs: prefs);
      expect(text.body, contains('2026-09-13'));
      expect(text.body, contains('2026-10-16'));
      expect(text.body, contains('还剩 5 天'));
      expect(text.body, contains('30 个日历日'));
    });

    test('★ expireAt 当天算最后一天（零点按日比较，不许算成「昨天已过期」）', () {
      final v = verdict(reading: NetFeeReading(expireAt: DateTime(2026, 10, 11, 0)));
      expect(v.daysLeft, 0);
      expect(v.shouldAlert, isTrue);
      expect(netFeeAlertText(verdict: v, prefs: prefs).body, contains('今天是最后一天'));

      // 隔天才是「已过期 1 天」
      final v2 = verdict(
        reading: NetFeeReading(expireAt: DateTime(2026, 10, 11, 0)),
        now: DateTime(2026, 10, 12, 9),
      );
      expect(v2.daysLeft, -1);
      expect(netFeeAlertText(verdict: v2, prefs: prefs).body, contains('已过期 1 天'));
    });

    test('同一个到期日只推一次（续费后到期日变了才允许再推）', () {
      final reading = NetFeeReading(expireAt: DateTime(2026, 10, 16));
      expect(verdict(reading: reading).shouldAlert, isTrue);
      expect(
        verdict(reading: reading, alertedFor: '2026-10-16').shouldAlert,
        isFalse,
        reason: '同一天不重复推',
      );
      expect(
        verdict(
          reading: NetFeeReading(expireAt: DateTime(2026, 10, 15)),
          alertedFor: '2026-10-16',
        ).shouldAlert,
        isTrue,
        reason: '续费后到期日变了 → 重新允许提醒',
      );
    });

    test('二级兜底：一级取不到就用手动值，并标明是手动值', () {
      final withManual = prefs.copyWith(
        netFeeManualExpireOn: DateTime(2026, 10, 14),
      );
      final v = verdict(reading: null, override: withManual);
      expect(v.expiry.source, NetFeeExpirySource.manual);
      expect(v.expiry.source.label, '手动设置的值');
      expect(v.daysLeft, 3);
      expect(v.shouldAlert, isTrue);
      expect(v.statusText, contains('手动设置的值'));
    });

    test('★ 两层都取不到 → 如实说「取不到到期日」，不猜、不推', () {
      final v = verdict(reading: NetFeeReading());
      expect(v.expiry.source, NetFeeExpirySource.none);
      expect(v.hasExpiry, isFalse);
      expect(v.shouldAlert, isFalse);
      expect(v.statusText, contains('取不到'));
      expect(v.statusText, contains('手动设置'));
    });

    test('停机（useFlag == 0）→ 如实区分「停机」与「到期」', () {
      final v = verdict(
        reading: NetFeeReading(
          expireAt: _t0.add(const Duration(days: 2)),
          active: false,
        ),
      );
      expect(v.stopped, isTrue);
      expect(v.shouldAlert, isFalse, reason: '停机时谈到期没有意义');
      expect(v.statusText, contains('停机'));
    });

    test('距到期还早 → 不推，但状态行给出周期与剩余天数', () {
      final v = verdict(
        reading: NetFeeReading(
          startAt: DateTime(2026, 9, 13),
          expireAt: _t0.add(const Duration(days: 25)),
        ),
      );
      expect(v.shouldAlert, isFalse);
      expect(v.statusText, contains('2026-09-13'));
      expect(v.statusText, contains('还剩 25 天'));
    });

    test('计费周期文案：起 ~ 止（一头缺就写一头）', () {
      // ⚠ 真身在**网络服务**模块（`network_service_format.dart`），
      // 这里是预警侧的转发别名 —— 详解与本字段的术语守卫见
      // `test/net_fee_cycle_test.dart`（那笔改动单独成组）。
      expect(kNetFeeCycleLabel, '计费周期');
      expect(
        netFeeCycleText(
          startAt: DateTime(2026, 9, 13),
          expireAt: DateTime(2027, 2, 27),
        ),
        '2026-09-13 ~ 2027-02-27',
      );
      expect(NetFeeExpiry(source: NetFeeExpirySource.account).cycleText, '');
    });
  });

  group('★ 出成绩了：首轮播种、逐门比对、撤回不刷屏（验收 1~5）', () {
    test('首轮只播种：一条都不推，但账本记下了', () {
      final plan = gradeAlertPlan(
        currentNames: ['高等数学', '线性代数'],
        state: const AlertState(account: '2202500001'),
      );
      expect(plan.firstRun, isTrue);
      expect(plan.added, isEmpty);
      expect(plan.removed, isEmpty);
      expect(gradeAlertNotifications(plan), isEmpty);
      expect(plan.names, ['高等数学', '线性代数']);
    });

    test('第二轮新增一门 → 推一条「<课程名>出成绩了」', () {
      var state = gradeAlertApplyPlan(
        const AlertState(account: '2202500001'),
        gradeAlertPlan(
          currentNames: const ['高等数学'],
          state: const AlertState(account: '2202500001'),
        ),
      );
      final plan = gradeAlertPlan(
        currentNames: const ['高等数学', '线性代数'],
        state: state,
      );
      expect(plan.firstRun, isFalse);
      expect(plan.added, ['线性代数']);
      final notes = gradeAlertNotifications(plan);
      expect(notes, hasLength(1));
      expect(notes.single.body, '线性代数 出成绩了');
      expect(notes.single.id, gradeAlertNotifyId('线性代数'));

      // 同一门不再重复推
      state = gradeAlertApplyPlan(state, plan);
      final again = gradeAlertPlan(
        currentNames: const ['高等数学', '线性代数'],
        state: state,
      );
      expect(gradeAlertNotifications(again), isEmpty);
    });

    test('★ 撤回也推，且**同一门课用同一个 id**（原地更新、不刷屏）', () {
      final seeded = gradeAlertApplyPlan(
        const AlertState(account: '2202500001'),
        gradeAlertPlan(
          currentNames: const ['高等数学', '线性代数'],
          state: const AlertState(account: '2202500001'),
        ),
      );
      final plan = gradeAlertPlan(
        currentNames: const ['高等数学'],
        state: seeded,
      );
      expect(plan.removed, ['线性代数']);
      final notes = gradeAlertNotifications(plan);
      expect(notes, hasLength(1));
      expect(notes.single.body, '线性代数 成绩已撤回');
      expect(
        notes.single.id,
        gradeAlertNotifyId('线性代数'),
        reason: '撤回与新增落在同一条通知上（id 按课程名算，不按整句文案算）',
      );

      // 反复跑同一趟：id 一样 → 通知栏那边是原地更新，不会越堆越多
      final repeat = gradeAlertNotifications(
        gradeAlertPlan(currentNames: const ['高等数学'], state: seeded),
      );
      expect(repeat.single.id, notes.single.id);
    });

    test('课程名重复出现只算一门；空白名丢弃', () {
      final plan = gradeAlertPlan(
        currentNames: const ['高等数学', '高等数学', '  ', ''],
        state: const AlertState(gradeSeeded: true, gradeNames: ['高等数学']),
      );
      expect(plan.added, isEmpty);
      expect(plan.names, ['高等数学']);
    });

    test('一次新增过多门 → 单发上限 + 一条汇总', () {
      final plan = gradeAlertPlan(
        currentNames: [for (var i = 0; i < 9; i++) '课程$i'],
        state: const AlertState(gradeSeeded: true),
      );
      final notes = gradeAlertNotifications(plan);
      expect(notes.length, gradeAlertMaxPerRun + 1);
      expect(notes.last.id, gradeAlertOverflowNotifyId);
      expect(notes.last.title, contains('还有'));
    });

    test('★ 唯一文案实现：同一段文案在四处调用点都由 gradeChangeText 产出', () {
      // 文案与通知 id 的**唯一实现**在 `lib/shared/domain/grade_change_text.dart`
      // （住在 shared 是为了不造出 feature 双向依赖环）；那边的守卫与
      // 「showGradeChanges 接上线」的源码守卫见 `test/grade_notify_test.dart`。
      final text = gradeChangeText(
        addedNames: const ['高等数学'],
        removedNames: const ['线性代数'],
      );
      expect(text.title, '成绩更新');
      expect(text.summary, '高等数学 出成绩了；线性代数 成绩已撤回');
      expect(
        gradeChangeText(addedNames: const [' '], removedNames: const []).isEmpty,
        isTrue,
      );
    });

    test('通知 id 落在登记区间内且稳定（同课程名跨进程同一个 id）', () {
      for (final name in ['高等数学', '线性代数', '大学英语（三）']) {
        final id = gradeAlertNotifyId(name);
        expect(id, greaterThanOrEqualTo(gradeAlertNotifyIdBase));
        expect(id, lessThan(gradeAlertNotifyIdBase + gradeAlertNotifyIdSpan));
        expect(id, gradeAlertNotifyId(name));
      }
      expect(
        gradeAlertOverflowNotifyId,
        gradeAlertNotifyIdBase + gradeAlertNotifyIdSpan,
      );
      expect(gradeAlertNotifyIdBase, 972000, reason: '台账改动要同步 §51.8');
    });
  });

  group('★ 编排：一趟检查的整体口径', () {
    test('三个开关全关 → 三行状态各说「未开启」，一条通知都不发', () {
      final r = runAlertCheck(
        prefs: const AlertPrefs(),
        state: const AlertState(),
        electricity: const ElectricityReading(balance: 1),
        netFee: NetFeeReading(expireAt: _t0),
        gradeNames: const ['A'],
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.electricityStatus, contains('未开启'));
      expect(r.netFeeStatus, contains('未开启'));
      expect(r.gradeStatus, contains('未开启'));
    });

    test('成绩取不到 → 状态行如实说「没取到」，且**不播种**（否则新成绩会被静默吞掉）', () {
      final r = runAlertCheck(
        prefs: const AlertPrefs(gradeEnabled: true),
        state: const AlertState(account: '2202500001'),
        electricity: null,
        netFee: null,
        gradeNames: null,
        now: _t0,
      );
      expect(r.notifications, isEmpty);
      expect(r.gradeStatus, contains('没取到'));
      expect(r.state.gradeSeeded, isFalse);
    });

    test('防抖闸门：距上次检查不足周期的 80% → 不跑', () {
      final state = AlertState(lastCheckAt: _t0);
      expect(
        alertsDue(
          state: state,
          now: _t0.add(const Duration(minutes: 5)),
          interval: const Duration(minutes: 16),
        ),
        isFalse,
      );
      expect(
        alertsDue(
          state: state,
          now: _t0.add(const Duration(minutes: 14)),
          interval: const Duration(minutes: 16),
        ),
        isTrue,
      );
      expect(
        alertsDue(
          state: const AlertState(),
          now: _t0,
          interval: const Duration(minutes: 16),
        ),
        isTrue,
      );
    });

    test('一趟里三类可以同时命中（通知 id 互不重叠）', () {
      final r = runAlertCheck(
        prefs: AlertPrefs(
          electricityEnabled: true,
          netFeeEnabled: true,
          gradeEnabled: true,
        ),
        state: AlertState(
          account: '2202500001',
          gradeNames: const ['高等数学'],
          gradeSeeded: true,
        ),
        electricity: const ElectricityReading(balance: 10),
        netFee: NetFeeReading(expireAt: _t0.add(const Duration(days: 1))),
        gradeNames: const ['高等数学', '线性代数'],
        now: _t0,
      );
      expect(r.notifications, hasLength(3));
      expect(
        r.notifications.map((n) => n.id).toSet(),
        hasLength(3),
        reason: '三条通知的 id 必须互不相同',
      );
      expect(r.state.lastCheckAt, _t0);
      expect(r.state.lastResult, contains('3'));
    });
  });

  group('★ 源码守卫', () {
    test('通知 id 区间已登记且不与既有的撞（88xx / 92 万 / 94 万 / 96 万）', () {
      const ledger = <String>[
        'lib/features/chaoxing/domain/chaoxing_notice_push.dart',
        'lib/features/ims/schedule/data/class_reminder_sync.dart',
        'lib/shared/services/android_notification_service.dart',
      ];
      for (final path in ledger) {
        expect(File(path).existsSync(), isTrue, reason: '$path 不见了，台账要重新核');
      }
      // 本模块自己的登记：970000 起，且与学习通推送的 960000..999999 不重叠 ——
      // ⚠ 学习通那段是**到 999999 的整段**，所以这里只断言「本模块落在 97 万段内」。
      expect(alertNotifyIdBase, 970000);
      expect(alertElectricityNotifyId, 970000);
      expect(alertNetFeeNotifyId, 970001);
      expect(alertTestNotifyId, 970002);
      expect(gradeAlertNotifyIdBase, 972000);
      expect(gradeAlertNotifyIdSpan, 4000);
      expect(gradeAlertOverflowNotifyId, 976000);
      // 2026-11-09 追加的四条（体测 / 排名 / 志愿 / 分数汇总）——都不许与上面撞。
      expect(alertTiceNotifyId, 977000);
      expect(alertRankNotifyId, 977001);
      expect(alertVolunteerNotifyId, 977002);
      expect(gradeScoreOverflowNotifyId, 977003);
      expect(
        {alertTiceNotifyId, alertRankNotifyId, alertVolunteerNotifyId,
              gradeScoreOverflowNotifyId}
            .length,
        4,
      );
      // 点通知跳哪一页：映射只有一处（`alertRouteOf`），且五类各有去处。
      expect(alertRouteOf(alertTiceNotifyId), 'tice');
      expect(alertRouteOf(alertVolunteerNotifyId), 'volunteer');
      expect(alertRouteOf(alertElectricityNotifyId), 'electricity');
      expect(alertRouteOf(alertNetFeeNotifyId), 'netfee');
      expect(alertRouteOf(alertRankNotifyId), 'grades');
      expect(alertRouteOf(gradeAlertNotifyId('高等数学')), 'grades');
      // 桌面 / 安卓那两处写死的 job id 不许被本模块占用
      final scheduler = _read(
        'android/app/src/main/kotlin/com/example/smarter_jxufe/widget/WidgetRefreshScheduler.kt',
      );
      expect(scheduler.contains('PERIODIC_JOB_ID = 8802'), isTrue);
      expect(scheduler.contains('ONE_SHOT_JOB_ID = 8803'), isTrue);
    });

    test('★ 术语与「每月 X 号」的守卫搬到 `test/net_fee_cycle_test.dart`', () {
      // 那笔改动（失效日期 → 计费周期）单独成组，守卫跟着它走；
      // 这里只确认预警侧确实用的是唯一出处（而不是自己写一个字面量）。
      expect(kNetFeeCycleLabel, '计费周期');
      final alerts = _read('lib/features/alerts/domain/net_fee_alert.dart');
      expect(alerts.contains("'计费周期'"), isFalse, reason: '不许在预警里另写一份');
      expect(alerts.contains('kNetFeeCycleLabel'), isTrue);
    });

    test('★ 回归：预警文案里不许出现「每月 X 号」（30 日周期会漂移）', () {
      final rx = RegExp(r'每月\s*\d+\s*[日号]');
      final hits = <String>[];
      for (final entity in Directory('lib/features/alerts').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        for (final line in entity.readAsStringSync().split('\n')) {
          if (rx.hasMatch(line)) hits.add('${entity.path}: $line');
        }
      }
      expect(hits, isEmpty);
    });

    test('★ 卡片里不许判平台（门控落在运行期实现里）', () {
      final card = _read(
        'lib/features/settings/presentation/widgets/settings_cards_alerts.dart',
      );
      // ⚠ 只认**代码**：注释里为了说明这件事会提到「dart:io 那套」，
      // 所以判据是 import 行与 `Platform.` 调用，而不是裸字符串。
      for (final line in card.split('\n')) {
        if (line.trimLeft().startsWith('import') &&
            line.contains('dart:io')) {
          fail('卡片不许 import dart:io：$line');
        }
        expect(
          RegExp(r'Platform\.[a-zA-Z]').hasMatch(line),
          isFalse,
          reason: '卡片不许判平台：$line',
        );
      }
      expect(
        card.contains('runsInBackground'),
        isTrue,
        reason: '平台差异要靠运行期实现回答，而不是卡片自己判',
      );
      // 门控确实在运行期实现（按平台挑那一份）里
      final providers = _read(
        'lib/features/alerts/data/providers/alerts_providers.dart',
      );
      expect(providers.contains('Platform.isAndroid'), isTrue);
      expect(providers.contains('Platform.isWindows'), isTrue);
      expect(providers.contains('AlertsDesktopRuntime('), isTrue);
    });

    test('★ 后台那趟不碰 Hive / Riverpod（与 §46 / 桌面小组件同一条纪律）', () {
      final entry = _read('lib/features/home_widget/data/home_widget_background.dart');
      // ⚠ 判据是「有没有 import / 调用」，不是裸词 `Hive` ——
      // 后台那趟的注释里正是靠「不碰 Hive」这句话解释纪律的。
      for (final line in entry.split('\n')) {
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//')) continue; // 注释不算
        if (trimmed.startsWith('import') || trimmed.startsWith('export')) {
          expect(
            trimmed.contains('hive') || trimmed.contains('riverpod'),
            isFalse,
            reason: '后台 isolate 不许 import Hive / Riverpod：$line',
          );
        }
        expect(
          RegExp(r'\b(Hive|ProviderContainer|ProviderScope)\b').hasMatch(line),
          isFalse,
          reason: '后台 isolate 不许用 Hive / Riverpod：$line',
        );
      }
      // 取数只走这几条现成链路，不新起换证链
      expect(entry.contains('_withImsSession'), isTrue);
      expect(entry.contains('NetworkServiceRemoteDataSource'), isTrue);
      expect(
        entry.contains('AuthRemoteDataSource'),
        isTrue,
        reason: 'TGC 静默续期那条现成链路要复用，不是自己另写一套',
      );
    });

    test('★ 成绩文案只有一份实现：成绩页与两份系统通知都转调它', () {
      final screen = _read('lib/features/ims/grades/presentation/grades_screen.dart');
      expect(screen.contains('出成绩了'), isFalse, reason: '第二份文案拼装要删掉');
      expect(screen.contains('成绩已撤回'), isFalse);
      expect(screen.contains('gradeChangeText'), isTrue, reason: '文案取自唯一实现');
      for (final path in const [
        'lib/shared/services/android_notification_service.dart',
        'lib/shared/services/windows_notification_service.dart',
      ]) {
        expect(_read(path).contains('gradeChangeText'), isTrue, reason: path);
        expect(_read(path).contains('出成绩了'), isFalse, reason: '$path 不许再拼一份');
      }
      // 「showGradeChanges 接上线」的完整守卫（含调用点统计）在
      // `test/grade_notify_test.dart`（那笔改动单独成组）。
    });

    test('★ 安卓原生契约：通道 / 方法 / 通知通道 id / 存储键四处对齐', () {
      final dart = _read('lib/features/alerts/data/alerts_bridge.dart');
      final kt = _read(
        'android/app/src/main/kotlin/com/example/smarter_jxufe/alerts/AlertsBridge.kt',
      );
      expect(
        dart.contains("MethodChannel('smarter_jxufe/alerts')"),
        isTrue,
        reason: 'Dart 侧通道名是契约的一半',
      );
      expect(kt.contains('CHANNEL = "smarter_jxufe/alerts"'), isTrue);
      for (final method in [
        'readPrefs',
        'writePrefs',
        'readState',
        'writeState',
        'postNotice',
        'requestCheckNow',
      ]) {
        expect(dart.contains("'$method'"), isTrue, reason: 'Dart 侧少了 $method');
        expect(kt.contains('"$method"'), isTrue, reason: '原生侧少了 $method');
      }
      expect(
        kt.contains('CHANNEL_ID = "alerts"'),
        isTrue,
        reason: '通知通道 id 变了用户的通知设置会重置',
      );
      // 存储与小组件同一份 SharedPreferences（两条桥读同一组键）
      final store = _read(
        'android/app/src/main/kotlin/com/example/smarter_jxufe/widget/HomeWidgetStore.kt',
      );
      expect(store.contains('alert_prefs'), isTrue);
      expect(store.contains('alert_state'), isTrue);
      // 两条引擎都要挂上（主引擎 = 设置页；后台引擎 = 那趟检查）
      expect(
        _read('android/app/src/main/kotlin/com/example/smarter_jxufe/MainActivity.kt')
            .contains('AlertsBridge('),
        isTrue,
      );
      expect(
        _read(
          'android/app/src/main/kotlin/com/example/smarter_jxufe/widget/WidgetRefreshJobService.kt',
        ).contains('AlertsBridge('),
        isTrue,
      );
    });

    test('★ 预警那条通道**不搭**小组件的桥（否则 alerts ⇄ home_widget 成环）', () {
      final widgetBridge = _read(
        'lib/features/home_widget/data/home_widget_bridge.dart',
      );
      for (final forbidden in const [
        'readAlertPrefs',
        'writeAlertPrefs',
        'readAlertState',
        'writeAlertState',
        'postAlertNotice',
        'requestRefreshNow',
      ]) {
        expect(
          widgetBridge.contains(forbidden),
          isFalse,
          reason: '预警的桥方法不该挂在 $widgetBridge 上（$forbidden）',
        );
      }
      final ktWidget = _read(
        'android/app/src/main/kotlin/com/example/smarter_jxufe/widget/HomeWidgetBridge.kt',
      );
      for (final forbidden in const [
        '"readAlertPrefs"',
        '"postAlertNotice"',
        '"requestRefreshNow"',
      ]) {
        expect(ktWidget.contains(forbidden), isFalse, reason: forbidden);
      }
    });

    test('★ 桌面：托盘图标常显，两个功能只投递气泡（不再各建 / 各摘图标）', () {
      final tray = _read('lib/core/desktop/tray_bridge.dart');
      expect(tray.contains("'smarter_jxufe/tray'"), isTrue);
      expect(
        tray.contains('installBalloonClickHandler'),
        isTrue,
        reason: '点气泡才跳页（点图标只把窗口拉起来）',
      );
      expect(
        tray.contains('acquire('),
        isFalse,
        reason: '租约随「图标常显」一起撤掉了：图标不归任何功能所有',
      );
      final chaoxing = _read(
        'lib/features/chaoxing/data/chaoxing_notice_push_runtime.dart',
      );
      expect(chaoxing.contains('DesktopTrayBridge.notify'), isTrue);
      final alerts = _read('lib/features/alerts/data/alerts_runtime.dart');
      expect(alerts.contains('DesktopTrayBridge.notify'), isTrue);
      expect(
        alerts.contains('configure('),
        isTrue,
        reason: '开关只决定定时器：配置入口仍在，但不该再碰托盘图标',
      );
    });

    test('★ GUID 镜像：写明了是用户拍板的例外，且写清镜像的是什么、不是什么', () {
      final sync = _read('lib/features/home_widget/data/home_widget_sync.dart');
      expect(sync.contains("'guid': guid"), isTrue);
      expect(sync.contains('用户拍板的例外'), isTrue);
      expect(
        sync.contains('TGC / 密码 / 会话票据'),
        isTrue,
        reason: '必须写清「镜像的是 GUID，不是票据」，免得下一个人顺手把 TGC 也镜像一份',
      );
      expect(sync.contains("'enrollYear': enrollYear"), isTrue);
      // 保存动作上也挂了镜像钩子（不是只靠首帧 / 回前台兜底）
      final guid = _read('lib/features/platform_guid/data/providers/guid_providers.dart');
      expect(guid.contains('platformGuidMirrorHook'), isTrue);
      expect(guid.contains('Future<bool> savePlatformGuid('), isTrue);
      expect(
        _read(
          'lib/features/home_widget/presentation/home_widget_sync_scope.dart',
        ).contains('platformGuidMirrorHook ??='),
        isTrue,
        reason: '组装根（HomeWidgetSyncScope）把钩子接到「重推认证快照」上',
      );
    });

    test('★ 设置页：新节登记在枚举末尾，卡片挂在设置页里', () {
      final section = _read('lib/design/settings_section.dart');
      expect(section.contains("alerts('通知与预警')"), isTrue);
      final screen = _read('lib/features/settings/presentation/settings_screen.dart');
      expect(screen.contains('SettingsSection.alerts'), isTrue);
      expect(screen.contains('SettingsAlertsCard()'), isTrue);
      expect(
        _read('lib/features/settings/presentation/widgets/settings_cards.dart')
            .contains("export 'settings_cards_alerts.dart';"),
        isTrue,
      );
    });

    testWidgets('★ 设置页只渲染本节时页面不是空的（分区过滤真的挂上了）', (tester) async {
      // 视口给足：设置页是 ListView，矮视口下靠后的节根本不在树上。
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: SettingsScreen(sections: [SettingsSection.alerts]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 标题栏 = 节名；三个开关与「立即检查一次」都在。
      expect(find.text('通知与预警'), findsWidgets);
      expect(find.byKey(const Key('alertsElectricitySwitch')), findsOneWidget);
      expect(find.byKey(const Key('alertsNetFeeSwitch')), findsOneWidget);
      expect(find.byKey(const Key('alertsGradeSwitch')), findsOneWidget);
      expect(find.byKey(const Key('alertsCheckNow')), findsOneWidget);
      expect(find.byKey(const Key('alertsStatus')), findsOneWidget);
      expect(find.textContaining('关掉 App 就收不到'), findsOneWidget);
      expect(find.textContaining('实际触发时间由系统省电策略决定'), findsNothing);
      // 没开电费预警时，细则整块置灰但仍在树上（值保留，开回来还在）。
      expect(
        find.byKey(const Key('alertsElectricityModeRow')),
        findsOneWidget,
      );
    });

    testWidgets('alert threshold sheet shows the preset labels and note', (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = AlertPrefsStore(
        initial: const AlertPrefs(electricityEnabled: true),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [alertPrefsStoreProvider.overrideWith((ref) => store)],
          child: const MaterialApp(
            home: SettingsScreen(sections: [SettingsSection.alerts]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('alertsElectricityThresholdRow')));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const Key('alertsElectricityThresholdSheet'));
      expect(sheet, findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('余量低于多少度提醒')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('100 度')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.textContaining('默认 20 度')), findsOneWidget);
    });

    testWidgets('★ 拨开关会落盘 + 同步运行期（唯一写入点是这张卡）', (tester) async {
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // 截住托盘通道：拨开关**不该**碰它一下（图标常显，开关只管定时器）。
      // 这也是老坑的守卫：真的走一趟 `invokeMethod(...).timeout(5s)` 会在假异步区
      // 里留下永不取消的定时器（2026-10-16 的 `A Timer is still pending`）。
      final toastCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(DesktopTrayBridge.channel, (call) async {
            toastCalls.add(call);
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(DesktopTrayBridge.channel, null);
      });

      final store = AlertPrefsStore(initial: const AlertPrefs());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // ⚠ 必须给一个已登录账号：未登录时 `AlertsSync` 一律 configure(全关)
            // （背景那趟没有账号可查，排了也是白跑）。
            currentAccountProvider.overrideWith((ref) => '2202500001'),
            alertPrefsStoreProvider.overrideWith((ref) => store),
          ],
          child: const MaterialApp(
            home: SettingsScreen(sections: [SettingsSection.alerts]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('alertsGradeSwitch')));
      // 拨完开关要走「保存偏好 → 同步运行期 → 弹提示」这条异步链，
      // 多泵几帧把它推完（`pumpAndSettle` 不会等没有帧的 future）。
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      expect(store.prefs.gradeEnabled, isTrue);
      expect(store.prefs.electricityEnabled, isFalse);
      expect(
        toastCalls,
        isEmpty,
        reason: '托盘图标常显：拨通知开关不该动托盘通道（那是 ✕ 行为与气泡的地盘）',
      );
      expect(
        find.byType(SnackBar),
        findsOneWidget,
        reason: '拨完开关要给一句可见反馈',
      );
    });

    test('★ 运行期同步挂在首帧 / 回前台的同一处（排在认证快照之后）', () {
      final scope = _read(
        'lib/features/home_widget/presentation/home_widget_sync_scope.dart',
      );
      expect(scope.contains('alertsSyncProvider'), isTrue);
      expect(
        scope.indexOf('pushAuthSnapshot()') < scope.indexOf('_syncAlerts()'),
        isTrue,
        reason: '后台那趟要读快照里的 GUID / 入学年，镜像必须先写',
      );
    });
  });
}
