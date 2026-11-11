/// 学习通 · 个人签到统计数据源（一课一GET，含个人状态）。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_sign_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';

/// 签到远端数据源。
class ChaoxingSignRemoteDataSource {
  ChaoxingSignRemoteDataSource(this._http);

  final ChaoxingHttpClient _http;

  /// 这门课的签到活动清单（进行中 + 已结束）。
  ///
  /// **空列表是合法结果**（这门课确实没签到）；区别于失败：
  /// - 非 JSON / `result != 1` / 正文是验证码页 → 抛异常（见 [ChaoxingHttpClient.ensureUsable]）；
  /// - 因此调用方**不能**把空列表当成「没取到」。
  Future<List<ChaoxingSign>> signsOf(
    ChaoxingSession session,
    ChaoxingCourse course,
  ) async {
    final uid = uidOf(session);
    if (uid.isEmpty) {
      throw ChaoxingSessionExpiredException('学习通会话缺少用户标识，无法读取签到记录');
    }
    Response<dynamic> response;
    try {
      response = await _http.get(
        'https://${ChaoxingEndpoints.signHost}${ChaoxingEndpoints.signStatisticsListPath}',
        jar: session.jar,
        query: {
          'classId': course.classId, 'courseId': course.courseId, 'puid': uid,
          'pageSize': 9999, 'denc': '', 'duid': '',
        },
        referer: signStatisticsReferer(course, uid),
        throttle: true,
      );
    } on ChaoxingSessionException {
      // Transport errors may include request URIs. Never expose UID/course/body.
      throw ChaoxingSessionException('学习通签到记录请求失败，请稍后重试');
    }
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    if (ChaoxingHttpClient.looksLikeLoginPage(body)) {
      throw ChaoxingSessionExpiredException('学习通会话已失效，无法读取签到记录');
    }
    final decoded = _decode(body);
    final data = decoded is Map ? decoded['data'] : null;
    final list = data is Map ? data['list'] : null;
    final total = data is Map ? _wholeNumber(data['total']) : null;
    final pageNum = data is Map ? _wholeNumber(data['pageNum']) : null;
    final page = data is Map ? _wholeNumber(data['page']) : null;
    final result = decoded is Map ? _wholeNumber(decoded['result']) : null;
    if ((response.statusCode ?? 0) < 200 || (response.statusCode ?? 0) >= 300 ||
        result != 1 || list is! List || total == null || total < 0 ||
        (data is Map && data.containsKey('pageNum') && (pageNum == null || pageNum < 0)) ||
        (data is Map && data.containsKey('page') && (page == null || page != 1))) {
      throw ChaoxingPageException('学习通签到统计返回了非预期内容，保留已有记录');
    }
    if ((pageNum ?? 1) > 1 || total != list.length) {
      throw ChaoxingPageException('学习通签到统计记录不完整，保留已有记录');
    }
    final signs = parseChaoxingSignStatistics(
      decoded, courseId: course.courseId, classId: course.classId,
      courseName: course.name,
    );
    if (signs.length != total) {
      throw ChaoxingPageException('学习通签到统计含无法识别的记录，保留已有记录');
    }
    return signs;
  }
  /// 单个活动的详情（**我的状态 + 签到时刻**）。
  ///
  /// 认不出状态时返回 `statusLoaded == false` 的那条（界面说「状态未知」），
  /// 不抛 —— 「查了但没认出来」不该让整页报错。
  Future<ChaoxingSign> detailOf(
    ChaoxingSession session,
    ChaoxingSign sign,
  ) async {
    final response = await _http.get(
      'https://${ChaoxingEndpoints.signHost}${ChaoxingEndpoints.signDetailPath}',
      jar: session.jar,
      query: {
        'activeId': sign.activeId,
        'classId': sign.classId,
        'courseId': sign.courseId,
      },
      referer: 'https://${ChaoxingEndpoints.signHost}'
          '${ChaoxingEndpoints.signPagePath}',
      followRedirects: true,
      throttle: true,
    );
    final body = _body(response);
    ChaoxingHttpClient.ensureUsable(response, body);
    if (body.trim().isEmpty) {
      throw ChaoxingPageException(
        '签到详情返回空页',
      );
    }
    return chaoxingSignDetailFromPage(body, base: sign);
  }

  /// 与站方个人统计页一致，只作为请求上下文，不请求该页面。
  static String signStatisticsReferer(ChaoxingCourse course, String uid) => Uri.https(
    ChaoxingEndpoints.signHost, ChaoxingEndpoints.signStatisticsPagePath, {
      'classId': course.classId, 'courseId': course.courseId, 'puid': uid,
      'denc': '', 'duid': '',
    },
  ).toString();

  static int? _wholeNumber(Object? value) {
    if (value is num) {
      return value.isFinite && value == value.roundToDouble() ? value.toInt() : null;
    }
    return int.tryParse('${value ?? ''}');
  }
  /// 活动首页 Referer（清单请求的 `Referer`，也是人工核对时的入口地址）。
  static String signPageReferer(ChaoxingCourse course) =>
      'https://${ChaoxingEndpoints.signHost}${ChaoxingEndpoints.signPagePath}'
      '?courseId=${course.courseId}&jclassId=${course.classId}';

  /// 罐里的 `_uid`（学生 uid）—— 清单接口的 `puid` 就是它（实测两者逐字相同）。
  static String uidOf(ChaoxingSession session) {
    final header = session.jar.headerFor(ChaoxingEndpoints.signHost);
    for (final name in const ['_uid', 'UID', 'uid']) {
      final m = RegExp('(?:^|; )${RegExp.escape(name)}=([^;]+)').firstMatch(header);
      final value = m?.group(1)?.trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  static String _body(Response<dynamic> response) =>
      response.data?.toString() ?? '';

  /// 正文 → JSON（不是 JSON 就给 null，由调用方判「非预期内容」）。
  static Object? _decode(String body) {
    final t = body.trimLeft();
    if (!t.startsWith('{') && !t.startsWith('[')) return null;
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }
}
