import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import 'package:smarter_jxufe/core/network/device_profile_repository.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';
import 'package:smarter_jxufe/features/alerts/data/alert_codec.dart';
import 'package:smarter_jxufe/features/alerts/data/alerts_bridge.dart';
import 'package:smarter_jxufe/features/alerts/data/tice_reading_mapper.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_check.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_prefs.dart';
import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/alerts/domain/electricity_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/grade_score_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/net_fee_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/rank_alert.dart';
import 'package:smarter_jxufe/features/alerts/domain/tice_alert.dart';
import 'package:smarter_jxufe/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/ssp_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/comprehensive_service/data/datasource/volunteer_hours_remote_datasource.dart';
import 'package:smarter_jxufe/features/home_widget/data/home_widget_bridge.dart';
import 'package:smarter_jxufe/features/home_widget/data/home_widget_exception.dart';
import 'package:smarter_jxufe/features/home_widget/domain/home_widget_snapshot.dart';
import 'package:smarter_jxufe/features/ims/auth/data/ims_session_renewal.dart';
import 'package:smarter_jxufe/features/ims/grades/data/anti_corruption/grades_html_parser.dart';
import 'package:smarter_jxufe/features/ims/grades/data/anti_corruption/weighted_grade_html_parser.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/grades_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/data/datasources/weighted_grade_remote_datasource.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/grades_query_params.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/time_limit.dart';
import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';
import 'package:smarter_jxufe/features/network_service/data/datasources/network_service_remote_datasource.dart';
import 'package:smarter_jxufe/features/tice/data/tice_remote_datasource.dart';

/// 后台刷新入口实现（真正的入口点在 `lib/main.dart` 的 `homeWidgetBackgroundMain`，
/// 因为 Flutter 只在 root library 里解析命名入口点）。
///
/// 原生侧通过**命名入口点**调用：
/// `DartEntrypoint(loader.findAppBundlePath(), "homeWidgetBackgroundMain")`
/// —— Flutter 3.38 的嵌入层已移除 `FlutterCallbackInformation` /
/// 回调句柄那套 API，命名入口点是当前唯一可行的方式。
///
/// 与主 isolate 的关键区别：**不碰 Hive**——两个 isolate 同时打开同一个
/// box 会有写冲突，因此后台所需的认证材料（学号 / 密码 / TGC / JSESSIONID /
/// 房间号 / **GUID** / **入学年**）全部走原生 SharedPreferences，由 App 侧
/// `HomeWidgetSync.pushAuthSnapshot` 写入；这里也不依赖 Riverpod 与 UI，
/// 直接复用各 feature 的纯数据源与解析器。
///
/// 2026-10-11 起**它还兼职「通知与预警」的检查**（电费 / 网费 / 出成绩了，
/// 见 `docs/agents/51-…md`）：三类预警的取数链路与小组件刷新**本来就是同一条**
/// （电费与加权成绩已经在这里刷），所以预警搭这趟 16 分钟的后台任务，不另立排程。
///
/// 2026-11-09 追加四条（成绩分数 / 排名 / 体测 / 志愿）：排名复用上面那趟加权成绩
/// （**不额外发请求**），成绩分数复用同一次成绩 HTML，体测零鉴权（只要学号），
/// 志愿时长用一次综合管理平台的 CAS 换证（只用已有 TGC，**不新增凭据镜像**）。
@pragma('vm:entry-point')
Future<void> runHomeWidgetBackground() async {
  debugPrint('[home_widget] 后台入口 homeWidgetBackgroundMain 已启动');
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await refreshWidgetsInBackground();
  } catch (e, s) {
    debugPrint('[home_widget] 后台刷新异常: $e\n$s');
  } finally {
    // 通知原生：本次刷新结束，可以回收引擎 / 结束 JobService。
    await HomeWidgetBridge.notifyBackgroundDone();
    debugPrint('[home_widget] 后台刷新结束，已回报原生');
  }
}

