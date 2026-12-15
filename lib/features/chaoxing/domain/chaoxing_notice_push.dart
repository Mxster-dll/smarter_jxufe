/// 学习通**消息推送**的纯领域口径（后台轮询 → 系统通知）。
///
/// 用户 2026-10-11：「我希望接收学习通的消息推送」，随后拍板三件事：
/// ① 落点 = **手机系统通知**（Android 后台周期轮询 + 本地通知）；
/// ② 范围 = **全部通知**（课程通知 / 系统消息 / 作业提醒都推）；
/// ③ 频率 = **每 15 分钟**（Android `JobScheduler` 周期任务的下限）。
///
/// ⚠ 官方那条「推送接入」用不上：`auth.open.chaoxing.com` 的推送文档是**反方向**的
/// （第三方作为推送通道接收超星推送，要超星分配 token + 公网回调），个人项目拿不到
/// —— 调研全文见 `reverse_engineering/学习通接口.md` §11。所以这里只能**自建轮询**。
///
/// 本文件只有常量与纯函数（时钟可注入，测试推得动）；真正干活的在
/// `data/chaoxing_notice_poll_entry.dart`（后台 isolate）与
/// `data/chaoxing_notice_push_bridge.dart`（原生桥）。
library;

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';

/// 可选间隔（分钟）。**15 是 Android `JobScheduler.setPeriodic` 的下限**，
/// 再小会被系统抬到 15 —— 所以列里不放比 15 更小的档，免得界面说假话。
const List<int> chaoxingNoticePushIntervals = [15, 30, 60];

/// 默认间隔 = 用户选定的「最快」档（15 分钟）。
const int chaoxingNoticePushDefaultInterval = 15;

/// The platform-specific text used by the settings page's notification test.
///
/// Keep these literals in the domain so GUI, CLI, and native runtimes describe
/// the same action without making the CLI depend on Flutter presentation code.
const String chaoxingNoticePushTestTitle = '学习通推送测试';
const String chaoxingNoticePushAndroidTestBody = '看到这条说明系统通知这条路是通的。';
const String chaoxingNoticePushWindowsTestBody = '看到这条说明桌面通知这条路是通的。';

const String _desktopFetchFailure = '本次没取到通知（网络或学习通限额），下一趟再试';

/// 一次最多单独发几条通知。
///
/// 超过部分**并成一条汇总**（「另有 N 条新通知」）：长时间没打开 App 后
/// 一次攒下 20 条时，铺满通知栏比漏一条更烦人。
const int chaoxingNoticePushMaxPerRun = 5;

/// 「已推过」账本最多记多少个通知键。
///
/// 收件箱一次只给最近 20 条（翻页未破解，见 `reverse_engineering/学习通接口.md` §2.2），
/// 200 条足够覆盖「几天没检查」的情形，也不至于让 SharedPreferences 里那份 JSON 变大。
const int chaoxingNoticePushSeenMax = 200;

/// 撞上风控（`202` + 验证码页）后的冷却时长。
///
/// 业务侧的冷却口径是 120 秒（§30），但**后台是无人值守**：撞了之后继续每 15 分钟
/// 敲一次只会把风控窗口越拖越长，所以这里取更长的一档，期间一个请求都不发。
const Duration chaoxingNoticePushChallengeCooldown = Duration(hours: 2);

/// 会话/登录态失效后的冷却：TGC 过期只有「用户在 App 里重新登录」能解，
/// 在那之前每 15 分钟重试一次没有意义。
const Duration chaoxingNoticePushSessionCooldown = Duration(hours: 6);

