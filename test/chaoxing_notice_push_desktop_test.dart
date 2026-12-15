/// 桌面端（Windows）那条学习通推送链路的守卫。
///
/// 与 `chaoxing_notice_push_test.dart`（纯领域 + Android 原生契约）互补：
/// 这里跑的是**真实运行期实现** —— `ChaoxingNoticePushDesktopRuntime` 的
/// 定时轮询主体 + 托盘通知桥（用一个假的 MethodChannel 接住原生调用）。
///
/// ⚠ 测试宿主是 Windows，所以 `Platform.isWindows` 为真、`Platform.isAndroid` 为假：
/// 这正好把「按平台分流」这条分支也测到了（Android 那份在真机上验）。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_prefs.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_runtime.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_state_store.dart';
import 'package:smarter_jxufe/core/desktop/tray_bridge.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_notice_push_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

ChaoxingNotice _notice(String id, String title) => ChaoxingNotice(
  id: id,
  title: title,
  content: '正文',
  sender: '教师甲',
  sentAt: DateTime(2026, 10, 11, 9),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late List<MethodCall> toastCalls;
  late List<ChaoxingNotice> notices;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('chaoxing_push_desktop');
    Hive.init(tempDir.path);
    await Hive.openBox<String>(chaoxingPrefsBoxName);
  });

  tearDownAll(() async {
    await Hive.close();
  });

  setUp(() async {
    toastCalls = <MethodCall>[];
    notices = <ChaoxingNotice>[];
    // ⚠ 账本落在同一个 Hive box 里：**每个用例都要从空账本开始**，否则上一个用例
    // 播下的种会让「首轮只播种」这类断言直接失真（实测踩过）。
    await Hive.box<String>(chaoxingPrefsBoxName).clear();
    // 截住托盘通道：桌面上「有没有真的弹出去」在这里看得见。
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

  ProviderContainer container({ChaoxingNoticeFetcher? fetch}) => ProviderContainer(
    overrides: [
      currentAccountProvider.overrideWith((ref) => '2202500001'),
      chaoxingNoticePushPrefsStoreProvider.overrideWith(
        (ref) => ChaoxingNoticePushPrefsStore(
          initial: const ChaoxingNoticePushConfig(enabled: true),
        ),
      ),
      chaoxingNoticeFetcherProvider.overrideWithValue(fetch ?? () async => notices),
    ],
  );

  List<MethodCall> notifyCalls() =>
      toastCalls.where((c) => c.method == 'notify').toList();

  test('平台分流：Windows 宿主拿到的不是「系统后台任务」那份实现', () {
    final c = container();
    addTearDown(c.dispose);
    final runtime = c.read(chaoxingNoticePushRuntimeProvider);
    expect(runtime, isA<ChaoxingNoticePushDesktopRuntime>());
    expect(
      runtime.runsInBackground,
      isFalse,
      reason: '桌面端没有系统排程：靠 App 运行期间的定时器，界面文案据此如实说',
    );
  });

  test('★ 首轮只播种：第一次检查一条都不弹，但账本记下了', () async {
    notices = [_notice('n1', '通知一'), _notice('n2', '通知二')];
    final c = container();
    addTearDown(c.dispose);
    final runtime =
        c.read(chaoxingNoticePushRuntimeProvider) as ChaoxingNoticePushDesktopRuntime;

    final pushed = await runtime.tick(force: true);

    expect(pushed, 0);
    expect(notifyCalls(), isEmpty, reason: '一开开关就弹一屏历史通知是最糟的体验');
    final state = await runtime.readState();
    expect(state.seeded, isTrue);
    expect(state.seenIds, containsAll(<String>['n1', 'n2']));
    expect(state.lastResult, contains('首次检查只记账'));
  });

  test('设置页切换账号不会显示前一个账号的桌面推送结果', () async {
    notices = [_notice('n1', '通知一')];
    final c = container();
    addTearDown(c.dispose);
    final runtime = c.read(chaoxingNoticePushRuntimeProvider);
    await runtime.checkNow();
    final statuses = c.listen(chaoxingNoticePushStateProvider, (_, next) {});
    addTearDown(statuses.close);
    expect((await c.read(chaoxingNoticePushStateProvider.future)).lastResult,
        contains('首次检查只记账'));

    c.read(currentAccountProvider.notifier).state = '2202500002';
    final other = await c.read(chaoxingNoticePushStateProvider.future);
    expect(other.lastCheckAt, isNull);
    expect(other.lastResult, isEmpty);
    expect((await runtime.readState()).seeded, isTrue);
    expect(notifyCalls(), isEmpty);
  });

  test('设置页能读手动检查记录，但记录不代替桌面首轮轮询', () async {
    final c = container();
    addTearDown(c.dispose);
    const store = ChaoxingNoticePushStateStore();
    await store.recordCheck('2202500001',
      checkedAt: DateTime.now().subtract(const Duration(seconds: 1)),
      newCount: 0,
      text: '手动检查，未发送系统通知',
    );
    final statuses = c.listen(chaoxingNoticePushStateProvider, (_, next) {});
    addTearDown(statuses.close);
    final before = await c.read(chaoxingNoticePushStateProvider.future);
    expect(before.lastResult, '手动检查，未发送系统通知');
    expect(before.seeded, isFalse);

    notices = [_notice('n1', '历史通知')];
    final runtime = c.read(chaoxingNoticePushRuntimeProvider)
        as ChaoxingNoticePushDesktopRuntime;
    await runtime.tick();
    expect(notifyCalls(), isEmpty);
    final after = await runtime.readState(account: '2202500001');
    expect(after.seeded, isTrue);
    expect(after.seenIds, ['n1']);
    expect(after.lastResult, contains('首次检查只记账'));
  });

  test('★ 第二轮只弹账本里没有的那条，且同一批不会再弹第二次', () async {
    notices = [_notice('n1', '通知一')];
    final c = container();
    addTearDown(c.dispose);
    final runtime =
        c.read(chaoxingNoticePushRuntimeProvider) as ChaoxingNoticePushDesktopRuntime;
    await runtime.tick(force: true); // 播种
    expect(notifyCalls(), isEmpty);

    notices = [_notice('n2', '新通知'), _notice('n1', '通知一')];
    final pushed = await runtime.tick(force: true);

    expect(pushed, 1);
    final calls = notifyCalls();
    expect(calls, hasLength(1));
    expect((calls.single.arguments as Map)['title'], '新通知');
    expect(
      (calls.single.arguments as Map)['body'],
      contains('教师甲'),
      reason: '正文 = 发件人 · 时间 + 摘要',
    );
    expect(
      (calls.single.arguments as Map)['route'],
      'chaoxing',
      reason: '点气泡才跳页：学习通那条通知要带着路由走',
    );

    // 同一批再来一次：账本已经记下了，不该重复打扰。
    expect(await runtime.tick(force: true), 0);
    expect(notifyCalls(), hasLength(1));
  });

  test('一次攒下太多条时并成一条汇总（超过单发上限的部分）', () async {
    notices = [_notice('n1', '种子')];
    final c = container();
    addTearDown(c.dispose);
    final runtime =
        c.read(chaoxingNoticePushRuntimeProvider) as ChaoxingNoticePushDesktopRuntime;
    await runtime.tick(force: true);

    notices = [for (var i = 0; i < 9; i++) _notice('n9$i', '通知$i')];
    final pushed = await runtime.tick(force: true);

    expect(pushed, 9);
    expect(
      notifyCalls(),
      hasLength(chaoxingNoticePushMaxPerRun + 1),
      reason: '单发最多 $chaoxingNoticePushMaxPerRun 条 + 1 条汇总',
    );
    expect(
      (notifyCalls().last.arguments as Map)['title'],
      contains('还有'),
    );
  });

  test('取数失败不沿用上次新通知数，恢复后仍按原账本去重', () async {
    var failed = false;
    final c = container(fetch: () async => failed ? null : notices);
    addTearDown(c.dispose);
    final runtime = c.read(chaoxingNoticePushRuntimeProvider)
        as ChaoxingNoticePushDesktopRuntime;
    notices = [_notice('first', '历史')];
    await runtime.tick(force: true);
    notices.insert(0, _notice('second', '新通知'));
    expect(await runtime.tick(force: true), 1);
    final success = await runtime.readState();
    expect(success.lastNewCount, 1);

    failed = true;
    expect((await runtime.checkAndSend()).status.name, 'fetchFailed');
    final failure = await runtime.readState();
    expect(failure.lastNewCount, isNull);
    expect(failure.seenIds, success.seenIds);
    expect(failure.seeded, isTrue);

    failed = false;
    expect(await runtime.tick(force: true), 0);
    expect((await runtime.readState()).lastNewCount, 0);
    expect(notifyCalls(), hasLength(1));
  });

  test('取数失败（返回 null）时如实记账，不把「没取到」当成「没有新通知」', () async {
    // 假取数口返回 null = 风控 / 会话失效 / 网络失败（真实实现里就是这一档）。
    final failing = ProviderContainer(
      overrides: [
        currentAccountProvider.overrideWith((ref) => '2202500001'),
        chaoxingNoticePushPrefsStoreProvider.overrideWith(
          (ref) => ChaoxingNoticePushPrefsStore(
            initial: const ChaoxingNoticePushConfig(enabled: true),
          ),
        ),
        chaoxingNoticeFetcherProvider.overrideWithValue(() async => null),
      ],
    );
    addTearDown(failing.dispose);
    final runtime =
        failing.read(chaoxingNoticePushRuntimeProvider)
            as ChaoxingNoticePushDesktopRuntime;

    expect(await runtime.tick(force: true), 0);
    expect(notifyCalls(), isEmpty);
    final state = await runtime.readState();
    expect(state.lastResult, contains('没取到'));
    expect(state.seeded, isFalse, reason: '没取到就不该播种（否则新通知会被静默吞掉）');
  });

  test('正式检查区分忙碌、无账号、首轮、候选和系统接受', () async {
    final entered = Completer<void>();
    final fetched = Completer<List<ChaoxingNotice>?>();
    final c = container(fetch: () {
      if (fetched.isCompleted) return Future.value(notices);
      entered.complete();
      return fetched.future;
    });
    addTearDown(c.dispose);
    final runtime = c.read(chaoxingNoticePushRuntimeProvider)
        as ChaoxingNoticePushDesktopRuntime;
    final first = runtime.checkAndSend();
    await entered.future;
    expect((await runtime.checkAndSend()).status.name, 'busy');
    fetched.complete([_notice('n1', '历史通知')]);
    expect((await first).toJson(), {
      'checkStatus': 'seeded', 'candidateCount': 0, 'attemptedCount': 0,
      'acceptedCount': 0, 'ledgerRecorded': true,
    });

    notices = [_notice('n2', '新通知甲'), _notice('n3', '新通知乙')];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopTrayBridge.channel, (call) async {
          toastCalls.add(call);
          return toastCalls.length == 1;
        });
    expect((await runtime.checkAndSend()).toJson(), {
      'checkStatus': 'checked', 'candidateCount': 2, 'attemptedCount': 2,
      'acceptedCount': 1, 'ledgerRecorded': true,
    });
    expect((await runtime.checkAndSend()).attemptedCount, 0);
    c.read(currentAccountProvider.notifier).state = '';
    expect((await runtime.checkAndSend()).status.name, 'noAccount');
  });

  test('等待取数时切账号再切回，丢弃旧检查，不写账、不发通知', () async {
    final entered = Completer<void>();
    final fetched = Completer<List<ChaoxingNotice>?>();
    final c = container(fetch: () {
      entered.complete();
      return fetched.future;
    });
    addTearDown(c.dispose);
    final runtime = c.read(chaoxingNoticePushRuntimeProvider)
        as ChaoxingNoticePushDesktopRuntime;
    final checking = runtime.checkAndSend();
    await entered.future;
    final account = c.read(currentAccountProvider.notifier);
    account.state = '2202500002';
    account.state = '2202500001';
    fetched.complete([_notice('n1', '旧账号通知')]);
    final receipt = await checking;
    expect(receipt.status.name, 'accountChanged');
    expect(receipt.ledgerRecorded, isFalse);
    expect(notifyCalls(), isEmpty);
    expect((await runtime.readState()).seeded, isFalse);
  });

  test('等待系统接受时切账号，终止后续投递并保留已尝试数', () async {
    final c = container();
    addTearDown(c.dispose);
    final runtime = c.read(chaoxingNoticePushRuntimeProvider)
        as ChaoxingNoticePushDesktopRuntime;
    notices = [_notice('n1', '种子')];
    await runtime.checkAndSend();
    notices = [_notice('n2', '新通知甲'), _notice('n3', '新通知乙')];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DesktopTrayBridge.channel, (call) async {
          toastCalls.add(call);
          c.read(currentAccountProvider.notifier).state = '2202500002';
          return true;
        });
    expect((await runtime.checkAndSend()).toJson(), {
      'checkStatus': 'accountChanged', 'candidateCount': 2, 'attemptedCount': 1,
      'acceptedCount': 1, 'ledgerRecorded': false,
    });
    expect(notifyCalls(), hasLength(1));
    expect((await runtime.readState()).seenIds, ['n1']);
  });

  test('发送测试通知：弹一条、不改账本', () async {
    final c = container();
    addTearDown(c.dispose);
    final runtime = c.read(chaoxingNoticePushRuntimeProvider);

    expect(await runtime.presentTest(), isTrue);
    expect(notifyCalls(), hasLength(1));
    expect((notifyCalls().single.arguments as Map)['title'], contains('测试'));
    expect((await runtime.readState()).lastCheckAt, isNull);
  });
}