/// 后台刷新主体：电费（免鉴权）+ 成绩（教务会话，失效则用 TGC 静默续期）
/// + 网费（需要镜像过来的 GUID）+ 三类预警的判定与投递。
Future<void> refreshWidgetsInBackground() async {
  final store = await HomeWidgetBridge.readStore();
  final auth = _decodeMap(store['auth']);
  final username = (auth['username'] as String?)?.trim() ?? '';
  if (username.isEmpty) {
    debugPrint('[home_widget] 后台刷新跳过：未登录');
    return;
  }

  // 预警偏好镜像先读：三个开关全关时很多取数都能省掉（见下面的分支）。
  final prefs = decodeAlertPrefs(await AlertsBridge.readPrefs());

  final roomId = (auth['roomId'] as num?)?.toInt() ?? 0;
  ({String balance, String unit, String roomNo})? electricity;
  if (roomId > 0) {
    electricity = await _refreshElectricity(username: username, roomId: roomId);
  } else {
    debugPrint('[home_widget] 电费：未绑定宿舍，跳过');
  }

  final grade = await _refreshGrades(auth);

  // 网费：**只在开了网费预警时取**（一趟 3 个请求，不给所有人白花这笔钱）。
  final netFee = prefs.netFeeEnabled ? await _refreshNetFee(auth) : null;

  // 成绩（课程名 + 分数）：**只在开了「出成绩了 / 分数变了」时取**
  // （避免每 16 分钟白拉一次成绩 HTML）。
  final gradeSnapshot = (prefs.gradeEnabled || prefs.gradeScoreEnabled)
      ? await _refreshGradeSnapshot(auth)
      : null;

  // 体测：零鉴权（只要学号），但服务端只在查询时段提供成绩。
  final tice = prefs.ticeEnabled ? await _refreshTice(auth) : null;

  // 志愿时长：要重走一次综合管理平台的 CAS 换证（3~4 个请求），只在开关打开时取。
  final volunteer = prefs.volunteerEnabled
      ? await _refreshVolunteerHours(auth)
      : null;

  // 排名与「加权成绩」同源：上面那趟 `_refreshGrades` 已经拿到了名次，
  // 这里只做转译 —— **不为排名多打一个请求**（别人分数变了名次也会动，
  // 我们每趟都读到的本来就是最新名次）。
  final rank = grade == null
      ? null
      : WeightedRankReading(
          classRank: grade.classRank,
          majorRank: grade.majorRank,
          gradeRank: grade.gradeRank,
        );

  if (prefs.anyEnabled) {
    await _runAlerts(
      prefs: prefs,
      account: username,
      roomId: roomId,
      electricity: electricity,
      netFee: netFee,
      gradeSnapshot: gradeSnapshot,
      rank: rank,
      tice: tice,
      volunteerHours: volunteer,
    );
  }

  // 仪表盘最后刷：把刚拿到的电费 / 加权 / 网费并进多格卡（其余格子沿用上次快照）。
  await _refreshDashboard(
    electricity: electricity == null
        ? null
        : _shortNumber(electricity.balance, 1),
    grade: grade == null ? null : _shortNumber(grade.grade, 2),
    // 网费余额只在「开了网费预警」那趟才拿得到 —— 拿得到就顺手更新这一格
    // （从前它永远沿用旧值，见本文件 _refreshDashboard 的注释）。
    netFee: netFee?.balance == null
        ? null
        : _shortNumber('${netFee!.balance}', 2),
  );
}

// ---------- 通知与预警（见 docs/agents/51-…md） ----------

