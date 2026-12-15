/// 畅想之星「经典阅读」平台域模型（m.cxstar.com）。
///
/// 数据口径（逆向实测，见 reverse_engineering/畅想之星接口.md）：
/// - `GET /api/user/readsummary` → 阅读本数 readCount、读完 finishCount、
///   总阅读时长 readMinutes（分钟）、今日 todayReadMinutes（分钟）。
/// - `GET /api/user/readings?page=N` / `GET /api/user/GetReadTJ` → 逐书阅读记录。
/// - 会话：`POST /api/auth/ip_login` 免密（校园网 IP → 全校公用号 `IP用户`），
///   或个人 JWT（学校统一身份认证换取，`Authorization: Bearer <JWT>`）。
library;

import 'package:smarter_jxufe/core/errors/app_exception.dart';

import 'cxstar_book_report.dart';
import 'cxstar_duration.dart';
import 'cxstar_json.dart';

export 'cxstar_duration.dart' show cxstarDurationText;

final _cxstarResourceId = RegExp(r'^[A-Za-z0-9_-]+$');

bool isCxstarResourceId(String value) => _cxstarResourceId.hasMatch(value);

/// 畅想之星接口异常（message 直接可展示）。
class CxstarApiException extends AppException {

  const CxstarApiException(super.message);
}

/// 当前畅想之星会话。
class CxstarSession {
  final String token;

  /// true = 由校园网 IP 免密登录（全校公用账号，非个人）。
  final bool fromIpLogin;

  const CxstarSession({required this.token, this.fromIpLogin = false});
}

/// 页面数据的会话来源（三档，界面必须据此标注）。
enum CxstarSessionSource {
  /// 学校统一身份认证换来的个人会话（按账号持久化，24h）。
  unifiedAuth('统一身份认证', '个人账号 · 你的阅读数据'),

  /// 用户手工粘贴的个人令牌（高级回退）。
  manualToken('手工令牌', '个人账号 · 手工配置的令牌'),

  /// 校园网 IP 免密登录的公用账号（全校聚合）。
  ipShared('校园网公用账号', '校园网公用账号 · 全校聚合数据');

  const CxstarSessionSource(this.label, this.description);

  final String label;
  final String description;

  /// 是否为个人数据（仅 [ipShared] 不是）。
  bool get isPersonal => this != CxstarSessionSource.ipShared;
}

/// 账号信息（`GET /api/user`）。
class CxstarUser {
  final String userId;
  final String userName;
  final String realName;
  final String schoolName;

  /// 机构号（= 阅读器接口的 `pinst`，如江西财经大学 `1cdceffd0000020bce`）。
  final String schoolId;

  const CxstarUser({
    this.userId = '',
    this.userName = '',
    this.realName = '',
    this.schoolName = '',
    this.schoolId = '',
  });

  /// 校园网 IP 免密登录得到的公用账号（数据为全校聚合）。
  bool get isSharedIpAccount =>
      userName.toUpperCase().startsWith('IPUSER') || realName == 'IP用户';

  String get displayName {
    if (realName.isNotEmpty) return realName;
    if (userName.isNotEmpty) return userName;
    return '未知账号';
  }

  factory CxstarUser.fromJson(Map<String, dynamic> json) => CxstarUser(
        userId: '${json['userId'] ?? ''}',
        userName: '${json['userName'] ?? ''}',
        realName: '${json['realName'] ?? ''}',
        schoolName: '${json['schoolName'] ?? ''}',
        schoolId: '${json['schoolId'] ?? ''}',
      );
}

/// 阅读统计（`GET /api/user/readsummary`）。
class CxstarReadSummary {
  /// 阅读本数。
  final int readCount;

  /// 读完本数。
  final int finishCount;
  final int noteCount;
  final int commentCount;

  /// 累计阅读时长（分钟）。
  final int readMinutes;

  /// 今日阅读时长（分钟）。
  final int todayReadMinutes;
  final int level;

  const CxstarReadSummary({
    this.readCount = 0,
    this.finishCount = 0,
    this.noteCount = 0,
    this.commentCount = 0,
    this.readMinutes = 0,
    this.todayReadMinutes = 0,
    this.level = 0,
  });

  ({
    String finishCount,
    String readDuration,
    String todayReadDuration,
    String notesAndComments,
  }) get display => (
    finishCount: '$finishCount 本',
    readDuration: cxstarDurationText(readMinutes),
    todayReadDuration: cxstarDurationText(todayReadMinutes),
    notesAndComments: '$noteCount / $commentCount',
  );

