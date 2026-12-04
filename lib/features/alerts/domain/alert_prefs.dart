/// 「通知与预警」的用户偏好（电费 / 网费 / 出成绩了 / 成绩分数 / 排名 / 体测 / 志愿）。
///
/// 口径出处 = `docs/待办细化-2026-10-11.md` ⑦（用户 2026-10-11 拍板）+
/// 2026-11-09 追加的四条（成绩分数变化 / 加权排名 / 体测成绩 / 志愿时长）：
/// - 电费允许**四种模式**（a 阈值 / b 按日均算时间 / c 或 / d 与），默认 a；
/// - 阈值默认 **20 度**、时间阈值默认 **2 天**（用户原话「时间阈值默认 2 天」）；
/// - 网费预警 = 「距计费周期截止 ≤ N 天」，一级取数 = `account.expireAt`，
///   取不到用手动设置的到期日，手动也没设就**如实说取不到**（不许猜）。
///
/// ⚠ 本文件只有常量与纯函数（脏存档一律夹紧 / 回落默认值）。
/// 偏好真身落 Hive（`alertsPrefs` box 的单 key），**原生 SharedPreferences 那份是
/// 运行期镜像** —— Android 后台那趟跑在另一个 isolate 里，不碰 Hive（§10.2）。
library;

/// 电费的触发模式（用户 2026-10-11 拍板的 a/b/c/d 四档）。
enum ElectricityAlertMode {
  /// a. 只看余量阈值（最简单，接进现成的后台那趟即用）。
  threshold('a', '只看余量阈值'),

  /// b. 按日均消耗算「还能用几天」，与时间阈值比较。
  daily('b', '按日均算还能用几天'),

  /// c. 阈值与天数**任一命中**就提醒。
  thresholdOrDaily('c', '阈值或天数，任一命中就提醒'),

  /// d. 阈值与天数**都命中**才提醒。
  thresholdAndDaily('d', '阈值与天数都命中才提醒');

  const ElectricityAlertMode(this.key, this.label);

  /// 落库用的稳定键（a/b/c/d，不随枚举改名漂移）。
  final String key;

  /// 设置页里的文案。
  final String label;

  static ElectricityAlertMode fromKey(Object? key) {
    for (final m in ElectricityAlertMode.values) {
      if (m.key == key?.toString()) return m;
    }
    return ElectricityAlertMode.threshold;
  }
}

/// 电费默认阈值（度）—— 用户 2026-10-11：「阈值 20 度」。
const double alertElectricityDefaultThreshold = 20;

/// 电费默认时间阈值（天）—— 用户 2026-10-11：「时间阈值默认 2 天」。
const double alertElectricityDefaultDays = 2;

/// 网费默认提前天数（距计费周期截止 ≤ N 天提醒）。
///
/// ⑦ 只写了「距到期 ≤ N 天」没给默认值，这里取 7 天（一个自然周：
/// 留得出一趟充值的时间，又不会天天响）。
const int alertNetFeeDefaultDays = 7;

/// 设置页的电费余量候选（度）。
const List<double> kAlertElectricityThresholds = [5, 10, 20, 30, 50, 100];

/// 设置页的电费时间候选（天）。
const List<double> kAlertElectricityDays = [1, 2, 3, 5, 7];

/// 设置页的网费提前提醒候选（天）。
const List<int> kAlertNetFeeDays = [3, 5, 7, 14, 30];

/// Date picker limits do not change the effective, potentially older saved date.
({DateTime firstDate, DateTime lastDate, DateTime initialDate})
netFeeManualExpiryPicker({required DateTime now, required DateTime? saved}) {
  final first = DateTime(now.year - 1);
  final last = DateTime(now.year + 5);
  final preferred = alertDateOnly(saved ?? now.add(const Duration(days: 30)))!;
  final initial = preferred.isBefore(first)
      ? first
      : preferred.isAfter(last)
      ? last
      : preferred;
  return (firstDate: first, lastDate: last, initialDate: initial);
}

/// 日均消耗的取数窗口 = **最近 7 天**（用户 2026-10-11 拍板）。
const Duration alertElectricityWindow = Duration(days: 7);

/// 算日均至少要有几个样本。
///
/// ⚠ **样本不足不许硬算**（⑦ 明确要求）：两个点相隔几分钟也会「算出」一个
/// 巨大的日耗，所以同时卡「样本数」与「时间跨度」两条。
const int alertElectricityMinSamples = 3;

/// 算日均要求样本的最小时间跨度（一天）。
const Duration alertElectricityMinSpan = Duration(hours: 24);

/// 账本里最多留几个余量样本（16 分钟一趟、7 天窗口 → 630 个是上限，取 240 足够
/// 覆盖「隔几小时才被系统唤醒一次」的真实节奏，也不至于让 SharedPreferences 变大）。
const int alertElectricityMaxSamples = 240;