/// 一次预警检查：读账本 → 判定 → 投递 → 写回账本。
///
/// ⚠ 账本落**原生 SharedPreferences**（`HomeWidgetStore` 的 `alert_state`），
/// 因为这里跑在后台 isolate 里、不能碰 Hive（与偏好镜像同一条理由）。
Future<void> _runAlerts({
  required AlertPrefs prefs,
  required String account,
  required int roomId,
  required ({String balance, String unit, String roomNo})? electricity,
  required NetFeeReading? netFee,
  required GradeSnapshot? gradeSnapshot,
  required WeightedRankReading? rank,
  required TiceReading? tice,
  required double? volunteerHours,
}) async {
  try {
    final raw = await AlertsBridge.readState();
    final aligned = alertStateForAccount(decodeAlertState(raw), account);

    // 电费：未绑定宿舍时给 `unbound`（状态行如实说「未绑定宿舍，无法预警」），
    // 绑定了但没取到数时给 null（「本次没取到电费」）—— 两种说法不许混。
    final ElectricityReading? reading;
    if (!prefs.electricityEnabled) {
      reading = null;
    } else if (roomId <= 0) {
      reading = ElectricityReading.unbound;
    } else if (electricity == null) {
      reading = null;
    } else {
      reading = ElectricityReading(
        balance: double.tryParse(electricity.balance.trim()),
        unit: electricity.unit.trim().isEmpty ? '度' : electricity.unit.trim(),
        roomNo: electricity.roomNo,
      );
    }

    final result = runAlertCheck(
      prefs: prefs,
      state: aligned,
      electricity: reading,
      netFee: netFee,
      gradeNames: gradeSnapshot?.names,
      gradeScores: gradeSnapshot?.scores,
      rank: rank,
      tice: tice,
      volunteerHours: volunteerHours,
      now: DateTime.now(),
    );

    for (final n in result.notifications) {
      await AlertsBridge.postNotice(
        id: n.id,
        title: n.title,
        body: n.body,
        route: n.route,
      );
    }
    await AlertsBridge.writeState(encodeAlertState(result.state));
    debugPrint(
      '[alerts] 后台检查完成：提醒 ${result.notifications.length} 条 · '
      '${result.state.lastResult}',
    );
  } catch (e) {
    // 预警坏了不许影响小组件刷新（它在同一个后台 isolate 里）。
    debugPrint('[alerts] 后台检查失败: $e');
  }
}

// ---------- 电费 ----------

/// 返回成功时的余额 / 单位 / 房间号（供仪表盘与预警复用），失败返回 null。
Future<({String balance, String unit, String roomNo})?> _refreshElectricity({
  required String username,
  required int roomId,
}) async {
  try {
    final dio = _wxCourseDio();
    final response = await dio.get(
      '/electricity_charges/api/charges/findRoomBalance',
      queryParameters: {'username': username, 'roomId': roomId},
    );
    final data = response.data;
    if (data is! Map) throw HomeWidgetException('响应异常');
    if ((data['code'] as num?)?.toInt() != 1) {
      throw HomeWidgetException((data['message'] ?? '查询失败').toString());
    }
    final result = data['result'];
    if (result is! Map) throw HomeWidgetException('缺少电量数据');

    final balance = (result['balance'] ?? '--').toString();
    final unit = (result['unit'] ?? '').toString();
    final roomNo = (result['roomNo'] ?? '').toString();

    await HomeWidgetBridge.updateSnapshot(
      HomeWidgetSnapshot(
        metric: HomeWidgetMetric.electricity,
        label: HomeWidgetMetric.electricity.defaultLabel,
        value: balance,
        valueShort: double.tryParse(balance)?.toStringAsFixed(1) ?? balance,
        unit: unit,
        sub1: roomNo.isEmpty ? '' : '房间 $roomNo',
        sub2: HomeWidgetSnapshot.updatedLabel(DateTime.now()),
        state: HomeWidgetState.ok,
        message: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        accent: '#F9A825',
      ),
    );
    debugPrint('[home_widget] 后台电费刷新成功: $balance $unit');
    return (balance: balance, unit: unit, roomNo: roomNo);
  } catch (e) {
    debugPrint('[home_widget] 后台电费刷新失败: $e');
    await _pushErrorUnlessStale(
      HomeWidgetMetric.electricity,
      '电费获取失败',
      '#F9A825',
    );
    return null;
  }
}

// ---------- 成绩 ----------

/// 返回成功时的加权成绩（供仪表盘复用），失败返回 null。
Future<WeightedGrade?> _refreshGrades(Map<String, Object?> auth) async {
  try {
    final grade = await _fetchWeightedGrade(auth);
    await HomeWidgetBridge.updateSnapshot(
      HomeWidgetSnapshot(
        metric: HomeWidgetMetric.grades,
        label: HomeWidgetMetric.grades.defaultLabel,
        value: grade.grade,
        valueShort:
            double.tryParse(grade.grade)?.toStringAsFixed(2) ?? grade.grade,
        unit: '分',
        sub1: grade.majorRank > 0 ? '专业排名 第 ${grade.majorRank} 名' : '未上榜',
        sub2: HomeWidgetSnapshot.updatedLabel(DateTime.now()),
        state: HomeWidgetState.ok,
        message: '',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        accent: '#2E7D32',
      ),
    );
    debugPrint('[home_widget] 后台成绩刷新成功: ${grade.grade}');
    return grade;
  } catch (e) {
    debugPrint('[home_widget] 后台成绩刷新失败: $e');
    await _pushErrorUnlessStale(HomeWidgetMetric.grades, '成绩获取失败', '#2E7D32');
    return null;
  }
}

