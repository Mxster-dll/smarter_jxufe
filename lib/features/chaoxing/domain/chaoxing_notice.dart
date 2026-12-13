/// 学习通（超星）通知 —— 收件箱里的一条。
///
/// 来源（**JSON，最干净的一条**）：
/// ```
/// GET https://notice.chaoxing.com/pc/notice/getNoticeList?s=<32 位 hex token>
/// → {"status":true,"notices":{"lastPage":0,"lastGetId":"…","list":[ {…} × 20 ]}}
/// ```
/// `s` token 从学习空间首页 `https://i.chaoxing.com/base` 页内正则取
/// （`notice.chaoxing.com/pc/notice/myNotice?s=…`）—— 登录链最后一跳正好落在这个页面，
/// 因此**不需要额外请求**。
///
/// ⚠ 字段名实测口径（别照抄 App 端的猜测名）：
/// 发件人是 **`createrName`**（没有 `senderName`），已读是 **`isread`**（小写 r）。
library;

/// 一条通知。
class ChaoxingNotice {
  const ChaoxingNotice({
    required this.id,
    required this.title,
    required this.content,
    required this.sender,
    this.sentAt,
    this.read = false,
    this.top = false,
    this.sourceTag = '',
    this.courseId = '',
    this.rtfContent = '',
    this.attachments = const [],
    this.recipientNames = const [],
    this.recipientClasses = const [],
    this.receiverCount = 0,
    this.readCount = 0,
  });

  /// 稳定键：`uuid`（形如 `$CACG$d12d509b-…`），缺失时回落 `idCode`。
  final String id;

  /// 标题（如 `261学前测通知及注意事项`）。
  final String title;

  /// 正文纯文本（含 `\r`，显示前自行收拢空白）。
  final String content;

  /// 发件人显示名（`createrName`）。
  final String sender;

  /// 发送时刻（优先 `sendTime`，回落 `completeTime`）。
  final DateTime? sentAt;

  /// 已读（`isread == 1`）。
  final bool read;

  /// 置顶（`top == 1`）。
  final bool top;

  /// 归属标签（`tag`，课程通知形如 `courseId266659194`）。
  final String sourceTag;

  /// 从 [sourceTag] 解析出的课程 id；认不出为空串（非课程类通知很多）。
  final String courseId;

  /// **富文本正文**（`rtf_content`，HTML：实测是 `<p>` / `<br>` / `<div>` 那一套，
  /// 偶尔带 `<img>` / `<iframe>`）；`isRtf == 0` 的通知这一项是空串。
  ///
  /// ⚠ 别直接当纯文本画（会把标签印出来）——用 `chaoxingNoticeBlocks` 拆块
  /// （`domain/chaoxing_notice_blocks.dart`）。
  final String rtfContent;

  /// 通知里挂的**附件 / 关联卡片**（`attachment` 字段）。
  final List<ChaoxingNoticeAttachment> attachments;

  /// 收件人显示名（`toNames`）。
  final List<String> recipientNames;

  /// 收件班级（`toclazzs`）。
  final List<String> recipientClasses;

  /// 收件总人数（`count_all`）；0 = 认不出。
  final int receiverCount;

  /// 已读人数（`count_read`）。
  final int readCount;

  /// 详情路径（收件箱里点击跳转的那个）；[id] 为空时返回空串。
  ///
  /// ⚠ 实测（2026-10-17）：这个地址返回的是**收件箱 SPA 的壳**（198 KB，正文靠 JS/XHR 渲染），
  /// 而且它要的那份数据 `getNoticeList` **本来就给了**（`rtf_content` / `attachment`）——
  /// 所以 App 侧不必再打这一页，直接用列表里的字段画详情。
  String get detailPath => id.isEmpty ? '' : '/pc/notice/$id/detail';