/// 余量样本的保留时长（比取数窗口长，留着画趋势 / 排查）。
const Duration alertElectricityRetention = Duration(days: 30);

/// **回升多少度才算「充过值」**（重新允许提醒的滞回带）。
///
/// 没有它会抖：余量在阈值上下浮动（20.1 → 19.9）就会反复提醒。
const double alertElectricityRearmMargin = 5;

/// 天数侧的滞回带（天）：预测「还能用几天」回到阈值 + 1 天以上才重新允许提醒。
const double alertElectricityDaysRearmMargin = 1;

/// 桌面端定时检查的周期（分钟）。
///
/// 与 Android 那趟后台小组件刷新（`WidgetRefreshScheduler.PERIOD_MS` = 16 分钟）
/// **同频**：两条链路共用同一份领域口径，频率也对齐，免得同一件事两个平台说法不同。
const int alertDesktopIntervalMinutes = 16;

/// 单门课程的通知 id 区间（全仓台账见 `docs/agents/51-…md`）。
///
/// 已占用：`8801` 实况窗 / `8802`·`8803` 小组件刷新 job / `8810`·`8811` 学习通轮询 job /
/// `920000+` 截止提醒 / `940000+` 课前提醒 / `960000..999999` 学习通消息推送。
/// 本模块用 `970000..979999`，与它们**不重叠**。
const int alertNotifyIdBase = 970000;

/// 电费预警的固定通知 id（单条，重复提醒时**原地更新**）。
const int alertElectricityNotifyId = alertNotifyIdBase;

/// 网费预警的固定通知 id（同上）。
const int alertNetFeeNotifyId = alertNotifyIdBase + 1;

/// 「发送测试通知」用的固定 id（不碰账本）。
const int alertTestNotifyId = alertNotifyIdBase + 2;
const String alertTestNotificationTitle = '通知与预警测试';
const String alertTestNotificationBody = '看到这条说明系统通知这条路是通的。';

// ---------- 2026-11-09 追加的四条（成绩分数 / 排名 / 体测 / 志愿） ----------

/// 体测成绩更新的固定通知 id（多学年的变化并进同一条，重复提醒时原地更新）。
const int alertTiceNotifyId = 977000;

/// 加权排名（班级 / 专业 / 年级）更新的固定通知 id。
const int alertRankNotifyId = 977001;

/// 志愿时长更新的固定通知 id。
const int alertVolunteerNotifyId = 977002;

/// 成绩**分数**变更的汇总 id（单门仍走 `gradeAlertNotifyId` 那段区间，
/// 与「出成绩了」共用同一门课的同一条通知）。
const int gradeScoreOverflowNotifyId = 977003;

/// 一条通知 id → 点开跳哪一页。
///
/// **唯一实现**：Android 后台那趟（`home_widget_background.dart` 的 `_alertRouteOf`
/// 转发到这里）、桌面端托盘气泡、以及设置页说明都看这一份 —— 从前这条映射在后台
/// 那趟里只有三行 `if`，加一类通知就得记得改两处。
///
/// 取值与 `HomeWidgetLauncher.openRoute` 的 switch 一致：
/// `electricity` / `netfee` / `grades` / `tice` / `volunteer` / `dashboard`。
String alertRouteOf(int id) {
  if (id == alertTiceNotifyId) return 'tice';
  if (id == alertVolunteerNotifyId) return 'volunteer';
  if (id == alertElectricityNotifyId) return 'electricity';
  if (id == alertNetFeeNotifyId) return 'netfee';
  // 测试通知只把 App 拉到前台（它不对应任何一页的数据）。
  if (id == alertTestNotifyId) return 'dashboard';
  // 成绩（出成绩了 / 分数变了 / 两条汇总）与排名都落在成绩页。
  return 'grades';
}

// 成绩变更的通知 id 区间在 `lib/shared/domain/grade_change_text.dart`
// （`gradeAlertNotifyIdBase` = 972000）—— 它必须被「共享层的通知服务」看见，
// 所以不能住在这里（那会让 shared 反过来 import feature）。

/// 一次最多单独发几门「出成绩了」（超出并成一条汇总，照 §46 的单发上限口径）。
const int gradeAlertMaxPerRun = 5;

/// 成绩账本最多记几门课（课程总数远小于这个数，纯粹防脏存档）。
const int gradeAlertNamesMax = 500;