/// 取**逐门课程名 + 分数**（一次 HTML 同时供给「出成绩了」与「分数变了」）。
///
/// ⚠ 与 `_fetchWeightedGrade` 共用同一条教务会话链路（`_withImsSession`：
/// 快照里的 JSESSIONID → 失效则用 TGC 静默续期一次），**不另起一条换证链**。
/// 取不到（没镜像入学年 / 会话拿不到 / 网络失败）返回 null —— 调用方会把
/// 「没取到」如实写进状态行，**绝不当成「没有新增」「没有变化」**。
Future<GradeSnapshot?> _refreshGradeSnapshot(Map<String, Object?> auth) async {
  final enrollYear = (auth['enrollYear'] as String?)?.trim() ?? '';
  if (enrollYear.isEmpty) {
    debugPrint('[alerts] 快照里没有入学年份，本次不检查成绩');
    return null;
  }
  try {
    final html = await _withImsSession(
      auth,
      (jsessionId) => GradesRemoteDataSource(_imsDio()).fetchGradesHtml(
        jsessionId: jsessionId,
        params: GradesQueryParams(
          enrollYear: enrollYear,
          timeLimit: TimeLimit.sinceEnrollment,
        ),
      ),
    );
    final parsed = GradesHtmlParser().parseHtml(html);
    debugPrint('[alerts] 成绩逐门比对：拿到 ${parsed.grades.length} 门');
    return GradeSnapshot(
      names: [for (final grade in parsed.grades) grade.courseName],
      scores: {for (final grade in parsed.grades) grade.courseName: grade.score},
    );
  } catch (e) {
    debugPrint('[alerts] 成绩取数失败: $e');
    return null;
  }
}

// ---------- 体测 ----------

/// 取体测学年总评（赛康精益，**零鉴权**：只要学号 + 学年）。
///
/// - 学号 = 快照里的登录账号：用户 2026-11-09「体测用的就是登录账号的学号」；
/// - 学年窗口 = 入学年起四个学年（`ticeQueryYears`，会裁掉还没发生的学年）；
/// - 服务端只在查询时段（9:00–21:00）提供成绩，**时段外返回纯文本提示** →
///   这里原样交给领域层，由它写「本次不判定」并**不动账本**（时段文案不硬编码）。
Future<TiceReading?> _refreshTice(Map<String, Object?> auth) async {
  final stuNum = (auth['username'] as String?)?.trim() ?? '';
  if (stuNum.isEmpty) {
    debugPrint('[alerts] 快照里没有学号，本次不检查体测');
    return null;
  }
  final enrollYear = int.tryParse(
    (auth['enrollYear'] as String?)?.trim() ?? '',
  );
  try {
    final years = ticeQueryYears(
      enrollYear: enrollYear,
      now: DateTime.now().year,
    );
    final results = await TiceRemoteDataSource().queryYears(stuNum, years);
    final reading = ticeReadingFromResults(results);
    debugPrint(
      '[alerts] 体测取数：kind=${reading.kind.name} '
      '学年=${reading.years.length} 提示=${reading.message.isEmpty ? '—' : reading.message}',
    );
    return reading;
  } catch (e) {
    debugPrint('[alerts] 体测取数失败: $e');
    return null;
  }
}

// ---------- 志愿时长 ----------