  /// 有没有「更富」的正文可用（富文本块或附件）。
  bool get hasRichBody => rtfContent.trim().isNotEmpty || attachments.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'sender': sender,
    'sentAt': sentAt?.toIso8601String(),
    'read': read,
    'top': top,
    'sourceTag': sourceTag,
    'courseId': courseId,
    'rtfContent': rtfContent,
    'attachments': [for (final a in attachments) a.toJson()],
    'recipientNames': recipientNames,
    'recipientClasses': recipientClasses,
    'receiverCount': receiverCount,
    'readCount': readCount,
  };

  /// 容错解析。⚠ 不要写 `as bool?` / `as String?`：脏数据会抛类型异常。
  factory ChaoxingNotice.fromJson(Map<String, dynamic> json) => ChaoxingNotice(
    id: _str(json['id']),
    title: _str(json['title']),
    content: _str(json['content']),
    sender: _str(json['sender']),
    sentAt: _date(json['sentAt']),
    read: json['read'] == true,
    top: json['top'] == true,
    sourceTag: _str(json['sourceTag']),
    courseId: _str(json['courseId']),
    rtfContent: _str(json['rtfContent']),
    attachments: [
      for (final a in (json['attachments'] as List? ?? const []))
        if (a is Map)
          ChaoxingNoticeAttachment.fromJson(a.map((k, v) => MapEntry('$k', v))),
    ],
    recipientNames: _strList(json['recipientNames']),
    recipientClasses: _strList(json['recipientClasses']),
    receiverCount: _int(json['receiverCount']),
    readCount: _int(json['readCount']),
  );

  static String _str(Object? value) => value == null ? '' : value.toString().trim();

  static int _int(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString().trim() ?? '') ?? 0;
  }

  static List<String> _strList(Object? value) => [
    if (value is List)
      for (final v in value)
        if (v != null && v.toString().trim().isNotEmpty) v.toString().trim(),
  ];

  static DateTime? _date(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  @override
  String toString() => 'ChaoxingNotice($id, $title, read=$read, at=$sentAt)';
}

/// 通知里挂的一项**附件 / 关联卡片**（`attachment` JSON 数组里的一项）。
///
/// 实测形态（2026-10-17）：
/// ```json
/// [{"attachmentType":25,"cid":"…36位…","examOrTextId":0,
///   "att_web":{"examOrWorkId":…,"examOrWork":"作业","clazzId":…,
///              "logo":"https://mooc1.chaoxing.com/…","title":"…","courseId":…,
///              "content":"…","url":"https://mooc1-api.chaoxing.com/…"}}]
/// ```
/// `attachmentType == 25` 这类挂的是**作业 / 考试**（`att_web.examOrWork` 写着「作业」），
/// 其余类型是普通文件（页面图标里见过 `folder/voice/live/draft` 那几种）。
class ChaoxingNoticeAttachment {
  const ChaoxingNoticeAttachment({
    this.type = 0,
    this.kind = '',
    this.title = '',
    this.summary = '',
    this.url = '',
    this.courseId = '',
    this.examOrWorkId = '',
    this.classId = '',
    this.iconUrl = '',
    this.cloudObjectId = '',
    this.cloudResid = '',
    this.cloudSuffix = '',
    this.cloudSize = '',
    this.cloudDownloadForbidden = false,
  });

  /// `attachmentType`（25 = 作业/考试这类关联卡片）。
  final int type;

  /// `att_web.examOrWork`（「作业」/「考试」/ 空）。
  final String kind;

  /// `att_web.title`。
  final String title;

  /// `att_web.content`（一两句说明）。
  final String summary;

  /// `att_web.url`（学习通域内地址；**App 里不直接打开**，见详情页脚注）。
  final String url;

  /// `att_web.courseId`（关联作业/考试时有）。
  final String courseId;

  /// Preserve the card identity across cache round trips, including renamed work.
  final String examOrWorkId;
  final String classId;

  /// `att_web.logo`（图标，仅留档）。
  final String iconUrl;

  /// 云盘对象ID（来自 `att_clouddisk.objectId`；运行期下载才提交给站方）。
  final String cloudObjectId;

  /// 云盘资源ID（来自 `att_clouddisk.resid`）。
  final String cloudResid;

  final String cloudSuffix;
  final String cloudSize;