/// 「通知与预警」的偏好（设置页那张卡片的落库形态）。
class AlertPrefs {
  const AlertPrefs({
    this.electricityEnabled = false,
    this.electricityMode = ElectricityAlertMode.threshold,
    this.electricityThreshold = alertElectricityDefaultThreshold,
    this.electricityDaysThreshold = alertElectricityDefaultDays,
    this.netFeeEnabled = false,
    this.netFeeDays = alertNetFeeDefaultDays,
    this.netFeeManualExpireOn,
    this.gradeEnabled = false,
    this.gradeScoreEnabled = false,
    this.rankEnabled = false,
    this.ticeEnabled = false,
    this.volunteerEnabled = false,
  });

  /// 电费预警总开关。**默认关**：它要用户先绑定宿舍才有意义。
  final bool electricityEnabled;

  final ElectricityAlertMode electricityMode;

  /// 余量阈值（度）。
  final double electricityThreshold;

  /// 时间阈值（天）：预测还能用几天 ≤ 它就提醒。
  final double electricityDaysThreshold;

  /// 网费预警总开关。**默认关**。
  final bool netFeeEnabled;

  /// 距计费周期截止 ≤ 这么多天就提醒。
  final int netFeeDays;

  /// **手动设置的**网费到期日（本地零点；`null` = 没设）。
  ///
  /// 只在「一级取数」失效时才用（⑦ 的二级兜底），界面必须标明这是手动值。
  final DateTime? netFeeManualExpireOn;

  /// 「出成绩了」总开关（课程集合多一门 / 少一门）。**默认关**。
  final bool gradeEnabled;

  /// 「成绩分数更新」总开关（已出成绩的课分数变了）。**默认关**。
  ///
  /// 与 [gradeEnabled] 分开：前者管「新出 / 撤回」，后者管「分变了」
  /// （成绩更正 / 重修刷分转正），用户 2026-11-09 拍板要两条分开。
  final bool gradeScoreEnabled;

  /// 「排名更新」总开关（加权成绩的班级 / 专业 / 年级）。**默认关**。
  final bool rankEnabled;

  /// 「体测成绩更新」总开关（学年总评分数 / 等级）。**默认关**。
  final bool ticeEnabled;

  /// 「志愿时长更新」总开关（累计认定时长）。**默认关**。
  final bool volunteerEnabled;

  /// 七条预警里有任何一个开着 → 后台那趟要真的干活。
  bool get anyEnabled =>
      electricityEnabled ||
      netFeeEnabled ||
      gradeEnabled ||
      gradeScoreEnabled ||
      rankEnabled ||
      ticeEnabled ||
      volunteerEnabled;

  /// 夹紧后的阈值（脏存档不许把阈值拖成负数 / 天文数字）。
  double get safeElectricityThreshold =>
      electricityThreshold.isFinite
      ? electricityThreshold.clamp(0.1, 100000)
      : alertElectricityDefaultThreshold;

  /// 夹紧后的时间阈值（0.5 ~ 60 天）。
  double get safeElectricityDaysThreshold =>
      electricityDaysThreshold.isFinite
      ? electricityDaysThreshold.clamp(0.5, 60)
      : alertElectricityDefaultDays;

  /// 夹紧后的网费提前天数（1 ~ 60 天）。
  int get safeNetFeeDays => netFeeDays.clamp(1, 60);

  /// 手动到期日规范化成**本地零点**（判「还剩几天」要按日比较，不能带时刻）。
  DateTime? get safeManualExpireOn => alertDateOnly(netFeeManualExpireOn);

  AlertPrefs copyWith({
    bool? electricityEnabled,
    ElectricityAlertMode? electricityMode,
    double? electricityThreshold,
    double? electricityDaysThreshold,
    bool? netFeeEnabled,
    int? netFeeDays,
    DateTime? netFeeManualExpireOn,
    bool clearManualExpire = false,
    bool? gradeEnabled,
    bool? gradeScoreEnabled,
    bool? rankEnabled,
    bool? ticeEnabled,
    bool? volunteerEnabled,
  }) => AlertPrefs(
    electricityEnabled: electricityEnabled ?? this.electricityEnabled,
    electricityMode: electricityMode ?? this.electricityMode,
    electricityThreshold: electricityThreshold ?? this.electricityThreshold,
    electricityDaysThreshold:
        electricityDaysThreshold ?? this.electricityDaysThreshold,
    netFeeEnabled: netFeeEnabled ?? this.netFeeEnabled,
    netFeeDays: netFeeDays ?? this.netFeeDays,
    netFeeManualExpireOn: clearManualExpire
        ? null
        : (netFeeManualExpireOn ?? this.netFeeManualExpireOn),
    gradeEnabled: gradeEnabled ?? this.gradeEnabled,
    gradeScoreEnabled: gradeScoreEnabled ?? this.gradeScoreEnabled,
    rankEnabled: rankEnabled ?? this.rankEnabled,
    ticeEnabled: ticeEnabled ?? this.ticeEnabled,
    volunteerEnabled: volunteerEnabled ?? this.volunteerEnabled,
  );