/// 取**累计认定志愿时长**（综合管理平台「学生活动时长统计」列表求和）。
///
/// ⚠ 后台不碰 Hive，**读不到 App 缓存的那份 SSP 会话**，所以这里重走一次
/// CAS 换证：`/sso/login.html`（拿匿名 JSESSIONID + CAS 地址）→ 用快照里的
/// TGC 跟随重定向拿回调 → 激活会话 → 拉列表。
/// 纯 HTTP、**不需要镜像任何新凭据**（只用已有的 TGC）。
///
/// 列表页本身就有 `recognizedHours`（每行的认定时长），所以**只要 1 个数据请求**；
/// 活动日期要另外下《认定登记表》Word 原件，预警用不上它（累计口径不看日期）。
Future<double?> _refreshVolunteerHours(Map<String, Object?> auth) async {
  final tgc = (auth['tgc'] as String?)?.trim() ?? '';
  if (tgc.isEmpty) {
    debugPrint('[alerts] 快照里没有 TGC，无法换综合管理平台会话（本次不检查志愿时长）');
    return null;
  }
  try {
    final ssp = SspAuthRemoteDataSource(_sspDio());
    final entry = await ssp.fetchSsoLoginEntry();
    final callbackUrl = await AuthRemoteDataSource(
      _casDio(),
    ).getCasRedirectUrl(tgc, entry.casLoginUrl);
    final sessionId = await ssp.activateSession(
      callbackUrl: callbackUrl,
      jsessionId: entry.jsessionId,
    );
    final rows = await VolunteerHoursRemoteDataSource(
      _sspDio(),
    ).fetchVolunteerActivities(sessionId: sessionId);
    var total = 0.0;
    for (final row in rows) {
      total += row.hours;
    }
    debugPrint('[alerts] 志愿时长取数：${rows.length} 条活动 · 累计 $total 小时');
    return total;
  } catch (e) {
    debugPrint('[alerts] 志愿时长取数失败: $e');
    return null;
  }
}

// ---------- 网费 ----------

/// 取网络服务账号概览（`account.expireAt` = 计费周期止）。
///
/// ⚠ 依赖镜像过来的 **GUID**（用户 2026-10-11 拍板的例外，见
/// `home_widget_sync.dart` 的 `pushAuthSnapshot`）：没有它这里只能返回 null，
/// 「网费预警」就退化回「打开 App 才算数」。**取不到就返回 null，绝不猜日期。**
Future<NetFeeReading?> _refreshNetFee(Map<String, Object?> auth) async {
  final guid = (auth['guid'] as String?)?.trim() ?? '';
  if (guid.isEmpty) {
    debugPrint('[alerts] 未镜像平台标识（GUID），无法取网费');
    return null;
  }
  try {
    final account = await NetworkServiceRemoteDataSource(
      _wxCourseDio(),
    ).fetchAccount(guid);
    debugPrint(
      '[alerts] 网费取数成功：状态=${account.statusLabel} '
      '计费周期止=${account.expireAt?.toIso8601String() ?? '（服务端没给）'}',
    );
    return NetFeeReading(
      startAt: account.startAt,
      expireAt: account.expireAt,
      active: account.active,
      balance: account.leftMoney,
      planName: account.planName,
    );
  } catch (e) {
    debugPrint('[alerts] 网费取数失败: $e');
    return null;
  }
}

// ---------- 仪表盘（数据一览） ----------

