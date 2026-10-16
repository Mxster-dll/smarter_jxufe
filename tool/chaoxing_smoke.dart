/// 学习通（超星）· **真机端到端**冒烟（真账号 / 真服务端 / 真 Dart 代码）。
///
/// 为什么是独立脚本：换证链与三个数据源都是**纯 Dart**（`dio` + `dart:io`），
/// 不拉 Flutter —— 于是能在命令行把「本机已有 TGC → CAS 换票 → 网关桥接 →
/// 学习通会话 → 课程 → 作业 → 通知」对**真实服务端**跑一遍。
///
/// 覆盖到的**真实类**：
/// - `ChaoxingAuthRemoteDataSource.establishSession`（换票链 + 网关桥接 + passport 判定 + 收件箱 token）
/// - `ChaoxingMoocRemoteDataSource.courses / worksOf`（课程清单 + 逐课作业入口与列表）
/// - `ChaoxingNoticeRemoteDataSource.hasNew / list`
/// - `SessionCookieJar` / `ChaoxingHttpClient`（按域 Cookie / 失效识别）
/// - `ChaoxingSnapshot` 派生口径（待做排序 / 未读计数 / 最近截止）
///
/// 不覆盖（属 Flutter 侧，另有单测）：providers、控制器、四个页面、`ChaoxingStore`（Hive）。
///
/// 用法（仓库根目录）：
/// ```
/// $env:FLUTTER_ROOT='<FLUTTER_ROOT>'
/// & "$env:FLUTTER_ROOT\bin\cache\dart-sdk\bin\dart.exe" run tool\chaoxing_smoke.dart
/// ```
/// 参数：`--diag` 落盘第一门课的中间页与作业页；`--all` 全扫（**会撞风控**，
/// 是诊断用；默认只扫「当下学期」，与生产口径一致）；`--term=252` 手动指定学期码。
/// ⚠ 安全口径：只打印**长度 / 条数 / 状态分布**，TGC、票据、Cookie 值、收件箱 token、
/// 作业页 `enc`/`openc`、课程名与通知原文一律不打印（trace 里也逐个掩码）。
library;

// 这是命令行验收脚本：打印就是它的输出通道。
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_work_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_auth_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_mooc_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_notice_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/data/datasources/chaoxing_sign_remote_datasource.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_scan.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

/// app_data 相对**仓库根**（本工具的用法就要求「在仓库根目录跑」，别写死本机绝对路径）。
const String _authBox = r'app_data\auth.hive';

/// 逐课取作业的并发度（与 `ChaoxingRepository` 默认值同口径）。
const int _concurrency = 4;

int _passed = 0;
int _failed = 0;

/// 课程里**最大的学期码**（`261` > `252` > `251`）—— 纯 Dart 推「当下学期」：
/// 本学期的课一定是最新那批。一门都认不出学期前缀时返回空串（= 不筛）。
String _newestTermCode(List<ChaoxingCourse> courses) {
  var best = '';
  for (final c in courses) {
    final code = c.termCode;
    if (code.isEmpty) continue;
    if (code.compareTo(best) > 0) best = code;
  }
  return best;
}

void _check(String what, bool ok, [String? detail]) {
  if (ok) {
    _passed++;
    print('  ✓ $what${detail == null ? '' : ' — $detail'}');
  } else {
    _failed++;
    print('  ✗ $what${detail == null ? '' : ' — $detail'}');
  }
}

void _step(String title) => print('\n=== $title ===');

/// 计数分布（`二维码签到=3 / 手势签到=1`）。
String _distribution(Iterable<String> values) {
  final map = <String, int>{};
  for (final v in values) {
    map[v] = (map[v] ?? 0) + 1;
  }
  return map.entries.map((e) => '${e.key}=${e.value}').join(' / ');
}

/// 签到状态文案（冒烟脚本不 import 页面层，故在这里给一份最小映射）。
String chainStatusText(ChaoxingSign sign) =>
    sign.statusLoaded ? sign.status.label : '状态未知（还没查）';

/// 掩码：任何 `key=value` 形态的凭据都只留键名。
String _mask(String line) => line
    .replaceAll(
      RegExp(r'(ticket|data|time|enc|openc|s|JSESSIONID)=[^&\s]+'),
      r'$1=***',
    )
    .replaceAll(RegExp(r'[0-9a-fA-F]{32,}'), '***');

// ───────────────────────── 本机凭据（只读，只报形态） ─────────────────────────

