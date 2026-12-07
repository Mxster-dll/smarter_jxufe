/// 桌面端（Windows）那条「通知与预警」链路的守卫。
///
/// 与 `alerts_test.dart`（纯领域 + 源码契约）互补：这里跑的是**真实运行期实现**
/// —— `AlertsDesktopRuntime` 的检查主体 + 托盘通知桥（用一个假的 MethodChannel
/// 接住原生调用），以及平台分流那条分支。
///
/// ⚠ 测试宿主是 Windows：`Platform.isWindows` 为真、`Platform.isAndroid` 为假，
/// 正好把「按平台挑实现」也测到了（Android 那份在真机上验，见 §51 的验收清单）。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_check_readers.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_codec.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_prefs_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_state_store.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_runtime.dart';
import 'package:smarter_jxufe/features/alerts/data/providers/alerts_providers.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/desktop_alert_check_receipt.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_score_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/rank_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';
import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late List<MethodCall> toastCalls;
  late ElectricityReading? electricity;
  late NetFeeReading? netFee;
  late List<String>? gradeNames;
  late Map<String, String> gradeScores;
  late WeightedRankReading? rank;
  late TiceReading? tice;
  late double? volunteerHours;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('alerts_desktop');
    Hive.init(tempDir.path);
    await Hive.openBox<String>(alertsPrefsBoxName);
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    toastCalls = <MethodCall>[];
    electricity = null;
    netFee = null;
    gradeNames = null;
    gradeScores = {};
    rank = null;
    tice = null;
    volunteerHours = null;
    // ⚠ 账本落在同一个 Hive box 里：每个用例都要从空账本开始，否则上一个用例
    // 播下的种会让「首轮只播种」这类断言直接失真（§46 的桌面守卫踩过）。
    await Hive.box<String>(alertsPrefsBoxName).clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopTrayBridge.channel, (call) async {
          toastCalls.add(call);
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopTrayBridge.channel, null);
  });

  ProviderContainer container(AlertPrefs prefs) {
    final c = ProviderContainer(
      overrides: [
        currentAccountProvider.overrideWith((ref) => '2202500001'),
        alertPrefsStoreProvider.overrideWith(
          (ref) => AlertPrefsStore(initial: prefs),
        ),
        desktopAlertReadersProvider.overrideWithValue(
          (_, _) => AlertCheckReaders(
            electricity: () async => electricity,
            netFee: () async => netFee,
            grade: () async => gradeNames == null
                ? null
                : GradeSnapshot(names: gradeNames!, scores: gradeScores),
            rank: () async => rank,
            tice: () async => tice,
            volunteer: () async => volunteerHours,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  AlertsDesktopRuntime runtimeOf(ProviderContainer c) {
    final runtime = c.read(alertsRuntimeProvider);
    expect(runtime, isA<AlertsDesktopRuntime>());
    return runtime as AlertsDesktopRuntime;
  }

  List<MethodCall> notifyCalls() =>
      toastCalls.where((c) => c.method == 'notify').toList();

  test('平台分流：Windows 宿主拿到桌面实现，且如实说「只在 App 运行期间检查」', () {
    final c = container(const AlertPrefs());
    final runtime = runtimeOf(c);
    expect(runtime.runsInBackground, isFalse);
  });

  test('托盘常显（2026-11-07）：开关只决定定时器，不增删托盘图标', () async {
    final c = container(const AlertPrefs());
    final runtime = runtimeOf(c);

    // ① 全关 → 不许碰托盘通道一下（图标常显，没有「摘图标」这回事）。
    // ⚠ 这条同时守着一个老坑：老实现的 release 会去发 `configure(enabled: false)`，
    // 那趟 `invokeMethod(...).timeout(5s)` 的定时器在 widget 测试的假异步区里永远
    // 不会到期 → 收尾被判 `A Timer is still pending`（2026-10-16 实测栈从
    // `_HomeWidgetSyncScopeState._syncAlerts` 一路走到 `release`）。
    expect(await runtime.configure(const AlertPrefs()), isFalse);
    expect(
      toastCalls,
      isEmpty,
      reason: '开关不该再动托盘图标：图标是常显的，气泡才依附于它',
    );

    // ② 打开一个 → 运行期就绪，但依然不碰托盘。
    expect(
      await runtime.configure(const AlertPrefs(electricityEnabled: true)),
      isTrue,
    );
    expect(toastCalls, isEmpty);

    // ③ 回落到全关 → 停定时器，同样不碰托盘。
    expect(await runtime.configure(const AlertPrefs()), isFalse);
    expect(toastCalls, isEmpty);
    await runtime.stop();
  });

  test('★ 成绩：首轮只播种（一条都不推），第二轮新增才推', () async {
    final c = container(const AlertPrefs(gradeEnabled: true));
    final runtime = runtimeOf(c);
    gradeNames = ['高等数学', '线性代数'];

    await runtime.tick(force: true);
    expect(notifyCalls(), isEmpty, reason: '一装 App 就把历史几十门成绩推一遍最糟');
    var state = await runtime.readState();
    expect(state.gradeSeeded, isTrue);
    expect(state.gradeNames, ['高等数学', '线性代数']);
    expect(state.gradeStatus, contains('首次检查只记账'));

    gradeNames = ['高等数学', '线性代数', '大学物理'];
    await runtime.tick(force: true);
    final calls = notifyCalls();
    expect(calls, hasLength(1));
    expect(calls.single.arguments['title'], '成绩更新');
    expect(calls.single.arguments['body'], '大学物理 出成绩了');

    // 同一门再来一遍：账本已经记下了，不该重复打扰
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(1));

    // 撤回一门：推一条，且与「新增」那条同一个 id 来源（同一门课原地更新）
    gradeNames = ['高等数学', '大学物理']; // → 线性代数被撤回
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(2));
    expect(notifyCalls().last.arguments['body'], '线性代数 成绩已撤回');
    state = await runtime.readState();
    expect(state.gradeNames, ['高等数学', '大学物理']);
    expect(state.gradeStatus, contains('撤回 1 门'));
  });

  test('取数过程中切号：不投递旧账号预警，不回写账本', () async {
    const owner = '2202500001';
    var active = owner;
    final started = Completer<String>();
    final response = Completer<GradeSnapshot>();
    const store = AlertStateStore();
    final before = AlertState(
      account: owner, gradeSeeded: true, gradeNames: const ['示例课程'],
    );
    await store.write(before);
    final runtime = AlertsDesktopRuntime(
      readAccount: () => active,
      readPrefs: () => const AlertPrefs(gradeEnabled: true),
      readersFor: (account, _) => AlertCheckReaders(grade: () {
        started.complete(account);
        return response.future;
      }),
      store: store,
    );

    final check = runtime.checkWithReceipt(force: true);
    expect(await started.future, owner);
    final overlapping = await runtime.checkWithReceipt(force: true);
    expect(overlapping.status, DesktopAlertCheckStatus.busy);
    active = '2202500002';
    response.complete(const GradeSnapshot(
      names: ['示例课程', '新增课程'], scores: {},
    ));

    final interrupted = await check;
    expect(interrupted.status, DesktopAlertCheckStatus.accountChanged);
    expect(interrupted.ledgerRecorded, isFalse);
    expect(interrupted.acceptedCount, 0);
    expect(notifyCalls(), isEmpty);
    expect((await store.read()).toJson(), before.toJson());
  });

  test('检查回执区分候选、尝试、系统接受与写账', () async {
    final runtime = runtimeOf(container(const AlertPrefs(gradeEnabled: true)));
    gradeNames = ['示例课程'];
    final seed = await runtime.checkWithReceipt(force: true);
    expect(seed.status, DesktopAlertCheckStatus.checked);
    expect(seed.candidateCount, 0);
    expect(seed.attemptedCount, 0);
    expect(seed.acceptedCount, 0);
    expect(seed.ledgerRecorded, isTrue);

    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopTrayBridge.channel, (call) async {
          expect(call.method, 'notify');
          return ++calls == 1;
        });
    gradeNames = ['示例课程', '新增课程甲', '新增课程乙'];
    final checked = await runtime.checkWithReceipt(force: true);
    expect(checked.status, DesktopAlertCheckStatus.checked);
    expect(checked.candidateCount, 2);
    expect(checked.attemptedCount, 2);
    expect(checked.acceptedCount, 1);
    expect(checked.ledgerRecorded, isTrue);
    expect((await runtime.readState()).gradeNames, gradeNames);
    expect((await runtime.readState()).lastResult, contains('系统接受 1 条'));
    expect((await runtime.checkWithReceipt(force: true)).candidateCount, 0);
    expect(calls, 2);
  });

  test('★ 电费：跌破阈值推一条，继续跌不重复推，回升后能再推', () async {
    final c = container(
      const AlertPrefs(electricityEnabled: true, electricityThreshold: 20),
    );
    final runtime = runtimeOf(c);

    electricity = const ElectricityReading(balance: 25);
    await runtime.tick(force: true);
    expect(notifyCalls(), isEmpty);

    electricity = const ElectricityReading(balance: 12.5);
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(1));
    expect(notifyCalls().single.arguments['title'], '宿舍电费预警');
    expect(notifyCalls().single.arguments['body'], contains('12.5'));
    expect(notifyCalls().single.arguments['body'], contains('数据不足'));

    electricity = const ElectricityReading(balance: 11);
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(1), reason: '继续下跌不重复推');

    // 充值回升（> 阈值 + 滞回带）→ 解除标记；再跌破 → 能再推一条
    electricity = const ElectricityReading(balance: 40);
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(1));
    electricity = const ElectricityReading(balance: 13);
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(2));
  });

  test('★ 网费：距计费周期截止 ≤ N 天推一条，同一天不重复推', () async {
    final c = container(const AlertPrefs(netFeeEnabled: true, netFeeDays: 7));
    final runtime = runtimeOf(c);

    final now = DateTime.now();
    netFee = NetFeeReading(
      startAt: DateTime(now.year, now.month, now.day).subtract(
        const Duration(days: 25),
      ),
      expireAt: DateTime(now.year, now.month, now.day).add(
        const Duration(days: 3),
      ),
    );
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(1));
    final body = notifyCalls().single.arguments['body'] as String;
    expect(body, contains('还剩 3 天'));
    expect(body, contains('计费周期'));

    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(1), reason: '同一个到期日只推一次');
  });

  test('取数失败（返回 null）→ 如实记账，绝不假装「没问题」', () async {
    final c = container(
      const AlertPrefs(
        electricityEnabled: true,
        netFeeEnabled: true,
        gradeEnabled: true,
      ),
    );
    final runtime = runtimeOf(c);
    // 三个取数口都返回 null = 网络失败 / 欠配置
    await runtime.tick(force: true);
    expect(notifyCalls(), isEmpty);
    final state = await runtime.readState();
    expect(state.electricityStatus, contains('没取到电费'));
    expect(state.netFeeStatus, contains('取不到'));
    expect(state.gradeStatus, contains('没取到'));
    expect(state.gradeSeeded, isFalse, reason: '没取到就不该播种');
  });

  test('★ 换账号 → 账本重置，不会继承上一个账号的「已播种」标记', () async {
    // 先让账号 A 播种
    final cA = container(const AlertPrefs(gradeEnabled: true));
    final runtimeA = runtimeOf(cA);
    gradeNames = ['A 的课程'];
    await runtimeA.tick(force: true);
    expect((await runtimeA.readState()).gradeSeeded, isTrue);

    // 换成账号 B（读的是同一份 Hive 账本）
    final cB = ProviderContainer(
      overrides: [
        currentAccountProvider.overrideWith((ref) => '2202500002'),
        alertPrefsStoreProvider.overrideWith(
          (ref) => AlertPrefsStore(
            initial: const AlertPrefs(gradeEnabled: true),
          ),
        ),
        desktopAlertReadersProvider.overrideWithValue(
          (_, _) => AlertCheckReaders(
            grade: () async => const GradeSnapshot(
              names: ['B 的课程一', 'B 的课程二'],
              scores: {'B 的课程一': '80', 'B 的课程二': '90'},
            ),
          ),
        ),
      ],
    );
    addTearDown(cB.dispose);
    final runtimeB = runtimeOf(cB);
    await runtimeB.tick(force: true);
    expect(
      notifyCalls(),
      isEmpty,
      reason: '新账号第一次检查是「播种」，不是把它的历史成绩推出来',
    );
    final state = await runtimeB.readState();
    expect(state.account, '2202500002');
    expect(state.gradeNames, ['B 的课程一', 'B 的课程二']);
  });

  test('防抖：非 force 且在周期内 → 一趟都不跑', () async {
    final c = container(const AlertPrefs(electricityEnabled: true));
    final runtime = runtimeOf(c);
    electricity = const ElectricityReading(balance: 1);
    await runtime.tick(force: true);
    expect(notifyCalls(), hasLength(1));
    // 账本已经带着 lastCheckAt = 刚刚 → 不带 force 的这一趟必须直接跳过
    await Hive.box<String>(alertsPrefsBoxName).put(
      alertsStateKey,
      encodeAlertState(await runtime.readState()),
    );
    expect(await runtime.tick(), 0);
    expect(notifyCalls(), hasLength(1));
  });

  test('发送测试通知：弹一条、不改账本', () async {
    final c = container(const AlertPrefs());
    final runtime = runtimeOf(c);
    expect(await runtime.presentTest(), isTrue);
    expect(notifyCalls(), hasLength(1));
    expect(notifyCalls().single.arguments['title'], contains('测试'));
    expect((await runtime.readState()).lastCheckAt, isNull);
  });

  test('账本落 Hive（桌面那份），读回来能复原', () async {
    const store = AlertStateStore();
    final state = AlertState(
      account: '2202500001',
      gradeNames: const ['高等数学'],
      gradeSeeded: true,
      netFeeAlertedFor: '2027-02-27',
      electricityAlerted: true,
    );
    await store.write(state);
    final back = await store.read();
    expect(back.account, '2202500001');
    expect(back.gradeNames, ['高等数学']);
    expect(back.gradeSeeded, isTrue);
    expect(back.netFeeAlertedFor, '2027-02-27');
    expect(back.electricityAlerted, isTrue);
  });
}