/// 把后台能拿到的几格（电费 / 加权 / 网费）并进仪表盘快照。
///
/// 志愿时长 / 今日课程依赖 App 侧会话或本地课表缓存（后台 isolate 不碰 Hive），
/// 后台不动它们 —— 沿用上一次快照里的值，等 App 前台刷新时更新。
/// 网费余额同理：只有「开了网费预警」的那几趟才拿得到（那时就顺手更新）。
Future<void> _refreshDashboard({
  String? electricity,
  String? grade,
  String? netFee,
}) async {
  try {
    final store = await HomeWidgetBridge.readStore();
    final previous = HomeWidgetSnapshot.decode(
      store[HomeWidgetMetric.dashboard.key] as String?,
    );
    final prev = <String, String>{
      for (final c in previous?.cells ?? const <HomeWidgetCell>[])
        c.label: c.value,
    };

    final values = <String, String?>{
      '电费': electricity ?? prev['电费'],
      '校园网': netFee ?? prev['校园网'],
      '加权': grade ?? prev['加权'],
      '志愿': prev['志愿'],
      '今日': prev['今日'],
    };
    if (values.values.every((v) => v == null || v.isEmpty)) {
      debugPrint('[home_widget] 仪表盘：无任何可用数据，跳过');
      return;
    }

    final now = DateTime.now();
    await HomeWidgetBridge.updateSnapshot(
      HomeWidgetSnapshot(
        metric: HomeWidgetMetric.dashboard,
        label: HomeWidgetMetric.dashboard.defaultLabel,
        value: '',
        unit: '',
        sub1: '',
        sub2: HomeWidgetSnapshot.updatedLabel(now),
        state: HomeWidgetState.ok,
        message: '',
        updatedAt: now.millisecondsSinceEpoch,
        accent: '#C3282E',
        cells: [
          for (final entry in values.entries)
            HomeWidgetCell(
              label: entry.key,
              value: (entry.value == null || entry.value!.isEmpty)
                  ? '—'
                  : entry.value!,
            ),
        ],
      ),
    );
    debugPrint(
      '[home_widget] 后台仪表盘刷新成功: '
      '${values.entries.map((e) => '${e.key}=${e.value ?? '—'}').join(' ')}',
    );
  } catch (e) {
    debugPrint('[home_widget] 后台仪表盘刷新失败: $e');
  }
}

/// 格子数值统一走短格式（与 App 侧 `HomeWidgetSync._shortValue` 同口径）：
/// 电费一位小数（`120.88` → `120.9`）、加权两位（`91.85965` → `91.86`），
/// 否则窄格子会被省略号截断。
String _shortNumber(String raw, int decimals) =>
    double.tryParse(raw.trim())?.toStringAsFixed(decimals) ?? raw;

/// 取课程加权（typeId=1）。
Future<WeightedGrade> _fetchWeightedGrade(Map<String, Object?> auth) async {
  final remote = WeightedGradeRemoteDataSource(_imsDio());
  final parser = WeightedGradeHtmlParser();
  return _withImsSession(
    auth,
    (jsessionId) async => parser.parseHtml(
      await remote.fetchWeightedGradeHtml(jsessionId: jsessionId, typeId: 1),
    ),
  );
}

/// 用教务会话跑一次取数；**会话失效时用 TGC 静默续期一次再试**。
///
/// 取 CAS 回跳地址这一步是小组件特有的（只有 TGC、没有 App 的 `AuthRepository`
/// 自动重登能力）；**换票与激活那两步与 App 内 `ImsSession.renew()` 共用同一实现**
/// （`ims_session_renewal.dart`），免得教务改了口径后两边漂移。
Future<T> _withImsSession<T>(
  Map<String, Object?> auth,
  Future<T> Function(String jsessionId) run,
) async {
  var jsessionId = (auth['jsessionid'] as String?)?.trim() ?? '';
  final tgc = (auth['tgc'] as String?)?.trim() ?? '';
  if (jsessionId.isEmpty && tgc.isEmpty) {
    throw HomeWidgetException('缺少教务会话，需在 App 内刷新');
  }
  if (jsessionId.isNotEmpty) {
    try {
      return await run(jsessionId);
    } catch (e) {
      debugPrint('[home_widget] 教务会话失效，尝试静默续期: $e');
    }
  }
  final renewed = await _renewJsessionId(tgc);
  if (renewed == null) {
    throw HomeWidgetException('教务会话续期失败，需在 App 内打开一次成绩页');
  }
  // 回写新会话，供下次后台刷新直接复用（App 侧也会自行续期，互不冲突）。
  await HomeWidgetBridge.setAuthSnapshot({...auth, 'jsessionid': renewed});
  return run(renewed);
}

/// TGC → 新 JSESSIONID（纯 HTTP，无需 Hive / 用户在场）。
Future<String?> _renewJsessionId(String tgc) async {
  if (tgc.isEmpty) return null;
  try {
    final (redirectUrl, gid) = await AuthRemoteDataSource(
      _casDio(),
    ).getRedirectImsUrl(tgc);
    final fresh = await fetchAndActivateJsessionId(
      imsDio: _imsDio(),
      redirectUrl: redirectUrl,
      gid: gid,
    );
    debugPrint('[home_widget] 教务会话已静默续期');
    return fresh;
  } catch (e) {
    debugPrint('[home_widget] 教务会话续期失败: $e');
    return null;
  }
}