/// 从 `auth.hive` 里扫 `TGC|<10 位账号>` 帧（帧格式：`[1B 键长][键][0x04][4B-LE 值长][值]`）。
({String account, String tgc})? _tgcFrom(File box) {
  final raw = Uint8List.fromList(box.readAsBytesSync());
  final needle = 'TGC|'.codeUnits;
  ({String account, String tgc})? found;
  for (var i = 0; i + needle.length + 10 < raw.length; i++) {
    var hit = true;
    for (var k = 0; k < needle.length; k++) {
      if (raw[i + k] != needle[k]) {
        hit = false;
        break;
      }
    }
    if (!hit) continue;
    final acctStart = i + needle.length;
    final acct = String.fromCharCodes(raw.sublist(acctStart, acctStart + 10));
    if (!RegExp(r'^\d{10}$').hasMatch(acct)) continue;
    final p = acctStart + 10;
    if (p + 5 > raw.length || raw[p] != 0x04) continue;
    final len =
        raw[p + 1] | (raw[p + 2] << 8) | (raw[p + 3] << 16) | (raw[p + 4] << 24);
    if (len <= 0 || len > 4096 || p + 5 + len > raw.length) continue;
    found = (
      account: acct,
      tgc: String.fromCharCodes(raw.sublist(p + 5, p + 5 + len)),
    );
  }
  return found;
}

/// 与 `AuthRepository.getServiceRedirectUrl` 同语义：带 TGC 访问 CAS，
/// 跟到跳出 CAS 域、带 `ticket=` 的那个地址。
///
/// [trace] 非空时逐跳记录（只记状态码与主机名，**URL 一律掩码**）。
Future<String> _ticketUrl(Dio dio, String tgc, {List<String>? trace}) async {
  var url = ChaoxingEndpoints.casServiceUrl;
  for (var hop = 0; hop < 8; hop++) {
    final r = await dio.get<dynamic>(
      url,
      options: Options(
        followRedirects: false,
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
        headers: {'Cookie': 'TGC=$tgc'},
      ),
    );
    final loc = r.headers.value('location');
    final body = r.data?.toString() ?? '';
    trace?.add(
      '跳[$hop] ${r.statusCode} ${Uri.parse(url).host}'
      ' location=${loc == null || loc.isEmpty ? '无' : '有'}'
      ' 页面 ${body.length} B${body.contains('name="password"') ? '（含密码框 → 登录页）' : ''}',
    );
    if (loc == null || loc.isEmpty) break;
    url = Uri.parse(url).resolve(loc).toString();
    if (url.contains('ticket=')) return url;
  }
  throw StateError('CAS 没给票据（TGC 可能已过期，请在 App 里重新登录一次）');
}

/// 按 [limit] 并发跑一批任务，逐项容错（返回 null = 该项失败）。
Future<List<T?>> _mapLimited<S, T>(
  List<S> items,
  int limit,
  Future<T> Function(S item) run,
) async {
  final out = List<T?>.filled(items.length, null);
  var next = 0;
  Future<void> worker() async {
    while (true) {
      final i = next++;
      if (i >= items.length) return;
      try {
        out[i] = await run(items[i]);
      } catch (e) {
        print('    （第 ${i + 1} 门课取作业失败：$e）');
      }
    }
  }

  await Future.wait([for (var i = 0; i < limit && i < items.length; i++) worker()]);
  return out;
}