/// 设置卡和命令目录共用的静态说明，不表示设备已经授权或排程。
abstract final class ChaoxingNoticePushGuide {
  static const intervalTitle = '多久检查一次';
  static const intervalNote = 'Android 后台任务的周期下限就是 15 分钟，再短系统也会抬到 15 分钟；'
      '实际触发时间由系统在省电策略下决定，可能推迟。';
  static const common = [
    '首次检查只记账、不补推历史通知，避免一次弹一屏。',
    '只在 App 里取数、只读通知，不会动学习通上的任何数据。',
  ];
  static final android = List<String>.unmodifiable([
    '手机端是系统后台任务，需要在系统设置里允许本应用自启动 / 后台活动，并允许发送通知。',
    '后台检查遇到学习通安全验证会暂停 ${chaoxingNoticePushChallengeCooldown.inHours} 小时；'
        '登录态失效会暂停 ${chaoxingNoticePushSessionCooldown.inHours} 小时，请打开 App 重新登录。',
  ]);
  static const desktop = ['桌面端靠本应用运行期间的轮询：关掉 App 就收不到（纯客户端没有服务端推送）。'];
}

/// 通知 id 区间的起点。
///
/// 全仓已占用的区间（改这里之前先核对 `docs/agents/35` 与 `android/`）：
/// `8801` 上课实况窗、`920000+` 课程截止提醒、`940000+` 课前提醒 ——
/// 本模块用 `960000..999999`，与它们**不重叠**。
const int chaoxingNoticePushNotifyIdBase = 960000;

/// 单条通知 id 的取值个数。
///
/// 取 4 万（`960000..999999`）而不是 1 万：id 由键散列而来，**撞了只是通知栏里那条被
/// 后来者原地替换**（账本按 `uuid` 记账，不会丢数据），但 1000 个键落在 1 万个格子里
/// 按生日悖论就会撞掉约 50 个（实测 976/1000）—— 格子给宽一点更体面。
const int chaoxingNoticePushNotifyIdSpan = 40000;

/// 用户偏好（设置页那张卡片的落库形态）。
///
/// 落 Hive（`chaoxingPrefs` box 的 `noticePush` 键）—— 与其它偏好同口径；
/// **原生侧那份（SharedPreferences）是运行期镜像**，由本文件驱动的同步写过去，
/// 因为后台 isolate 不能碰 Hive（两个 isolate 争同一个 box，见 §10.2 的同类坑）。
class ChaoxingNoticePushConfig {
  const ChaoxingNoticePushConfig({
    this.enabled = false,
    this.intervalMinutes = chaoxingNoticePushDefaultInterval,
  });

  /// 总开关。**默认关**：后台轮询会持续消耗请求额度与电量，必须用户明确点头。
  final bool enabled;

  /// 检查间隔（分钟）；脏值一律夹到最近的合法档。
  final int intervalMinutes;

  /// 夹紧后的间隔（保证是 [chaoxingNoticePushIntervals] 里的档位）。
  int get safeIntervalMinutes => chaoxingNoticePushIntervals.contains(intervalMinutes)
      ? intervalMinutes
      : chaoxingNoticePushDefaultInterval;

  ChaoxingNoticePushConfig copyWith({bool? enabled, int? intervalMinutes}) =>
      ChaoxingNoticePushConfig(
        enabled: enabled ?? this.enabled,
        intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'intervalMinutes': safeIntervalMinutes,
  };