  Map<String, dynamic> toJson() => {
    'electricityEnabled': electricityEnabled,
    'electricityMode': electricityMode.key,
    'electricityThreshold': safeElectricityThreshold,
    'electricityDaysThreshold': safeElectricityDaysThreshold,
    'netFeeEnabled': netFeeEnabled,
    'netFeeDays': safeNetFeeDays,
    'netFeeManualExpireOn': alertDateKey(safeManualExpireOn),
    'gradeEnabled': gradeEnabled,
    'gradeScoreEnabled': gradeScoreEnabled,
    'rankEnabled': rankEnabled,
    'ticeEnabled': ticeEnabled,
    'volunteerEnabled': volunteerEnabled,
  };

  /// 容错解析：脏字段各自回落默认值（旧数据不该让页面崩）。
  factory AlertPrefs.fromJson(Map<String, dynamic> json) {
    final threshold = json['electricityThreshold'];
    final days = json['electricityDaysThreshold'];
    final netDays = json['netFeeDays'];
    return AlertPrefs(
      electricityEnabled: json['electricityEnabled'] == true,
      electricityMode: ElectricityAlertMode.fromKey(json['electricityMode']),
      electricityThreshold: threshold is num
          ? threshold.toDouble()
          : alertElectricityDefaultThreshold,
      electricityDaysThreshold: days is num
          ? days.toDouble()
          : alertElectricityDefaultDays,
      netFeeEnabled: json['netFeeEnabled'] == true,
      netFeeDays: netDays is num
          ? netDays.toInt()
          : alertNetFeeDefaultDays,
      netFeeManualExpireOn: alertParseDateKey(json['netFeeManualExpireOn']),
      gradeEnabled: json['gradeEnabled'] == true,
      gradeScoreEnabled: json['gradeScoreEnabled'] == true,
      rankEnabled: json['rankEnabled'] == true,
      ticeEnabled: json['ticeEnabled'] == true,
      volunteerEnabled: json['volunteerEnabled'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AlertPrefs &&
      other.electricityEnabled == electricityEnabled &&
      other.electricityMode == electricityMode &&
      other.safeElectricityThreshold == safeElectricityThreshold &&
      other.safeElectricityDaysThreshold == safeElectricityDaysThreshold &&
      other.netFeeEnabled == netFeeEnabled &&
      other.safeNetFeeDays == safeNetFeeDays &&
      other.safeManualExpireOn == safeManualExpireOn &&
      other.gradeEnabled == gradeEnabled &&
      other.gradeScoreEnabled == gradeScoreEnabled &&
      other.rankEnabled == rankEnabled &&
      other.ticeEnabled == ticeEnabled &&
      other.volunteerEnabled == volunteerEnabled;

  @override
  int get hashCode => Object.hash(
    electricityEnabled,
    electricityMode,
    safeElectricityThreshold,
    safeElectricityDaysThreshold,
    netFeeEnabled,
    safeNetFeeDays,
    safeManualExpireOn,
    gradeEnabled,
    gradeScoreEnabled,
    rankEnabled,
    ticeEnabled,
    volunteerEnabled,
  );

  @override
  String toString() =>
      'AlertPrefs(电费=$electricityEnabled/${electricityMode.key}/'
      '$safeElectricityThreshold度/$safeElectricityDaysThreshold天, '
      '网费=$netFeeEnabled/$safeNetFeeDays天/手动=${alertDateKey(safeManualExpireOn)}, '
      '成绩=$gradeEnabled, 分数=$gradeScoreEnabled, 排名=$rankEnabled, '
      '体测=$ticeEnabled, 志愿=$volunteerEnabled)';
}

// ---------- 日期小工具（全模块共用一份，别再各写一套） ----------

/// 取「日」：本地零点（判几天要按日比较，不能带时刻 —— ⑦ 的 `stopDate` 就是零点）。
DateTime? alertDateOnly(DateTime? value) =>
    value == null ? null : DateTime(value.year, value.month, value.day);

/// `yyyy-MM-dd`（落库与「已经提醒过哪一天」的稳定键）。
String alertDateKey(DateTime? value) {
  if (value == null) return '';
  final v = alertDateOnly(value)!;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${v.year}-${two(v.month)}-${two(v.day)}';
}

/// `yyyy-MM-dd` → 本地零点；解析不出来返回 null（不抛）。
DateTime? alertParseDateKey(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return alertDateOnly(raw);
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  return alertDateOnly(parsed);
}

/// 展示用日期 `yyyy-MM-dd`（取不到给空串，由调用方决定写「—」还是写原因）。
String alertDateText(DateTime? value) => alertDateKey(value);