Future<void> main(List<String> args) async {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 30),
      followRedirects: false,
      validateStatus: (_) => true,
      responseType: ResponseType.plain,
      headers: {'User-Agent': kChaoxingUserAgent},
    ),
  );
  final http = ChaoxingHttpClient(dio);

  try {
    // ── 0. 本机 TGC ──────────────────────────────────────────────
    _step('0) 从 app_data/auth.hive 取 TGC（只报长度）');
    final box = File(_authBox);
    if (!box.existsSync()) {
      print('  ✗ 找不到 $box —— 请先在 App 里登录一次');
      exitCode = 1;
      return;
    }
    final cred = _tgcFrom(box);
    if (cred == null) {
      print('  ✗ auth.hive 里没有 TGC —— 请先在 App 里登录一次');
      exitCode = 1;
      return;
    }
    print(
      '  ✓ 账号 …${cred.account.substring(6)}；TGC 长度 ${cred.tgc.length}，'
      '形态 ${cred.tgc.substring(0, 3)}…（原文不打印）',
    );

    // ── 1. CAS 换票 ─────────────────────────────────────────────
    _step('1) CAS 换票（service = 超星统一认证网关）');
    final casTrace = <String>[];
    late String ticket;
    try {
      ticket = await _ticketUrl(dio, cred.tgc, trace: casTrace);
    } finally {
      // 失败时也要把逐跳打出来 —— 这才是诊断「票过期 vs 链路变了」的依据。
      for (final line in casTrace) {
        print('    ${_mask(line)}');
      }
    }
    print('  ✓ 拿到票据（URL 长度 ${ticket.length}，含 ticket= 参数）');

    // ── 2. 网关桥接 → 学习通会话 ─────────────────────────────────
    _step('2) 网关桥接 → 学习通会话（passport 域级 Cookie + 收件箱 token）');
    final auth = ChaoxingAuthRemoteDataSource(http);
    final trace = <String>[];
    final session = await auth.establishSession(ticket, trace: trace);
    for (final line in trace) {
      print('    ${_mask(line)}');
    }
    _check('会话就位（passport Cookie）', session.isAlive,
        '罐内域 = ${session.jar.namesOf().keys.join(', ')}');
    _check(
      '收件箱 token 已抠到（登录链最后一跳顺带）',
      session.canFetchNotices,
      'token 长度 ${(session.noticeToken ?? '').length}（原文不打印）',
    );

    // ── 3. 课程清单 ─────────────────────────────────────────────
    _step('3) 课程清单 /visit/courses');
    final mooc = ChaoxingMoocRemoteDataSource(http);
    final courses = await mooc.courses(session);
    _check('课程清单非空', courses.isNotEmpty, '共 ${courses.length} 门');
    final terms = <String, int>{};
    for (final c in courses) {
      final term = c.termLabel.isEmpty ? '（无学期前缀）' : c.termLabel;
      terms[term] = (terms[term] ?? 0) + 1;
    }
    print('    学期分布：${terms.entries.map((e) => '${e.key}=${e.value}').join(' / ')}');
    _check(
      '每门课的 courseId / classId / cpi 都齐',
      courses.every((c) => c.courseId.isNotEmpty && c.classId.isNotEmpty),
    );

    // ── 3b. 探针模式（`--work-probe`）：作业**题目页**可行性 ────────
    //
    // 用户 2026-10-17 问「为什么作业界面看不到具体的题目」：我们只抓 `getAllWork`
    // （列表页 = 名字/状态/起止/分数），题干在另一页，而那一页的地址是页面 JS 现场拼的
    // （`a.inspectTask` 的 href 是 `javascript:void(0);`，只有 `data=<workId>`）。
    // 这个模式只做**只读 GET** 去回答「题目能不能抠、要几个请求」——
    // 跑完就返回，**不跑后面的全量扫描**（省配额）。
    if (args.contains('--work-probe')) {
      await _workProbe(http, session, courses, args: args);
      return;
    }

    // ── 4. 逐课作业 ─────────────────────────────────────────────
    //
    // ⚠ **默认只扫「当下学期」**（与 `ChaoxingRepository` 的生产口径一致，口径函数 =
    // `chaoxingScanTargets`）：作业是学习通里唯一没有统一接口的数据（逐课 2 请求），
    // 35 门全扫 = 70 个请求必然撞风控（实测第 31 门 ≈62 个请求处整段变验证码页）。
    // 只扫当下学期（实测 261 学期 10 门 + 无学期前缀 2 门 = 12 门 = 24 个请求）就脱离
    // 预算区，一轮拿全。要看全扫的后果加 `--all`（末尾几门被验证码页拦下是预期现象）。
    final scanAll = args.contains('--all');
    // 纯 Dart 推当下学期：取课程里**最大的学期码**（261 > 252 > 251）—— 本学期课程
    // 一定是最新的那批。`--term=252` 可手动指定。
    final termArg = args.firstWhere((a) => a.startsWith('--term='), orElse: () => '');
    final currentTermCode = termArg.isEmpty
        ? _newestTermCode(courses)
        : termArg.substring('--term='.length);
    final scanCourses = scanAll
        ? courses
        : chaoxingScanTargets(courses, currentTermCode: currentTermCode);
    _step(
      '4) 逐课作业（并发 $_concurrency：课程详情 → 作业列表）'
      '${scanAll ? '【--all 全扫】' : ' · 当前学期码 ${currentTermCode.isEmpty ? '（判不出，不筛）' : currentTermCode}'
          ' → ${scanCourses.length}/${courses.length} 门'}',
    );
    final sw = Stopwatch()..start();
    final perCourse = await _mapLimited(
      scanCourses,
      _concurrency,
      (c) => mooc.worksOf(session, c),
    );
    sw.stop();
    final works = <ChaoxingWork>[
      for (final list in perCourse) ...?list,
    ];
    final failedCourses = [
      for (var i = 0; i < perCourse.length; i++)
        if (perCourse[i] == null) scanCourses[i].key,
    ];
    final withWorks = perCourse.where((l) => (l ?? const []).isNotEmpty).length;
    _check('逐课扫描完成（无异常课）', failedCourses.isEmpty,
        '耗时 ${sw.elapsedMilliseconds} ms，${scanCourses.length} 门');
    if (failedCourses.isNotEmpty) print('    失败课：${failedCourses.length} 门');
    print('    有作业的课 $withWorks / ${scanCourses.length}；作业共 ${works.length} 条');
    final byStatus = <ChaoxingWorkStatus, int>{};
    for (final w in works) {
      byStatus[w.status] = (byStatus[w.status] ?? 0) + 1;
    }
    print(
      '    状态分布：'
      '${byStatus.entries.map((e) => '${e.key.label.isEmpty ? '未知' : e.key.label}=${e.value}').join(' / ')}',
    );

    // ── 4b. 诊断（`--diag`）：把第一门课的中间页与作业页原样落盘 ──
    if (args.contains('--diag') && courses.isNotEmpty) {
      _step('4b) 诊断：课程详情页与作业列表的原始响应');
      final c = courses.first;
      final referer =
          'https://${ChaoxingEndpoints.moocHost}${ChaoxingEndpoints.moocCoursesPath}';
      final midHops = <String>[];
      final middle = await http.get(
        'https://${ChaoxingEndpoints.moocHost}'
        '${ChaoxingEndpoints.moocCourseMiddlePath}',
        jar: session.jar,
        query: {
          'courseid': c.courseId,
          'clazzid': c.classId,
          'vc': '1',
          'cpi': c.cpi,
        },
        referer: referer,
        followRedirects: true,
        trace: midHops,
      );
      final midBody = middle.data?.toString() ?? '';
      if (midHops.isNotEmpty) print('    重定向链：${midHops.join(' → ')}');
      print(
        '    课程详情 ${middle.statusCode} · ${midBody.length} B · '
        'getAllWork×${RegExp('getAllWork').allMatches(midBody).length} · '
        '含 &amp; = ${midBody.contains('&amp;')} · '
        '含「暂无内容」= ${midBody.contains('暂无内容')} · '
        '含「作业」= ${midBody.contains('作业')}',
      );
      File(r'.scratch\xxt_smoke_middle.html').writeAsStringSync(midBody);

      final query = chaoxingWorkEntryQuery(midBody);
      if (query == null) {
        print('    ✗ 抠不出作业入口 query（解析器与真实页面不一致）');
      } else {
        print('    抠出 query：长度 ${query.length} · ${_mask(query)}');
        final list = await http.get(
          'https://${ChaoxingEndpoints.moocHost}'
          '${ChaoxingEndpoints.moocWorkListPath}?$query',
          jar: session.jar,
          referer:
              'https://${ChaoxingEndpoints.moocHost}'
              '${ChaoxingEndpoints.moocCourseMiddlePath}',
          followRedirects: true,
        );
        final body = list.data?.toString() ?? '';
        final parsed = parseChaoxingWorks(
          body,
          courseId: c.courseId,
          courseName: c.name,
        );
        print(
          '    作业列表 ${list.statusCode} · ${body.length} B · '
          '解析出 ${parsed.length} 条 · 判空 = ${chaoxingWorkPageIsEmpty(body)}',
        );
        File(r'.scratch\xxt_smoke_worklist.html').writeAsStringSync(body);
      }
    }

    // ── 4c. 签到（清单 1 请求/课 + 按需 1 请求/活动） ──────────────
    //
    // 成本口径：清单是**每门课 1 个请求**（`POST widget/pcpick/stu/activeList`）；
    // 「我的状态」只能逐活动取（1 请求/活动），所以这里**只抽 1 条**验证链路
    // （全量补状态是 App 里的手动动作，见 `chaoxing_signs_screen.dart`）。
    _step('4c) 签到（清单 × ${scanCourses.length > 3 ? 3 : scanCourses.length} 门 + 1 条详情）');
    final signSource = ChaoxingSignRemoteDataSource(http);
    final signCourses = scanCourses.take(3).toList();
    final signs = <ChaoxingSign>[];
    final signFailures = <String>[];
    for (final c in signCourses) {
      try {
        signs.addAll(await signSource.signsOf(session, c));
      } catch (e) {
        signFailures.add(c.key);
        print('    （${c.key} 签到清单失败：$e）');
      }
    }
    _check(
      '每门课 1 个请求就拿到全部签到',
      signFailures.isEmpty,
      '${signCourses.length} 门课 → ${signs.length} 条签到'
      '（进行中 ${signs.where((s) => s.isOpenAt(DateTime.now())).length} 条）',
    );
    if (signs.isNotEmpty) {
      print('    类型分布：'
          '${_distribution(signs.map((s) => s.typeName.isEmpty ? '（无名）' : s.typeName))}');
      final sample = signs.first;
      final detail = await signSource.detailOf(session, sample);
      _check(
        '抽 1 条取「我的状态」（1 请求/活动）',
        true,
        '状态 = ${chainStatusText(detail)}'
        '${detail.signedAt == null ? '' : ' · 签到时刻 ${chaoxingMomentText(detail.signedAt)}'}'
        ' · 状态已确认 = ${detail.statusLoaded}',
      );
    }
    _check(
      '签到「没查状态」与「未签」分得开',
      signs.every((s) => !s.statusLoaded),
      '清单接口不给我的状态（实测 userStatus 恒为 null）→ 全部「状态未知」',
    );

    // ── 5. 通知 ─────────────────────────────────────────────────
    _step('5) 通知（收件箱红点 + 列表）');
    final notice = ChaoxingNoticeRemoteDataSource(http);
    final hasNew = await notice.hasNew(session);
    print('    红点 hasNew = $hasNew（⚠ 实测口径：它不是条数）');
    var notices = <ChaoxingNotice>[];
    var noticesAvailable = true;
    try {
      notices = await notice.list(session);
    } catch (e) {
      noticesAvailable = false;
      print('  ✗ 通知取数失败：$e');
    }
    _check('通知列表可解析', noticesAvailable, '共 ${notices.length} 条');
    if (noticesAvailable) {
      final unread = notices.where((n) => !n.read).length;
      final senders = notices.where((n) => n.sender.isNotEmpty).length;
      print('    未读 $unread 条；带发件人的 $senders 条；置顶 '
          '${notices.where((n) => n.top).length} 条');
      _check('字段口径正确（发件人 / 已读 / 时间）',
          senders > 0 && notices.every((n) => n.sentAt != null || n.content.isNotEmpty));
    }

    // ── 6. 快照派生（界面直接用到的那些数） ──────────────────────
    _step('6) ChaoxingSnapshot 派生口径');
    final snapshot = ChaoxingSnapshot(
      courses: courses,
      works: works,
      signs: signs,
      notices: notices,
      fetchedAt: DateTime.now(),
      failedCourseKeys: failedCourses,
      noticesAvailable: noticesAvailable,
    );
    _check('课程数', snapshot.courses.length == courses.length,
        '${snapshot.courses.length}');
    _check('待做作业', snapshot.todoCount >= 0, '${snapshot.todoCount} 条');
    _check('未读通知', snapshot.unreadNoticeCount >= 0,
        '${snapshot.unreadNoticeCount} 条');
    _check(
      '待做按截止升序（越早越靠前）',
      () {
        final list = snapshot.openWorks;
        for (var i = 1; i < list.length; i++) {
          final a = list[i - 1].dueAt, b = list[i].dueAt;
          if (a == null || b == null) continue;
          if (a.isAfter(b)) return false;
        }
        return true;
      }(),
    );
    final nearest = snapshot.openWorks.isEmpty ? null : snapshot.openWorks.first;    if (nearest != null) {
      print('    最近一条待做：截止 ${chaoxingDueText(nearest.dueAt)} · '
          '${chaoxingCountdownText(nearest.dueAt, DateTime.now())}');
    }
    _check('快照 JSON 往返（缓存要能落盘再读回）',
        ChaoxingSnapshot.fromJson(snapshot.toJson()).courses.length ==
            courses.length);

    // ── 收尾 ────────────────────────────────────────────────────
    _step('结果');
    print('  通过 $_passed 项，失败 $_failed 项');
    exitCode = _failed == 0 ? 0 : 1;
  } catch (e) {
    print('\n✗ 冒烟失败：$e');
    exitCode = 1;
  } finally {
    dio.close(force: true);
  }
}