  factory CxstarReadSummary.fromJson(Map<String, dynamic> json) =>
      CxstarReadSummary(
        readCount: cxstarNum(json['readCount']),
        finishCount: cxstarNum(json['finishCount']),
        noteCount: cxstarNum(json['noteCount']),
        commentCount: cxstarNum(json['commentCount']),
        readMinutes: cxstarNum(json['readMinutes']),
        todayReadMinutes: cxstarNum(json['todayReadMinutes']),
        level: cxstarNum(json['level']),
      );
}

/// 阅读记录条目（`readings` / `GetReadTJ` 的 readData 元素）。
class CxstarReadRecord {
  final String id;
  final String bookId;
  final String title;
  final String author;
  final String cover;
  final String publisher;

  /// 服务端原文，形如 `2026/9/11 20:47:51`。
  final String readingTime;
  final bool ifReadFinish;

  /// 逐书报告优先；报告没取到时才回退到列表字段。
  bool finishedWith(CxstarBookReport? report) => report?.finished ?? ifReadFinish;

  String get displayTitle => title.isEmpty ? '（无书名）' : title;

  String get displaySubtitle => [
    if (author.isNotEmpty) author,
    if (readingTime.isNotEmpty) readingTime,
  ].join(' · ');

  String statusLabelWith(CxstarBookReport? report) =>
      finishedWith(report) ? '已读完' : '阅读中';

  const CxstarReadRecord({
    this.id = '',
    this.bookId = '',
    this.title = '',
    this.author = '',
    this.cover = '',
    this.publisher = '',
    this.readingTime = '',
    this.ifReadFinish = false,
  });

  factory CxstarReadRecord.fromJson(Map<String, dynamic> json) =>
      CxstarReadRecord(
        id: '${json['id'] ?? ''}',
        bookId: '${json['bookId'] ?? ''}',
        title: '${json['title'] ?? ''}',
        author: '${json['author'] ?? ''}',
        cover: '${json['cover'] ?? ''}',
        publisher: '${json['publisher'] ?? ''}',
        readingTime: '${json['readingTime'] ?? ''}',
        ifReadFinish: json['ifReadFinish'] == true,
      );
}

/// 页面聚合数据：账号 + 统计 + 记录。
class CxstarOverview {
  final CxstarUser user;
  final CxstarReadSummary summary;
  final List<CxstarReadRecord> records;

  /// 本次数据来自哪一档会话。
  final CxstarSessionSource source;

  /// 降级说明（个人会话不可用时为何回退），非空时界面展示。
  final String? fallbackNote;

  const CxstarOverview({
    required this.user,
    required this.summary,
    required this.records,
    required this.source,
    this.fallbackNote,
  });

  /// 会话来源和服务端账号身份均须指向个人，才能将数据视为个人数据。
  bool get personal => source.isPersonal && !user.isSharedIpAccount;

  bool get canReadPersonalReports => personal;

  /// 阅读会话弹窗的展示口径；凭据来源与平台返回的账号身份独立。
  ({
    String accountLabel,
    String sourceDescription,
    String? sharedDataNotice,
    String? renewalNote,
    String renewLabel,
    String setTokenLabel,
    String? clearTokenLabel,
  }) get sessionPanel {
    final personal = this.personal;
    final unifiedPersonal = source == CxstarSessionSource.unifiedAuth && personal;
    return (
      accountLabel: personal ? '个人账号' : '公用账号',
      sourceDescription: !personal && source.isPersonal
          ? '公用账号 · 全校聚合数据'
          : source.description,
      sharedDataNotice: personal
          ? null
          : '当前使用公用账号，阅读本数与时长是全校汇总值，不代表你的个人进度。'
              '可通过统一身份认证切换为个人数据。',
      renewalNote: unifiedPersonal
          ? '个人会话由学校统一身份认证下发，有效期 24 小时，过期后自动重新换取。'
          : null,
      renewLabel:
          unifiedPersonal ? '重新获取个人会话' : '使用统一身份认证登录',
      setTokenLabel: '手工令牌',
      clearTokenLabel:
          source == CxstarSessionSource.manualToken ? '清除令牌' : null,
    );
  }
}

/// 分钟 → 小时（一位小数，用于紧凑展示）。
String cxstarHoursText(int minutes) {
  if (minutes <= 0) return '0';
  final hours = minutes / 60;
  if (hours >= 100) return hours.toStringAsFixed(0);
  return hours.toStringAsFixed(1);
}