// ---------- 基础设施 ----------

/// 智慧江财小程序平台（wxcourse）侧 Dio：电费**免鉴权**（只要 Referer），
/// 网络服务 / 网费则用同一份 Referer + UA 换会话（与服务端按来源放行的口径一致）。
///
/// ⚠ 与 App 侧 `netFeeDioProvider` **参数逐条相同**（同一个 base、同一份 Referer），
/// 只是后台 isolate 用不了 Riverpod，所以在这里自己建一份。
Dio _wxCourseDio() {
  return createAppDio(
    baseUrl: 'https://wxcourse.jxufe.cn',
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: const DeviceProfileRepository().userAgent,
    headers: {
      'Referer':
          'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html',
      'Accept': 'application/json, text/plain, */*',
    },
  );
}

/// 教务侧 Dio（jwxt）：GBK 解码 + 超时，无拦截器（后台自己处理会话失效）。
Dio _imsDio() {
  final ua = const DeviceProfileRepository().userAgent;
  return createAppDio(
    baseUrl: 'https://jwxt.jxufe.edu.cn',
    followRedirects: false,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: ua,
    headers: {
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'zh-CN,zh;q=0.9',
      'Referer': 'http://ehall.jxufe.edu.cn/',
    },
    // 后台 isolate 里字节可能被截断：宁可留替换字符，也不要为坏字节判失败。
    responseDecoder: gbkAwareResponseDecoder(allowMalformed: true),
  );
}

/// CAS 侧 Dio（ssl）：仅用于拿 IMS 重定向 URL。
Dio _casDio() => createAppDio(
  baseUrl: 'https://ssl.jxufe.edu.cn',
  followRedirects: false,
  connectTimeout: const Duration(seconds: 10),
  receiveTimeout: const Duration(seconds: 20),
  userAgent: const DeviceProfileRepository().userAgent,
);

/// 综合管理平台（ssp）侧 Dio：只给「志愿时长」预警用。
///
/// ⚠ 与 App 侧 `sspDioProvider` **参数逐条相同**（同一个 base、同样的接受头、
/// 不跟随重定向 —— 换证那两步要靠 `Location` 头）。后台 isolate 用不了 Riverpod，
/// 所以在这里自己建一份；**别在这里加 Cookie 默认头**（会话由调用方显式传）。
Dio _sspDio() => createAppDio(
  baseUrl: 'http://ssp.jxufe.edu.cn',
  connectTimeout: const Duration(seconds: 15),
  receiveTimeout: const Duration(seconds: 30),
  followRedirects: false,
  userAgent: const DeviceProfileRepository().userAgent,
  headers: {
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,'
        'image/avif,image/webp,image/apng,*/*;q=0.8,'
        'application/signed-exchange;v=b3;q=0.7',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8,en-GB;q=0.7,en-US;q=0.6',
  },
);

/// 读取已有快照：失败时若桌面已有可用数据（state=ok）则保留，
/// 避免一次网络抖动把好数据覆盖成「获取失败」。
Future<void> _pushErrorUnlessStale(
  HomeWidgetMetric metric,
  String message,
  String accent,
) async {
  final store = await HomeWidgetBridge.readStore();
  final existing = HomeWidgetSnapshot.decode(store[metric.key] as String?);
  if (existing != null && existing.state == HomeWidgetState.ok) {
    debugPrint('[home_widget] 保留上次成功的数据（${metric.key}）');
    return;
  }
  await HomeWidgetBridge.updateSnapshot(
    HomeWidgetSnapshot(
      metric: metric,
      label: metric.defaultLabel,
      value: '',
      unit: '',
      sub1: '',
      sub2: HomeWidgetSnapshot.updatedLabel(DateTime.now()),
      state: HomeWidgetState.error,
      message: message,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      accent: accent,
    ),
  );
}

Map<String, Object?> _decodeMap(Object? raw) {
  if (raw is! String || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
  } catch (e) {
    debugPrint('[home_widget] 认证快照解析失败: $e');
  }
  return const {};
}