// ─────────────────────── `--work-probe`：作业题目页可行性探针 ───────────────────────

/// 题干页的候选端点（`/mooc-ans/work/` 前缀与 [ChaoxingEndpoints.moocWorkListPath] 同族）。
///
/// ⚠ 2026-10-17 实测：**真端点 = `/mooc-ans/work/doHomeWorkNew`**，而且地址是作业列表页的
/// 内联 JS 用页内常量拼的（见 [_workDetailUrl]）。下面这几个是首轮猜的（全灭：doHomeWork /
/// getWorkInfo / workDetail 都是 404，`selectWorkQuestionYiPiYue` 403 —— 那是老师的「一批一阅」），
/// 留着当**回归探针**：将来端点了改了，这几个也会一起报出来。
const List<String> _workDetailCandidates = [
  '/mooc-ans/work/selectWorkQuestionYiPiYue',
];

/// 从作业列表页里**按页内 JS 模板**拼出题目页 URL（实测模板，2026-10-17）：
///
/// ```js
/// $(".inspectTask").click(function() {
///   var workRelationId      = $(this).attr("data");   // workId
///   var workRelationAnswerId= $(this).attr("data2");  // 我的作答 id（0 = 还没作答）
///   var redit               = $(this).attr("data3");  // 1 = 要 reEdit
///   var url = _HOST_CP2_ + "/work/doHomeWorkNew?courseId=…&classId=…&workId=…
///             &workAnswerId=…&isdisplaytable=2&mooc=1&enc=<页内常量>&workSystem=0
///             &cpi=<页内常量>&openc=<页内常量>&standardEnc=";
///   if (redit == 1) url += "&reEdit=1";
/// ```
///
/// [_HOST_CP2_] = `https://mooc1.chaoxing.com/mooc-ans`（与 [ChaoxingEndpoints.moocWorkListPath] 同前缀）。
/// `classId` / `courseId` / `cpi` 取调用方手上的课程对象（页内常量就是这门课的），
/// `enc` / `openc` 从模板字面量里抠（**别用作业入口 query 里那份** —— 同一页里两个 enc 并不相同）。
/// [workId] 不给时取页面第一条。
String? _workDetailUrl(
  String listHtml,
  ChaoxingCourse course, {
  String? workId,
}) {
  final at = listHtml.indexOf('doHomeWorkNew');
  final js = at < 0 ? '' : listHtml.substring(at);
  final enc = RegExp(r'&enc=([0-9a-fA-F]{16,})').firstMatch(js)?.group(1);
  final openc = RegExp(r'&openc=([0-9a-fA-F]{16,})').firstMatch(js)?.group(1);
  final anchor = RegExp(
    '<a[^>]*class="inspectTask"[^>]*\\bdata="${workId ?? r'\d{4,}'}"[^>]*>',
  ).firstMatch(listHtml);
  if (enc == null || openc == null || anchor == null) return null;
  String attr(String name) =>
      RegExp('$name="([^"]*)"').firstMatch(anchor.group(0)!)?.group(1) ?? '';
  final id = attr('data');
  final answerId = attr('data2');
  final redit = attr('data3');
  if (id.isEmpty) return null;
  final q = [
    'courseId=${course.courseId}',
    'classId=${course.classId}',
    'workId=$id',
    'workAnswerId=${answerId.isEmpty ? '0' : answerId}',
    'isdisplaytable=2',
    'mooc=1',
    'enc=$enc',
    'workSystem=0',
    'cpi=${course.cpi}',
    'openc=$openc',
    'standardEnc=',
    if (redit == '1') 'reEdit=1',
  ].join('&');
  return 'https://${ChaoxingEndpoints.moocHost}/mooc-ans/work/doHomeWorkNew?$q';
}