  /// 容错解析：脏存档一律回落默认值（旧数据不该让页面崩）。
  factory ChaoxingNoticePushConfig.fromJson(Map<String, dynamic> json) {
    final raw = json['intervalMinutes'];
    final minutes = raw is num ? raw.toInt() : chaoxingNoticePushDefaultInterval;
    return ChaoxingNoticePushConfig(
      enabled: json['enabled'] == true,
      intervalMinutes: chaoxingNoticePushIntervals.contains(minutes)
          ? minutes
          : chaoxingNoticePushDefaultInterval,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChaoxingNoticePushConfig &&
      other.enabled == enabled &&
      other.safeIntervalMinutes == safeIntervalMinutes;

  @override
  int get hashCode => Object.hash(enabled, safeIntervalMinutes);

  @override
  String toString() =>
      'ChaoxingNoticePushConfig(enabled=$enabled, every=${safeIntervalMinutes}min)';
}

/// 后台那次取数的**运行状态**（原生 SharedPreferences 里那份 JSON 的模型）。
///
/// 存在原生侧而不是 Hive，理由同 [ChaoxingNoticePushConfig] 的注释。
class ChaoxingNoticePushState {
  const ChaoxingNoticePushState({
    this.account = '',
    this.seenIds = const [],
    this.seeded = false,
    this.lastCheckAt,
    this.lastNewCount,
    this.lastResult = '',
    this.challengeUntil,
    this.sessionBlockedUntil,
  });

  /// 账本归属的账号（学号）。
  ///
  /// **换账号必须重置账本**（[chaoxingNoticePushStateForAccount]）：否则新账号的
  /// 第一次检查会继承上一个账号的「已播种」标记，把它的历史通知一次性推出来。
  final String account;

  /// 已经推过的通知键（最新的在前）。
  final List<String> seenIds;

  /// 是否已经「播种」过。
  ///
  /// **首次检查只记账、不推送**：否则用户一开开关就会收到 20 条历史通知。
  final bool seeded;

  /// 上一次真的跑完检查的时刻。
  final DateTime? lastCheckAt;

  /// 本次检查的新通知数。失败时未知，不能沿用前一次的计数。
  final int? lastNewCount;

  /// 上一次的结果文案（给设置页显示，**不含任何凭据**）。
  final String lastResult;

  /// 风控冷却到什么时候（之前一个请求都不发）。
  final DateTime? challengeUntil;

  /// 登录态失效的冷却到什么时候（要用户回 App 重新登录）。
  final DateTime? sessionBlockedUntil;

  ChaoxingNoticePushState copyWith({
    String? account,
    List<String>? seenIds,
    bool? seeded,
    DateTime? lastCheckAt,
    int? lastNewCount,
    String? lastResult,
    DateTime? challengeUntil,
    DateTime? sessionBlockedUntil,
    bool clearChallenge = false,
    bool clearSessionBlock = false,
  }) => ChaoxingNoticePushState(
    account: account ?? this.account,
    seenIds: seenIds ?? this.seenIds,
    seeded: seeded ?? this.seeded,
    lastCheckAt: lastCheckAt ?? this.lastCheckAt,
    // 只改偏好或冷却信息时保留计数；记录新一轮检查时计数必须来自同一轮。
    lastNewCount: lastNewCount ?? (lastCheckAt == null ? this.lastNewCount : null),
    lastResult: lastResult ?? this.lastResult,
    challengeUntil: clearChallenge ? null : (challengeUntil ?? this.challengeUntil),
    sessionBlockedUntil:
        clearSessionBlock ? null : (sessionBlockedUntil ?? this.sessionBlockedUntil),
  );

  Map<String, dynamic> toJson() => {
    'account': account,
    'seenIds': seenIds,
    'seeded': seeded,
    'lastCheckAt': lastCheckAt?.toIso8601String(),
    'lastNewCount': lastNewCount,
    'lastResult': lastResult,
    'challengeUntil': challengeUntil?.toIso8601String(),
    'sessionBlockedUntil': sessionBlockedUntil?.toIso8601String(),
  };

  /// 容错解析：任何字段坏掉都只影响它自己。
  factory ChaoxingNoticePushState.fromJson(Map<String, dynamic> json) {
    final rawSeen = json['seenIds'];
    final result = json['lastResult']?.toString() ?? '';
    final count = json['lastNewCount'];
    return ChaoxingNoticePushState(
      account: json['account']?.toString().trim() ?? '',
      seenIds: rawSeen is List
          ? [
              for (final id in rawSeen)
                if (id != null && id.toString().trim().isNotEmpty) id.toString(),
            ].take(chaoxingNoticePushSeenMax).toList()
          : const [],
      seeded: json['seeded'] == true,
      lastCheckAt: _date(json['lastCheckAt']),
      // 旧桌面版本失败时会把上次成功的数字和本次失败文案一起写回。
      lastNewCount: result != _desktopFetchFailure && count is int && count >= 0
          ? count : null,
      lastResult: result,
      challengeUntil: _date(json['challengeUntil']),
      sessionBlockedUntil: _date(json['sessionBlockedUntil']),
    );
  }

  static DateTime? _date(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  @override
  String toString() =>
      'ChaoxingNoticePushState(account=$account, seen=${seenIds.length}, '
      'seeded=$seeded, last=${lastCheckAt?.toIso8601String() ?? '—'}, '
      'new=$lastNewCount)';
}

/// 把账本对齐到当前账号：**换了账号就整份重置**（只留账号名，其余回默认）。
///
/// 不重置会有两个后果，都是用户看得见的：① 新账号的第一次检查继承上一个账号的
/// 「已播种」标记 → 它的 20 条历史通知会被一次性推出来；② 上一个账号的 seenIds
/// 会继续占着账本（虽然 uuid 不会撞，但账本白白变小）。
ChaoxingNoticePushState chaoxingNoticePushStateForAccount(
  ChaoxingNoticePushState state,
  String account,
) {
  final key = account.trim();
  if (state.account == key) return state;
  return ChaoxingNoticePushState(account: key);
}

/// 间隔的界面文案（设置页与弹层共用一份，别在页面里各写一套）。
String chaoxingNoticePushIntervalLabel(int minutes) => switch (minutes) {
  15 => '每 15 分钟',
  30 => '每 30 分钟',
  60 => '每 1 小时',
  _ => '每 $minutes 分钟',
};

/// 设置页和 CLI 共用的状态投影；只报告当前生效的状态，不改账本。
({String code, String text}) chaoxingNoticePushStatus({
  required ChaoxingNoticePushConfig config,
  required ChaoxingNoticePushState state,
  required DateTime now,
  required bool background,
}) {
  if (!config.enabled) {
    return (
      code: 'disabled',
      text: '未开启 —— 打开后会在后台定时检查，不会动学习通上的任何数据。',
    );
  }
  final challenge = state.challengeUntil;
  if (challenge != null && challenge.isAfter(now)) {
    return (
      code: 'challenge_cooldown',
      text: '撞上学习通安全验证，已暂停到 ${chaoxingMomentText(challenge)}。',
    );
  }
  final blocked = state.sessionBlockedUntil;
  final result = state.lastResult.trim();
  if (blocked != null && blocked.isAfter(now)) {
    return (
      code: 'session_blocked',
      text: '${result.isEmpty ? '登录态需要刷新' : result}'
          '（${chaoxingMomentText(blocked)} 之后重试）',
    );
  }
  final last = state.lastCheckAt;
  if (last == null) {
    return (
      code: 'not_checked',
      text: background
          ? '还没检查过：首次检查会在后台建立会话，之后每 '
                '${config.safeIntervalMinutes} 分钟一次。'
          : '还没检查过：本应用运行期间每 ${config.safeIntervalMinutes} 分钟检查一次，'
                '首次只记账不补推。',
    );
  }
  return (
    code: 'checked',
    text: '上次检查 ${chaoxingMomentText(last)} · ${result.isEmpty ? '检查完成' : result}',
  );
}

/// 通知的稳定键（[ChaoxingNotice.id] = `uuid`，缺失时是 `idCode`）。
///
/// 空键的条目**一律跳过**：没有稳定键就无法去重，推一次就会每次重推。
String chaoxingNoticePushKey(ChaoxingNotice notice) => notice.id.trim();

/// 这次该不该真的发请求。
///
/// 三种「不该」：风控冷却中、登录态失效冷却中、距上次检查太近
/// （`JobScheduler` 重试 / 手动触发可能让两次挨得很近；留 20% 余量）。
bool chaoxingNoticePollDue({
  required ChaoxingNoticePushState state,
  required DateTime now,
  required Duration interval,
}) {
  final challenge = state.challengeUntil;
  if (challenge != null && now.isBefore(challenge)) return false;
  final blocked = state.sessionBlockedUntil;
  if (blocked != null && now.isBefore(blocked)) return false;
  final last = state.lastCheckAt;
  if (last != null) {
    final elapsed = now.difference(last);
    // 间隔的 80%：既挡住「同一分钟内被拉起两次」，又不会把 15 分钟的周期拖成 30 分钟。
    if (elapsed < interval * 0.8) return false;
  }
  return true;
}

/// 一次检查的结果：要推哪些、账本更新成什么。
class ChaoxingNoticePushPlan {
  const ChaoxingNoticePushPlan({
    required this.fresh,
    required this.overflow,
    required this.seenIds,
    required this.seeded,
  });

  /// 本次要单独发通知的条目（**按时间从旧到新** —— 通知栏新的在上，
  /// 倒序发才能让「最新的一条」出现在最上面）。
  final List<ChaoxingNotice> fresh;

  /// 因为超过 [chaoxingNoticePushMaxPerRun] 而没单独发的条数。
  final int overflow;

  int get newCount => fresh.length + overflow;

  /// 更新后的「已推过」账本。
  final List<String> seenIds;

  /// 更新后的播种标记。
  final bool seeded;

  @override
  String toString() =>
      'ChaoxingNoticePushPlan(fresh=${fresh.length}, overflow=$overflow, '
      'seen=${seenIds.length}, seeded=$seeded)';
}

/// Same desktop check wording for the GUI and headless receipts. A null
/// delivery count means no system delivery was attempted; a null plan means
/// the inbox could not be fetched at all.
String chaoxingDesktopNoticeCheckText({
  required ChaoxingNoticePushPlan? plan,
  required bool firstRun,
  int? delivered,
}) {
  if (plan == null) return _desktopFetchFailure;
  if (firstRun) {
    return delivered == null
        ? '尚未建立桌面推送基线；本次只记录检查，未发送系统通知'
        : '首次检查只记账（不补推历史通知）';
  }
  final count = plan.newCount;
  if (count == 0) return '本次没有新通知';
  if (delivered == null) return '发现 $count 条待推送通知；未发送系统通知';
  if (delivered == 0) return '抓到 $count 条新通知，但系统没接受桌面通知（检查托盘与通知设置）';
  return '抓到 $count 条新通知';
}

/// 算出「这次要推哪些」。
///
/// 口径：
/// - **首轮只播种不推送**（[ChaoxingNoticePushState.seeded] 为 false）；
/// - 只推账本里没有的键；空键条目直接丢弃（无法去重）；
/// - 按 `sentAt` 从旧到新排序（缺时刻的排最后），最多 [max] 条，
///   超出部分记进 [ChaoxingNoticePushPlan.overflow] 由调用方并成一条汇总；
/// - 账本 = 「本次榜单里全部有效键」∪「旧账本」，**最新的在前**、截断到
///   [chaoxingNoticePushSeenMax]（收件箱只给最近 20 条，旧键很快就会被挤出去）。
ChaoxingNoticePushPlan chaoxingNoticePushPlan({
  required List<ChaoxingNotice> notices,
  required ChaoxingNoticePushState state,
  int max = chaoxingNoticePushMaxPerRun,
}) {
  final current = [
    for (final n in notices)
      if (chaoxingNoticePushKey(n).isNotEmpty) chaoxingNoticePushKey(n),
  ];
  final seenIds = _mergeSeen(current, state.seenIds);

  if (!state.seeded) {
    return ChaoxingNoticePushPlan(
      fresh: const [],
      overflow: 0,
      seenIds: seenIds,
      seeded: true,
    );
  }

  final known = state.seenIds.toSet();
  final fresh = [
    for (final n in notices)
      if (chaoxingNoticePushKey(n).isNotEmpty &&
          !known.contains(chaoxingNoticePushKey(n)))
        n,
  ]..sort((a, b) => _compareBySentAt(a, b));

  final head = max <= 0 ? <ChaoxingNotice>[] : fresh.take(max).toList();
  return ChaoxingNoticePushPlan(
    fresh: head,
    overflow: fresh.length - head.length,
    seenIds: seenIds,
    seeded: true,
  );
}

/// 账本合并：**本次榜单在前的那些键优先**（它们是最新的），去重后截断。
List<String> _mergeSeen(List<String> current, List<String> previous) {
  final out = <String>[];
  final used = <String>{};
  for (final key in [...current, ...previous]) {
    if (key.isEmpty || !used.add(key)) continue;
    out.add(key);
    if (out.length >= chaoxingNoticePushSeenMax) break;
  }
  return out;
}

/// 旧 → 新；两条都没有时刻时按键稳定排序（避免每轮顺序抖动）。
int _compareBySentAt(ChaoxingNotice a, ChaoxingNotice b) {
  final x = a.sentAt;
  final y = b.sentAt;
  if (x == null && y == null) {
    return chaoxingNoticePushKey(a).compareTo(chaoxingNoticePushKey(b));
  }
  if (x == null) return 1;
  if (y == null) return -1;
  final byTime = x.compareTo(y);
  return byTime != 0
      ? byTime
      : chaoxingNoticePushKey(a).compareTo(chaoxingNoticePushKey(b));
}

/// 通知文案（标题 + 正文）。
class ChaoxingNoticePushText {
  const ChaoxingNoticePushText({required this.title, required this.body});

  final String title;
  final String body;

  @override
  String toString() => 'ChaoxingNoticePushText($title / $body)';
}

/// 单条通知的标题与正文。
///
/// - 标题 = 通知标题（收拢空白；空标题回落「学习通通知」）；
/// - 正文 = `发件人 · 时间` + 换行 + 摘要（摘要取不到就只留第一行）。
///
/// ⚠ 正文里**不放课程名查询**：后台 isolate 没有快照缓存（不碰 Hive），
/// 拿不到 `chaoxingCourseNameOf` 的输入；宁可少一行，也不要回显裸 `courseId`。
ChaoxingNoticePushText chaoxingNoticePushText(
  ChaoxingNotice notice, {
  DateTime? now,
}) {
  final title = chaoxingCleanText(notice.title);
  final sender = chaoxingCleanText(notice.sender);
  final time = notice.sentAt == null
      ? ''
      : chaoxingTimeText(notice.sentAt, now ?? DateTime.now());
  final head = [
    if (sender.isNotEmpty) sender,
    if (time.isNotEmpty) time,
  ].join(' · ');
  final snippet = chaoxingNoticeSnippet(notice.content, max: 90);
  return ChaoxingNoticePushText(
    title: title.isEmpty ? '学习通通知' : title,
    body: [
      if (head.isNotEmpty) head,
      if (snippet.isNotEmpty) snippet,
    ].join('\n'),
  );
}

/// 汇总通知（一次攒下太多条时并成一条）。
ChaoxingNoticePushText chaoxingNoticePushOverflowText(int count) =>
    ChaoxingNoticePushText(
      title: '学习通还有 $count 条新通知',
      body: '一次攒下的通知较多，只展开了最新的几条；打开 App 看全部。',
    );

/// 由通知键推出的**稳定**通知 id（落在 `960000..999999`）。
///
/// 用自己实现的 FNV-1a 而不是 `String.hashCode`：后者只保证同一次运行内一致，
/// 跨进程/跨版本可能变 —— 而通知 id 要用来「同一条通知重复发时原地更新」。
int chaoxingNoticePushNotifyId(String key) {
  const int offset = 0x811c9dc5;
  const int prime = 0x01000193;
  var hash = offset;
  for (final unit in key.codeUnits) {
    hash = (hash ^ unit) * prime & 0xFFFFFFFF;
  }
  return chaoxingNoticePushNotifyIdBase +
      (hash % chaoxingNoticePushNotifyIdSpan);
}

/// 汇总通知的固定 id（区间内最后一个）。
const int chaoxingNoticePushOverflowNotifyId =
    chaoxingNoticePushNotifyIdBase + chaoxingNoticePushNotifyIdSpan - 1;