  /// 站方的 `forbidDownload` 标记；为真时禁用下载入口。
  final bool cloudDownloadForbidden;

  bool get isCloudFile => cloudObjectId.isNotEmpty && cloudResid.isNotEmpty;

  bool get canDownloadFile => isCloudFile && !cloudDownloadForbidden;

  /// 是不是「作业 / 考试」这类可与我们自己的作业列表对上号的关联。
  bool get isWorkLike => kind.contains('作业') || kind.contains('考试');

  Map<String, dynamic> toJson() => {
    'type': type,
    'kind': kind,
    'title': title,
    'summary': summary,
    'url': url,
    'courseId': courseId,
    if (examOrWorkId.isNotEmpty) 'examOrWorkId': examOrWorkId,
    if (classId.isNotEmpty) 'classId': classId,
    'iconUrl': iconUrl,
    'cloudObjectId': cloudObjectId,
    'cloudResid': cloudResid,
    'cloudSuffix': cloudSuffix,
    'cloudSize': cloudSize,
    'cloudDownloadForbidden': cloudDownloadForbidden,
  };

  /// 容错解析：**两种形态都认** —— ① 服务端原始形态（字段嵌在 `att_web` 里）；
  /// ② 我们自己 [toJson] 的扁平形态。
  ///
  /// ⚠ 这一条是守卫抓出来的真 bug：`toJson` 写扁平、`fromJson` 只认 `att_web`，
  /// 于是「落 Hive 再读回」会**静默丢光附件字段**（测试里往返后 title 变空串）。
  factory ChaoxingNoticeAttachment.fromJson(Map<String, dynamic> json) {
    final web = json['att_web'];
    final w = web is Map
        ? web.map((k, v) => MapEntry('$k', v))
        : const <String, dynamic>{};
    final cloud = json['att_clouddisk'];
    final c = cloud is Map
        ? cloud.map((k, v) => MapEntry('$k', v))
        : const <String, dynamic>{};
    String pick(String flat, String nested) {
      final own = json[flat];
      if (own != null && own.toString().trim().isNotEmpty) {
        return own.toString().trim();
      }
      final raw = w[nested];
      return raw == null ? '' : raw.toString().trim();
    }
    String cloudPick(String flat, String nested) {
      final own = json[flat];
      if (own != null && own.toString().trim().isNotEmpty) {
        return own.toString().trim();
      }
      final raw = c[nested];
      return raw == null ? '' : raw.toString().trim();
    }
    final forbiddenRaw = json['cloudDownloadForbidden'] ?? c['forbidDownload'];
    final forbidden = forbiddenRaw == true ||
        forbiddenRaw == 1 || forbiddenRaw == '1';

    return ChaoxingNoticeAttachment(
      type: (json['type'] ?? json['attachmentType']) is num
          ? ((json['type'] ?? json['attachmentType']) as num).toInt()
          : int.tryParse('${json['type'] ?? json['attachmentType'] ?? ''}') ?? 0,
      kind: pick('kind', 'examOrWork'),
      title: pick('title', 'title').isNotEmpty
          ? pick('title', 'title') : cloudPick('title', 'name'),
      summary: pick('summary', 'content'),
      url: pick('url', 'url'),
      courseId: pick('courseId', 'courseId'),
      examOrWorkId: pick('examOrWorkId', 'examOrWorkId'),
      classId: pick('classId', 'clazzId'),
      iconUrl: pick('iconUrl', 'logo'),
      cloudObjectId: cloudPick('cloudObjectId', 'objectId'),
      cloudResid: cloudPick('cloudResid', 'resid'),
      cloudSuffix: cloudPick('cloudSuffix', 'suffix'),
      cloudSize: cloudPick('cloudSize', 'fileSize'),
      cloudDownloadForbidden: forbidden,
    );
  }
}

/// 从 `tag`（`courseId266659194`）里抠课程 id；认不出返回空串。
String chaoxingCourseIdFromTag(String tag) {
  final m = RegExp(r'courseId\s*(\d{4,})').firstMatch(tag);
  return m?.group(1) ?? '';
}