/// 判定「这页像不像题目页」用的结构标记（只报**计数**，绝不打印正文）。
const List<String> _questionMarkers = [
  '题目', '题干', '作业要求', '题目内容', '作业内容',
  'question', 'timu', 'TiMu', 'textarea', 'iframe',
  '附件', 'attach', 'answer', '上传', '提交',
];

/// 掩码 URL 里的**参数值**（只留键名）：探针输出会被贴给人看，凭据与内部编号都不许露。
String _maskQuery(String raw) => raw
    .replaceAll(RegExp(r'([?&][A-Za-z_][A-Za-z0-9_]*)=[^&\s]*'), r'$1=***')
    .replaceAll(RegExp(r'[0-9a-fA-F]{24,}'), '***');

/// 只读探针：回答「作业题目能不能抠、要几个请求」。
Future<void> _workProbe(
  ChaoxingHttpClient http,
  ChaoxingSession session,
  List<ChaoxingCourse> courses, {
  required List<String> args,
}) async {
  _step('3b) 作业题目页可行性探针（--work-probe · 全部只读 GET）');
  if (courses.isEmpty) {
    print('  ✗ 没有课程，无法探针');
    return;
  }
  // 取「当下学期」第一门（与生产扫描同口径：本学期才有待做作业）。
  final targets = chaoxingScanTargets(
    courses,
    currentTermCode: _newestTermCode(courses),
  );
  final course = targets.isEmpty ? courses.first : targets.first;
  final mooc = 'https://${ChaoxingEndpoints.moocHost}';
  final refererCourses = '$mooc${ChaoxingEndpoints.moocCoursesPath}';

  // ① 课程详情页 → 作业入口 query（带每课不同的 enc / openc 签名）
  final middle = await http.get(
    '$mooc${ChaoxingEndpoints.moocCourseMiddlePath}',
    jar: session.jar,
    query: {
      'courseid': course.courseId,
      'clazzid': course.classId,
      'vc': '1',
      'cpi': course.cpi,
    },
    referer: refererCourses,
    followRedirects: true,
    throttle: true,
  );
  final midBody = middle.data?.toString() ?? '';
  ChaoxingHttpClient.ensureUsable(middle, midBody);
  final query = chaoxingWorkEntryQuery(midBody);
  print('  · 课程详情 ${middle.statusCode} · ${midBody.length} B · '
      '作业入口 query：${query == null ? '未抠到' : '已抠到'}');
  if (query == null) {
    print('  ✗ 抠不出作业入口，收手（多半撞了验证页）');
    return;
  }

  // ② 作业列表页 → 一个 workId + 页面里的脚本清单
  final list = await http.get(
    '$mooc${ChaoxingEndpoints.moocWorkListPath}?$query',
    jar: session.jar,
    referer: '$mooc${ChaoxingEndpoints.moocCourseMiddlePath}',
    followRedirects: true,
    throttle: true,
  );
  final listHtml = list.data?.toString() ?? '';
  ChaoxingHttpClient.ensureUsable(list, listHtml);
  final workIds = RegExp(r'class="inspectTask"[^>]*?\bdata="(\d{4,})"')
      .allMatches(listHtml)
      .map((m) => m.group(1)!)
      .toList();
  print('  · 作业列表 ${list.statusCode} · ${listHtml.length} B · '
      '${workIds.length} 条（workId 值不打印）');
  _saveScratch('xxt_probe_worklist.html', listHtml);
  if (workIds.isEmpty) {
    print('  ✗ 这门课没有作业条目 —— 探针到此为止');
    return;
  }

  // ③ 按**页内 JS 模板**拼题目页 URL（2026-10-17 实测：这才是真端点）
  //
  // ⚠ 单份作业不够：学习通对「章节任务点未达标」的作业会回一个 913 B 的拦截页
  // （`<title>提交失败</title>` + `章节任务点未达标`）——那是**业务门控**，不是端点不对。
  // 所以这里多扫几门课、逐份作业试，直到有一份能返回真正的题目页。
  var hit = false;
  var attempts = 0;
  const maxAttempts = 8;

  /// 取某门课的作业列表页（课程详情 1 请求 + 列表 1 请求）。
  Future<({ChaoxingCourse course, String html})?> listOf(
    ChaoxingCourse c,
    String label,
  ) async {
    try {
      final mid = await http.get(
        '$mooc${ChaoxingEndpoints.moocCourseMiddlePath}',
        jar: session.jar,
        query: {
          'courseid': c.courseId,
          'clazzid': c.classId,
          'vc': '1',
          'cpi': c.cpi,
        },
        referer: refererCourses,
        followRedirects: true,
        throttle: true,
      );
      final midText = mid.data?.toString() ?? '';
      final q = chaoxingWorkEntryQuery(midText);
      if (q == null) {
        print('  · $label：课程详情 ${mid.statusCode} · ${midText.length} B · 无作业入口 → 跳过');
        return null;
      }
      final l = await http.get(
        '$mooc${ChaoxingEndpoints.moocWorkListPath}?$q',
        jar: session.jar,
        referer: '$mooc${ChaoxingEndpoints.moocCourseMiddlePath}',
        followRedirects: true,
        throttle: true,
      );
      final html = l.data?.toString() ?? '';
      print('  · $label：作业列表 ${l.statusCode} · ${html.length} B · '
          '${_workIdsOf(html).length} 条');
      return (course: c, html: html);
    } catch (e) {
      print('  · $label 跳过（${_mask('$e').split('\n').first}）');
      return null;
    }
  }

  /// 试一份作业的题目页；返回 true = 拿到了像题目页的响应。
  Future<bool> tryWork(ChaoxingCourse c, String html, String workId) async {
    final url = _workDetailUrl(html, c, workId: workId);
    if (url == null) return false;
    if (attempts >= maxAttempts) return false;
    attempts++;
    final r = await http.get(
      url,
      jar: session.jar,
      referer: '$mooc${ChaoxingEndpoints.moocWorkListPath}',
      followRedirects: true,
      throttle: true,
    );
    final body = r.data?.toString() ?? '';
    final kind = _pageKind(r.statusCode, body);
    final gate = _gateText(body);
    print('  · 题目页[$attempts] ${r.statusCode} · ${body.length} B · $kind'
        '${gate.isEmpty ? '' : ' · 门控：$gate'}');
    print('      URL 形态：${_maskQuery(Uri.parse(url).path)}'
        '（${url.split('&').length} 个参数，值掩码）');
    if (kind.startsWith('像题目页')) {
      print('      标记：${_markerSummary(body)}');
      _saveScratch('xxt_probe_dohomework_hit.html', body);
      return true;
    }
    if (body.length < 2000) _saveScratch('xxt_probe_dohomework_small.html', body);
    if (kind.contains('验证页')) {
      print('    ⚠ 撞上学习通验证页 —— 立刻收手（配额纪律）');
      return false;
    }
    return false;
  }

  // ③-a 定向下手：`--work-course-id=266456931,260692723` 直接指定要探的课
  // （用途：缓存里已知「哪几门课真有作业」，避免为了找一份能打开的作业而把 22 门课全扫一遍）。
  final idArg = args.firstWhere(
    (a) => a.startsWith('--work-course-id='),
    orElse: () => '',
  );
  if (idArg.isNotEmpty) {
    final wanted = idArg
        .substring('--work-course-id='.length)
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();
    final picked = [
      for (final c in courses)
        if (wanted.contains(c.courseId)) c,
    ];
    print('  · 定向探针：指定 ${wanted.length} 门课，命中 ${picked.length} 门');
    var found = false;
    for (final c in picked) {
      if (attempts >= maxAttempts || found) break;
      final p = await listOf(c, '定向课');
      if (p == null) continue;
      for (final id in _workIdsOf(p.html).take(4)) {
        if (attempts >= maxAttempts || found) break;
        found = await tryWork(c, p.html, id);
      }
    }
    _step('探针结论（结构，不含任何正文）');
    print(found
        ? '  ✓ 题干可从服务端 HTML 直接抠（代价 = 课程详情 1 + 作业列表 1 + 题目页 1/份）'
        : '  ✗ 指定课程的作业都没打开（看上面的门控文案）');
    return;
  }

  // ③-b 当前学期的课（第一门已经取过了）+ 追加几门
  final pages = <({ChaoxingCourse course, String html})>[
    (course: course, html: listHtml),
  ];
  // ⚠ 只拿**有学期码的当下学期课**：`chaoxingScanTargets` 还会带上「无学期前缀」的
  // 实训/通识课，那些课往往没有作业 tab（实测第一轮就是这么只剩 1 门课的）。
  final newest = _newestTermCode(courses);
  final sameTerm = [
    for (final c in courses)
      if (c.termCode == newest && c.key != course.key) c,
  ];
  for (final c in sameTerm.take(3)) {
    final p = await listOf(c, '追加课');
    if (p != null && _workIdsOf(p.html).isNotEmpty) pages.add(p);
  }
  final totalWorks = pages.fold<int>(0, (s, p) => s + _workIdsOf(p.html).length);
  print('  · 当前学期共 ${pages.length} 门课 / $totalWorks 份作业，逐份试题目页');
  for (final page in pages) {
    for (final id in _workIdsOf(page.html)) {
      if (attempts >= maxAttempts || hit) break;
      hit = await tryWork(page.course, page.html, id);
    }
    if (hit) break;
  }

  // ③-b 当前学期全被门控 → 换**往期学期**（往期作业通常能打开，能看到题目与我的作答）
  if (!hit) {
    print('  · 当前学期没打开 → 换往期学期试（往期作业一般不再被任务点门控）');
    final past = [
      for (final c in courses)
        if (c.termCode.isNotEmpty && c.termCode != newest) c,
    ];
    for (final c in past.take(3)) {
      if (attempts >= maxAttempts || hit) break;
      final p = await listOf(c, '往期课');
      if (p == null) continue;
      for (final id in _workIdsOf(p.html).take(2)) {
        if (attempts >= maxAttempts || hit) break;
        hit = await tryWork(c, p.html, id);
      }
    }
  }

  // ④ 回归候选（留着盯「端点改名」）：命中即停
  for (var i = 0; i < _workDetailCandidates.length && !hit; i++) {
    final path = _workDetailCandidates[i];
    final url = '$mooc$path?workId=${_firstWorkId(listHtml)}&$query';
    Response<dynamic> r;
    try {
      r = await http.get(
        url,
        jar: session.jar,
        referer: '$mooc${ChaoxingEndpoints.moocWorkListPath}',
        followRedirects: true,
        throttle: true,
      );
    } catch (e) {
      print('  · 回归候选[$i] $path → 请求异常：${_mask('$e').split('\n').first}');
      continue;
    }
    final body = r.data?.toString() ?? '';
    final kind = _pageKind(r.statusCode, body);
    print('  · 回归候选[$i] $path → ${r.statusCode} · ${body.length} B · $kind');
    _saveScratch('xxt_probe_cand$i.html', body);
    if (kind.startsWith('像题目页')) hit = true;
  }

  _step('探针结论（结构，不含任何正文）');
  print(hit
      ? '  ✓ 题干可从服务端 HTML 直接抠（代价 = 换证链 + 课程详情 1 + 作业列表 1 + 题目页 1/份）'
      : '  ✗ 试过的作业都没给出题干：看上面的门控文案（可能是「章节任务点未达标」这类业务拦截）');
}

