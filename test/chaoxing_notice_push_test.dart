/// 学习通**消息推送**（后台轮询 → 系统通知）的守卫。
///
/// 用户 2026-10-11：「我希望接收学习通的消息推送」→ 拍板：
/// 落点 = 手机系统通知、范围 = 全部通知、频率 = 每 15 分钟。
///
/// 本文件覆盖三层：
/// ① 纯领域（偏好夹紧 / 账本容错 / 防抖闸门 / 新通知挑选与排序 / 文案 / 通知 id）；
/// ② 源码守卫（后台入口点必须在 root library、原生常量与 Dart 必须逐字一致）；
/// ③ 关键口径的**回归理由**（首轮不补推历史、风控与登录失效各自冷却）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

String _read(String path) => File(path).readAsStringSync();

const String _ktDir =
    'android/app/src/main/kotlin/com/example/smarter_jxufe/notice';

ChaoxingNotice _notice(
  String id,
  String title, {
  String sender = '教师甲',
  String content = '正文内容',
  DateTime? at,
}) => ChaoxingNotice(
  id: id,
  title: title,
  content: content,
  sender: sender,
  sentAt: at ?? DateTime(2026, 10, 11, 9),
);

void main() {
  group('偏好：默认关、间隔夹紧、JSON 容错', () {
    test('默认 = 关闭 + 15 分钟（后台轮询必须用户明确开启）', () {
      const config = ChaoxingNoticePushConfig();
      expect(config.enabled, isFalse);
      expect(config.intervalMinutes, 15);
      expect(config.safeIntervalMinutes, 15);
      expect(chaoxingNoticePushDefaultInterval, 15);
      expect(chaoxingNoticePushIntervals.first, 15, reason: 'JobScheduler 周期下限就是 15');
    });

    test('非法间隔一律夹回默认档（脏存档不许把周期拖成 3 分钟）', () {
      expect(
        const ChaoxingNoticePushConfig(intervalMinutes: 3).safeIntervalMinutes,
        15,
      );
      expect(
        const ChaoxingNoticePushConfig(intervalMinutes: 0).safeIntervalMinutes,
        15,
      );
      expect(
        const ChaoxingNoticePushConfig(intervalMinutes: 360).safeIntervalMinutes,
        15,
      );
      expect(
        const ChaoxingNoticePushConfig(intervalMinutes: 60).safeIntervalMinutes,
        60,
      );
    });

    test('JSON 往返 + 脏字段容错', () {
      const config = ChaoxingNoticePushConfig(enabled: true, intervalMinutes: 30);
      final back = ChaoxingNoticePushConfig.fromJson(config.toJson());
      expect(back, config);
      expect(
        ChaoxingNoticePushConfig.fromJson(const {'enabled': 'yes'}),
        const ChaoxingNoticePushConfig(),
        reason: '字符串 "yes" 不算 true；缺字段回落默认',
      );
      expect(
        ChaoxingNoticePushConfig.fromJson(const {'intervalMinutes': 7}).safeIntervalMinutes,
        15,
      );
    });

    test('copyWith 只改点名的那一项', () {
      const config = ChaoxingNoticePushConfig(enabled: true, intervalMinutes: 30);
      expect(config.copyWith(enabled: false).intervalMinutes, 30);
      expect(config.copyWith(intervalMinutes: 60).enabled, isTrue);
    });
  });

  group('运行状态：账本有界、容错、冷却各自独立', () {
    test('JSON 往返', () {
      final state = ChaoxingNoticePushState(
        seenIds: const ['a', 'b'],
        seeded: true,
        lastCheckAt: DateTime(2026, 10, 11, 12, 5),
        lastNewCount: 2,
        lastResult: '抓到 2 条新通知',
        challengeUntil: DateTime(2026, 10, 11, 14),
      );
      final back = ChaoxingNoticePushState.fromJson(state.toJson());
      expect(back.seenIds, ['a', 'b']);
      expect(back.seeded, isTrue);
      expect(back.lastCheckAt, DateTime(2026, 10, 11, 12, 5));
      expect(back.lastNewCount, 2);
      expect(back.lastResult, '抓到 2 条新通知');
      expect(back.challengeUntil, DateTime(2026, 10, 11, 14));
    });

    test('脏字段各自回落，不互相牵连', () {
      final back = ChaoxingNoticePushState.fromJson(const {
        'seenIds': ['a', null, '', 'b'],
        'seeded': 'true',
        'lastCheckAt': 12345,
        'lastNewCount': 'x',
        'lastResult': null,
      });
      expect(back.seenIds, ['a', 'b'], reason: 'null / 空串键直接丢弃');
      expect(back.seeded, isFalse, reason: '字符串 "true" 不算 true');
      expect(back.lastCheckAt, isNull, reason: '非 ISO 串解析不出来 → null，不抛');
      expect(back.lastNewCount, 0);
      expect(back.lastResult, '');
    });

    test('账本读回来也截断到上限（别让旧版本存下的巨型账本继续长）', () {
      final huge = {
        'seenIds': [for (var i = 0; i < chaoxingNoticePushSeenMax + 50; i++) 'k$i'],
      };
      expect(
        ChaoxingNoticePushState.fromJson(huge).seenIds.length,
        chaoxingNoticePushSeenMax,
      );
    });

    test('copyWith 的 clear 开关能把冷却清掉（成功一趟必须解锁）', () {
      final state = ChaoxingNoticePushState(
        challengeUntil: DateTime(2026, 10, 11, 14),
        sessionBlockedUntil: DateTime(2026, 10, 11, 18),
      );
      final cleared = state.copyWith(
        clearChallenge: true,
        clearSessionBlock: true,
      );
      expect(cleared.challengeUntil, isNull);
      expect(cleared.sessionBlockedUntil, isNull);
      expect(state.challengeUntil, isNotNull, reason: '原对象不被改动');
    });

    test('★ 换账号 → 账本整份重置（否则新账号的历史通知会被一次性推出来）', () {
      final old = ChaoxingNoticePushState(
        account: '2202500001',
        seenIds: const ['a', 'b'],
        seeded: true,
        lastCheckAt: DateTime(2026, 10, 11, 12),
        lastResult: '抓到 2 条新通知',
      );
      final same = chaoxingNoticePushStateForAccount(old, '2202500001');
      expect(identical(same, old), isTrue, reason: '同账号要原样返回，不能白清账本');

      final reset = chaoxingNoticePushStateForAccount(old, '2202500002');
      expect(reset.account, '2202500002');
      expect(reset.seenIds, isEmpty);
      expect(reset.seeded, isFalse);
      expect(reset.lastCheckAt, isNull);
      expect(reset.lastResult, '');
    });

    test('账号字段 JSON 往返（首尾空白要容忍）', () {
      final back = ChaoxingNoticePushState.fromJson(const {
        'account': '  2202500001 ',
      });
      expect(back.account, '2202500001');
    });
  });

  group('★ 防抖与冷却：什么时候一个请求都不发', () {
    final now = DateTime(2026, 10, 11, 12, 0);
    const interval = Duration(minutes: 15);

    test('没有历史 → 立刻可跑', () {
      expect(
        chaoxingNoticePollDue(
          state: const ChaoxingNoticePushState(),
          now: now,
          interval: interval,
        ),
        isTrue,
      );
    });

    test('距上次不足间隔的 80% → 跳过（JobScheduler 重试 / 手动触发会挨得很近）', () {
      expect(
        chaoxingNoticePollDue(
          state: ChaoxingNoticePushState(
            lastCheckAt: now.subtract(const Duration(minutes: 11)),
          ),
          now: now,
          interval: interval,
        ),
        isFalse,
      );
      expect(
        chaoxingNoticePollDue(
          state: ChaoxingNoticePushState(
            lastCheckAt: now.subtract(const Duration(minutes: 13)),
          ),
          now: now,
          interval: interval,
        ),
        isTrue,
      );
    });

    test('风控冷却中 → 跳过（换票没用，只能等）', () {
      expect(
        chaoxingNoticePollDue(
          state: ChaoxingNoticePushState(
            challengeUntil: now.add(const Duration(minutes: 30)),
          ),
          now: now,
          interval: interval,
        ),
        isFalse,
      );
      expect(
        chaoxingNoticePollDue(
          state: ChaoxingNoticePushState(
            challengeUntil: now.subtract(const Duration(minutes: 1)),
            lastCheckAt: now.subtract(const Duration(hours: 3)),
          ),
          now: now,
          interval: interval,
        ),
        isTrue,
        reason: '冷却过期后自动恢复，不需要用户干预',
      );
    });

    test('登录态失效冷却中 → 跳过（TGC 过期只有用户回 App 登录能解）', () {
      expect(
        chaoxingNoticePollDue(
          state: ChaoxingNoticePushState(
            sessionBlockedUntil: now.add(const Duration(hours: 2)),
          ),
          now: now,
          interval: interval,
        ),
        isFalse,
      );
    });
  });

  group('★ 挑新通知：首轮只播种、顺序、上限', () {
    test('首轮（seeded=false）**一条都不推**，但账本照记', () {
      final plan = chaoxingNoticePushPlan(
        notices: [_notice('n1', '通知一'), _notice('n2', '通知二')],
        state: const ChaoxingNoticePushState(),
      );
      expect(plan.fresh, isEmpty, reason: '一开开关就收到 20 条历史通知是最糟的体验');
      expect(plan.overflow, 0);
      expect(plan.seeded, isTrue);
      expect(plan.seenIds, ['n1', 'n2']);
    });

    test('第二趟只推账本里没有的', () {
      final plan = chaoxingNoticePushPlan(
        notices: [_notice('n3', '新的'), _notice('n1', '旧的')],
        state: const ChaoxingNoticePushState(seenIds: ['n1', 'n0'], seeded: true),
      );
      expect(plan.fresh.map((n) => n.id), ['n3']);
      expect(plan.seenIds, ['n3', 'n1', 'n0'], reason: '新键在前、旧键保留');
    });

    test('缺 id 的条目直接丢弃（没有稳定键就无法去重，推一次就会每次重推）', () {
      final plan = chaoxingNoticePushPlan(
        notices: [_notice('', '没有 id'), _notice('n1', '有 id')],
        state: const ChaoxingNoticePushState(seenIds: ['x'], seeded: true),
      );
      expect(plan.fresh.map((n) => n.id), ['n1']);
      expect(plan.seenIds.contains(''), isFalse);
    });

    test('按时间**从旧到新**发（通知栏新的在上，倒序发最新的一条才在最上面）', () {
      final plan = chaoxingNoticePushPlan(
        notices: [
          _notice('c', '第三', at: DateTime(2026, 10, 11, 12)),
          _notice('a', '第一', at: DateTime(2026, 10, 11, 10)),
          _notice('b', '第二', at: DateTime(2026, 10, 11, 11)),
        ],
        state: const ChaoxingNoticePushState(seeded: true),
      );
      expect(plan.fresh.map((n) => n.id), ['a', 'b', 'c']);
    });

    test('时刻缺失的排在最后（不许因为 null 把顺序打乱）', () {
      // ⚠ `_notice` 的 `at` 有默认值，传 null 会拿到默认时刻 —— 缺时刻的条目要直接构造。
      const noTime = ChaoxingNotice(
        id: 'none',
        title: '无时刻',
        content: '',
        sender: '',
      );
      final plan = chaoxingNoticePushPlan(
        notices: [noTime, _notice('t', '有时刻', at: DateTime(2026, 10, 11, 10))],
        state: const ChaoxingNoticePushState(seeded: true),
      );
      expect(plan.fresh.map((n) => n.id), ['t', 'none']);
    });

    test('超过上限的部分记进 overflow（调用方并成一条汇总）', () {
      final plan = chaoxingNoticePushPlan(
        notices: [for (var i = 0; i < 9; i++) _notice('n$i', '通知$i')],
        state: const ChaoxingNoticePushState(seeded: true),
      );
      expect(plan.fresh.length, chaoxingNoticePushMaxPerRun);
      expect(plan.overflow, 9 - chaoxingNoticePushMaxPerRun);
      expect(
        plan.seenIds.length,
        9,
        reason: 'overflow 的那些也算「已推」—— 否则下一趟会把它们再推一遍',
      );
    });

    test('账本有界：攒够上限后旧键被挤出去，且不重复', () {
      var state = const ChaoxingNoticePushState(seeded: true);
      for (var round = 0; round < 15; round++) {
        final plan = chaoxingNoticePushPlan(
          notices: [for (var i = 0; i < 20; i++) _notice('r$round-$i', 'x')],
          state: state,
        );
        state = state.copyWith(seenIds: plan.seenIds, seeded: plan.seeded);
      }
      expect(state.seenIds.length, chaoxingNoticePushSeenMax);
      expect(
        state.seenIds.toSet().length,
        state.seenIds.length,
        reason: '账本里不许有重复键',
      );
    });

    test('max=0 → 全部进 overflow，一条都不单发', () {
      final plan = chaoxingNoticePushPlan(
        notices: [_notice('a', 'A'), _notice('b', 'B')],
        state: const ChaoxingNoticePushState(seeded: true),
        max: 0,
      );
      expect(plan.fresh, isEmpty);
      expect(plan.overflow, 2);
    });
  });

  group('通知文案', () {
    test('标题 = 通知标题；正文 = 发件人 · 时间 + 摘要', () {
      final text = chaoxingNoticePushText(
        _notice(
          'n1',
          '作业:《261学期 线性代数（工）》9月20日24:00前提交作业',
          sender: '学习通知',
          content: '各位同学：\r\n请在截止时间前提交。',
          at: DateTime(2026, 10, 11, 20, 18),
        ),
        now: DateTime(2026, 10, 11, 21, 0),
      );
      expect(text.title, contains('线性代数'));
      expect(text.body, contains('学习通知'));
      expect(text.body, contains('今天 20:18'));
      expect(text.body, contains('请在截止时间前提交'));
      expect(
        text.body.contains('\r'),
        isFalse,
        reason: '正文要收拢空白，通知栏里不该出现裸 \\r',
      );
    });

    test('标题为空 → 回落「学习通通知」（不许弹出空标题）', () {
      final text = chaoxingNoticePushText(
        const ChaoxingNotice(id: 'n', title: '  ', content: '', sender: ''),
      );
      expect(text.title, '学习通通知');
    });

    test('无发件人无正文 → 正文留空串（不印一个孤零零的分隔点）', () {
      final text = chaoxingNoticePushText(
        const ChaoxingNotice(id: 'n', title: '标题', content: '', sender: ''),
      );
      expect(text.body, '');
    });

    test('汇总文案说清「还有几条」', () {
      final text = chaoxingNoticePushOverflowText(7);
      expect(text.title, contains('7'));
      expect(text.body, contains('打开 App'));
    });
  });

  group('通知 id', () {
    test('落在保留区间内且稳定（同键同 id，跨进程也不变）', () {
      final id = chaoxingNoticePushNotifyId(r'$CACG$d12d509b-1234');
      expect(id, greaterThanOrEqualTo(chaoxingNoticePushNotifyIdBase));
      expect(
        id,
        lessThan(chaoxingNoticePushNotifyIdBase + chaoxingNoticePushNotifyIdSpan),
      );
      expect(id, chaoxingNoticePushNotifyId(r'$CACG$d12d509b-1234'));
    });

    test('不同键基本不撞（1000 个键散到 4 万格：重复 < 2%）', () {
      // ⚠ 判据要按生日悖论算，别写成「几乎零碰撞」：n 个键落在 S 个格子里，
      // 期望重复数 ≈ n²/2S。1000 个键 / 4 万格 ≈ 12.5 → 唯一值约 988。
      // （这也是把区间从 1 万放宽到 4 万的原因：1 万格下实测只有 976 个唯一值。）
      final ids = {
        for (var i = 0; i < 1000; i++) chaoxingNoticePushNotifyId('notice-$i'),
      };
      expect(ids.length, greaterThan(980));
    });

    test('汇总 id 也在区间内、且不与单条区间起点重合', () {
      expect(
        chaoxingNoticePushOverflowNotifyId,
        greaterThanOrEqualTo(chaoxingNoticePushNotifyIdBase),
      );
      expect(
        chaoxingNoticePushOverflowNotifyId,
        lessThan(chaoxingNoticePushNotifyIdBase + chaoxingNoticePushNotifyIdSpan),
      );
    });
  });

  group('★ 源码守卫：入口点 / 跨语言常量', () {
    test('后台入口点定义在 root library（lib/main.dart）—— 否则引擎解析不到', () {
      final main = _read('lib/main.dart');
      expect(
        main.contains('Future<void> chaoxingNoticePollMain()'),
        isTrue,
        reason:
            '命名入口点必须定义在 root library：DartEntrypoint 不指定 libraryUri 时 Flutter '
            '只在 lib/main.dart 里查找（§10.2 踩过：定义在子库 → '
            '"Could not resolve main entrypoint function." → 后台静默失效）',
      );
      expect(main.contains("@pragma('vm:entry-point')"), isTrue);
    });

    test('JobService 的入口点常量、引擎类型与 Dart 侧一致', () {
      final service = _read('$_ktDir/NoticePollJobService.kt');
      expect(service.contains('ENTRY_POINT = "chaoxingNoticePollMain"'), isTrue);
      expect(
        service.contains('FlutterEngineGroup'),
        isTrue,
        reason: 'Flutter 3.38 里 FlutterEngine(context) 单参会立刻跑默认入口 main → headless 必须用 createAndRunEngine',
      );
      expect(service.contains('DartExecutor.DartEntrypoint'), isTrue);
    });

    test('通道名 / job id / 通知通道 id 三处跨语言契约逐字一致', () {
      final bridge = _read('$_ktDir/NoticePushBridge.kt');
      final scheduler = _read('$_ktDir/NoticePollScheduler.kt');
      final dartBridge = _read(
        'lib/features/chaoxing/data/chaoxing_notice_push_bridge.dart',
      );
      expect(
        // ⚠ 本仓工作副本启用了 `core.autocrlf=true`（多数文件是 CRLF）→ 断言前先归一，
        // 否则「同一份源码在 LF 机器上绿、在 CRLF 机器上红」。
        dartBridge
            .replaceAll('\r\n', '\n')
            .contains("MethodChannel(\n    'smarter_jxufe/notice_poll',"),
        isTrue,
        reason: 'Dart 侧通道名是契约的一半',
      );
      expect(bridge.contains('CHANNEL = "smarter_jxufe/notice_poll"'), isTrue);
      expect(scheduler.contains('PERIODIC_JOB_ID = 8810'), isTrue);
      expect(
        scheduler.contains('ONE_SHOT_JOB_ID = 8811'),
        isTrue,
        reason: 'job id 不许与桌面小组件的 8802/8803 撞',
      );
      expect(
        bridge.contains('CHANNEL_ID = "chaoxing_notice"'),
        isTrue,
        reason: '通知通道 id 变了用户的通知设置会重置',
      );
    });

    test('原生侧声明了周期下限 15 分钟，且周期吃用户的频率选择', () {
      final scheduler = _read('$_ktDir/NoticePollScheduler.kt');
      expect(
        scheduler.contains('MIN_PERIOD_MINUTES = 15'),
        isTrue,
        reason: 'JobScheduler 的 setPeriodic 不接受小于 15 分钟的值',
      );
      expect(
        scheduler.contains('ensurePeriodic(context: Context, intervalMinutes: Int)'),
        isTrue,
        reason: '周期写死 15 分钟会让 30/60 分钟档每 15 分钟白醒一次',
      );
      expect(scheduler.contains('.setPeriodic(periodMs)'), isTrue);
    });

    test('桌面端的投递桥与原生实现逐字对齐（通道名 + 方法名）', () {
      final dartToast = _read(
        'lib/features/chaoxing/data/chaoxing_notice_toast_bridge.dart',
      );
      final cpp = _read('windows/runner/notice_toast.cpp');
      expect(dartToast.contains("'smarter_jxufe/notice_toast'"), isTrue);
      expect(cpp.contains('kChannelName[] = "smarter_jxufe/notice_toast"'), isTrue);
      for (final method in ['configure', 'notify']) {
        expect(dartToast.contains("'$method'"), isTrue);
        expect(cpp.contains('"$method"'), isTrue);
      }
      expect(
        cpp.contains('Shell_NotifyIconW'),
        isTrue,
        reason: '未打包的 Win32 应用只能用托盘气泡这条路（WinRT toast 要 AUMID + COM 激活器）',
      );
    });

    test('后台取数**只取通知**：不许在后台 isolate 里跑课程 / 作业 / 签到', () {
      final entry = _read(
        'lib/features/chaoxing/data/chaoxing_notice_poll_entry.dart',
      );
      expect(entry.contains('ChaoxingNoticeRemoteDataSource'), isTrue);
      for (final forbidden in [
        'ChaoxingMoocRemoteDataSource',
        'ChaoxingSignRemoteDataSource',
        'ChaoxingRepository',
      ]) {
        expect(
          entry.contains(forbidden),
          isFalse,
          reason: '$forbidden 一趟要几十个请求，后台每 15 分钟跑一次必然撞风控',
        );
      }
    });

    test('后台 isolate 不碰 Hive / Riverpod（与桌面小组件同一条纪律）', () {
      final entry = _read(
        'lib/features/chaoxing/data/chaoxing_notice_poll_entry.dart',
      );
      expect(entry.contains('hive'), isFalse);
      expect(entry.contains('riverpod'), isFalse);
    });
  });
}