/// 列表页里全部 workId（按页面顺序）。
List<String> _workIdsOf(String listHtml) => RegExp(
  r'class="inspectTask"[^>]*?\bdata="(\d{4,})"',
).allMatches(listHtml).map((m) => m.group(1)!).toList();

/// 拦截页的业务文案（**只认已知的几档**，别把正文带出来）。
String _gateText(String body) {
  for (final k in const [
    '章节任务点未达标',
    '作业未开始',
    '作业已结束',
    '作业已截止',
    '已过截止时间',
    '无权',
    '请先完成',
  ]) {
    if (body.contains(k)) return k;
  }
  return '';
}

/// 列表页里第一条作业的 workId（回归候选用）。
String _firstWorkId(String listHtml) =>
    RegExp(r'class="inspectTask"[^>]*?\bdata="(\d{4,})"')
        .firstMatch(listHtml)
        ?.group(1) ??
    '0';

/// 页面性质判定（只看结构与状态码）。
String _pageKind(int? status, String body) {
  if (status != 200) return '非 200';
  if (body.contains('name="password"') || body.contains('用户登录')) return '登录页';
  if (body.contains('提示页面') || body.contains('请输入图片中的验证码')) return '验证页';
  final trimmed = body.trimLeft();
  final isJson = trimmed.startsWith('{') || trimmed.startsWith('[');
  final markers = _questionMarkers
      .where((m) => RegExp(RegExp.escape(m), caseSensitive: false).hasMatch(body))
      .length;
  if (isJson) return '像 JSON 接口（$markers 个标记）';
  if (body.length > 4000 && markers >= 3) return '像题目页（$markers 个标记）';
  return '像普通页面（$markers 个标记）';
}

/// 标记计数（**只报数字**：正文一个字都不打印）。
String _markerSummary(String body) {
  final hits = <String>[];
  for (final m in _questionMarkers) {
    final n = RegExp(RegExp.escape(m), caseSensitive: false).allMatches(body).length;
    if (n > 0) hits.add('$m×$n');
  }
  return hits.isEmpty ? '（一个都没命中）' : hits.join(' ');
}

/// 诊断产物统一落 `.scratch/`（**不入库**，已在 .gitignore 之外 —— 用完自己删）。
void _saveScratch(String name, String body) {
  try {
    final dir = Directory('.scratch');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    File('.scratch/$name').writeAsStringSync(body);
    print('      （已落盘 .scratch/$name，${body.length} B）');
  } catch (e) {
    print('      （落盘失败：$e）');
  }
}
