/// 学习通 · **作业提交**（暂存 / 正式提交）—— 2026-10-17 抓包实证后落地（两轮抓包）。
///
/// ## 口径来源（`reverse_engineering/学习通接口.md` §12.9）
///
/// **⚠ 2026-10-17 二轮更正**：首轮我按页面片段猜「暂存 = `addStudentWorkNew` + `saveStatus=1`、
/// 提交 = `…NewWeb` + `saveStatus=0`」，结果用户实测「暂存似乎就是提交了」。
/// 再抓一次真暂存、与真提交逐字段对照后确认：**两条路是同一个端点 `…NewWeb`、`saveStatus` 都是 1，
/// 唯一开关是 `pyFlag`（暂存 1 / 提交 3）**。下面的注释已是更正后的口径。
///
/// **暂存**（`pyFlag=1`，成功文案「保存成功！」，**不改变作业状态、可反复跑**）：
/// ```
/// POST /mooc-ans/work/addStudentWorkNewWeb?_classId=…&courseid=…&token=<enc_work>
///      &totalQuestionNum=…&wMicroNodeId=&pyFlag=1&ua=pc&formType=post&saveStatus=1&version=1
/// ```
/// **正式提交**（`pyFlag=3`，**不可撤回**）：
/// ```
/// POST /mooc-ans/work/addStudentWorkNewWeb?…（同上，但 **URL 里没有 pyFlag**）
/// ```
/// 两者**端点相同**、`saveStatus` 也相同（都是 1）—— 唯一的开关是 `pyFlag`。
///
/// ⚠ **本模块唯一的写操作**。红线由此收窄为「**写操作只允许这两个端点，且必须经过确认对话框**」
/// （源码守卫 + 界面守卫双钉，见 `test/chaoxing_screen_test.dart`）。
library;

int countChaoxingWorkAnswers(Iterable<String> answers) =>
    answers.where((answer) => answer.trim().isNotEmpty).length;

/// GUI 确认框和 CLI 预览共用的摘要；不持有答案或表单签名。
class ChaoxingWorkConfirmation {
  const ChaoxingWorkConfirmation({
    required this.draft,
    required this.workTitle,
    required this.courseName,
    required this.questionCount,
    required this.answeredCount,
  });

  final bool draft;
  final String workTitle;
  final String courseName;
  final int questionCount;
  final int answeredCount;

  int get unansweredCount => questionCount - answeredCount;
  bool get irreversible => !draft;
  String get title => draft ? '暂存到学习通？' : '确认提交这份作业？';
  String get workLabel => workTitle.isEmpty ? '（无标题）' : workTitle;
  String get progressText => '已答 $answeredCount / $questionCount 题 · 未答 $unansweredCount 题';
  String get consequence => draft
      ? '答案会保存到学习通，但这一步不会正式提交；之后仍可继续修改。'
      : '这份作业会正式提交给学习通，提交后不可撤回。请确认答案都填好了再继续。';
  String get cancelLabel => '取消';
  String get confirmLabel => draft ? '确认暂存' : '确认提交';
}

/// 一题的作答（提交时按 `answer<qid>` / `answertype<qid>` 落到请求体）。
class ChaoxingWorkAnswer {
  const ChaoxingWorkAnswer({
    required this.questionId,
    this.type = '0',
    this.text = '',
    this.plainText = false,
  });

  /// 题目 id（做题页 `div.TiMu[data]` / `#question<qid>` 的那个）。
  final String questionId;

  /// 作答类型（做题页 `answertype<qid>` 的原值；简答题实测 `4`）。
  final String type;

  /// 用户输入的**纯文本**；提交时包成 `<p>…</p>`。
  final String text;

  /// Treat leading angle brackets as text instead of preserving existing HTML.
  final bool plainText;

  bool get isEmpty => text.trim().isEmpty;

  /// 提交用的 HTML（纯文本 → 段落；已含标签的（如回填的富文本）原样保留）。
  String get html {
    final t = text.trim();
    if (t.isEmpty) return '';
    if (!plainText && t.startsWith('<')) return t;
    // 只转义会破坏 HTML 结构的字符，其余保留（学习通自己也是这么存的）。
    final escaped = t
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    return '<p>$escaped</p>';
  }
}

/// 提交结果（学习通原文 + 我们的解读）。
class ChaoxingWorkSubmitResult {
  const ChaoxingWorkSubmitResult({
    this.ok = false,
    this.message = '',
    this.stuStatus = 0,
    this.redirectUrl = '',
    this.draft = false,
    this.acknowledged = false,
  });

  /// 学习通回 `msg == "success!"`（**唯一**成功判据）。
  final bool ok;

  /// 学习通原文（成功是 `success!`，失败是它自己的话，如「提交次数已用完」）。
  final String message;

  /// `stuStatus`：实测正式提交成功 = `3`（已提交）。
  final int stuStatus;

  /// 成功后学习通给的回跳地址（只留档，App 里不跳）。
  final String redirectUrl;

  /// 这次是「暂存」还是「正式提交」。
  final bool draft;

  /// A structured reply with a business message, distinct from a missing receipt.
  final bool acknowledged;

  bool get hasMessage => message.trim().isNotEmpty;

  /// 容错解析：不是 JSON / 没有成功字样 → 视为失败（**绝不**把「不知道」当成功）。
  ///
  /// ⚠ 两种成功文案（抓包实测）：正式提交 = `success!`，暂存 = **`保存成功！`**。
  factory ChaoxingWorkSubmitResult.fromJson(
    Object? json, {
    required bool draft,
  }) {
    if (json is! Map) {
      return ChaoxingWorkSubmitResult(draft: draft, message: '学习通没有返回可解析的结果');
    }
    final map = json.map((k, v) => MapEntry('$k', v));
    final rawMessage = map['msg'];
    final msg = rawMessage is String ? rawMessage.trim() : '';
    final status = map['stuStatus'];
    final isSuccess =
        msg == 'success!' ||
        msg == 'success' ||
        msg == '保存成功！' ||
        msg == '保存成功';
    return ChaoxingWorkSubmitResult(
      ok: isSuccess,
      message: msg,
      stuStatus: status is num
          ? status.toInt()
          : int.tryParse('${status ?? ''}') ?? 0,
      redirectUrl: (map['url'] ?? '').toString().trim(),
      draft: draft,
      acknowledged: msg.isNotEmpty,
    );
  }

  /// 给用户看的一句话（学习通原话优先）。
  String get display {
    if (ok) return draft ? '已暂存到学习通（还没提交）' : '提交成功（学习通已记录）';
    if (hasMessage) return '学习通说：$message';
    return '学习通没有明确回复';
  }
}

/// 提交请求（纯数据：**URL 参数 + 表单体**），由数据源原样发出。
///
/// 单独抽出来是为了能**离线单测**（守卫：题目 id 拼接、逐题字段、`saveStatus`、`token` 取值）。
class ChaoxingWorkSubmitRequest {
  const ChaoxingWorkSubmitRequest({
    required this.path,
    required this.query,
    required this.body,
    required this.draft,
  });

  /// `addStudentWorkNew`（暂存）或 `addStudentWorkNewWeb`（提交），不含 host。
  final String path;

  /// URL 参数（**不含** `host`；值可能含 hex 签名，按原样拼）。
  final Map<String, String> query;

  /// 请求体（form-urlencoded）。
  final Map<String, String> body;

  final bool draft;

  /// 拼出完整 URL（`path?query`）。参数顺序稳定，便于守卫与排错。
  String get urlPath {
    final q = query.entries.map((e) => '${e.key}=${e.value}').join('&');
    return '$path?$q';
  }
}

/// **构建提交请求**（核心口径，纯函数）。
///
/// [paper] = 做题页的解析结果（含 25 个隐藏域）；[answers] = 每题作答；
/// [draft] = true 走「暂存」。
///
/// ## ⚠ 2026-10-17 二轮抓包更正（用户报「暂存似乎就是提交了」→ 抓包对照后确认）
///
/// 首轮我以为「暂存 = `addStudentWorkNew` + `saveStatus=1`、提交 = `…NewWeb` + `saveStatus=0`」——
/// **错了**。抓两次真请求对照（一次真提交、一次真暂存）实测：
///
/// | | 提交 | 暂存 |
/// |---|---|---|
/// | 端点 | `addStudentWorkNewWeb` | **同一个** `addStudentWorkNewWeb` |
/// | `saveStatus` | **1** | **1**（**不是开关**） |
/// | **`pyFlag`** | **3**（只在 body；URL 里没有） | **1**（URL 和 body 都有） |
/// | 响应 | `{"msg":"success!","stuStatus":3}` | `{"msg":"保存成功！","status":true}` |
/// | `formType` | `post`（= `getformType()` → 表单 method） | `post` |
/// | `ua` | `pc`（= `clientType()`，**不是 UA 串**） | `pc` |
/// | `wMicroNodeId` | 空 | 空 |
///
/// 页面 JS 的旁证：暂存那条路明确写着 `$("#pyFlag").val("1")`；提交走表单原样 action。
/// 所以**唯一的开关 = `pyFlag`**（1 = 只存，3 = 提交），`saveStatus` 两次都是 1。
///
/// - `token` **就是** `enc_work`（页面里没有 `#token`）；
/// - `totalQuestionNum` 用隐藏域里的 32 位 hex 原值；
/// - 请求体 = 隐藏域**全部原样** + `answerwqbid` + 每题 `answertype<qid>`/`answer<qid>`；
/// - URL 上再追加 `ua=pc` / `formType=post` / `saveStatus=1` / `version=1`（暂存再加 `pyFlag=1`）。
ChaoxingWorkSubmitRequest buildChaoxingWorkSubmitRequest({
  required Map<String, String> formFields,
  required List<ChaoxingWorkAnswer> answers,
  required bool draft,
  String userAgent = 'pc',
  String formType = 'post',
}) {
  final fields = Map<String, String>.from(formFields);
  // 暂存 = 1 / 提交 = 3（抓包实测；页面 JS 里暂存路径显式 `.val("1")`）。
  final pyFlag = draft ? '1' : '3';
  fields['pyFlag'] = pyFlag;

  // ① 请求体：隐藏域原样 + 逐题作答。
  final body = <String, String>{
    for (final e in fields.entries)
      if (e.value.isNotEmpty || e.key == 'jobid' || e.key == 'pyFlag')
        e.key: e.value,
  };
  body['pyFlag'] = pyFlag;
  body['mooc2'] ??= '1';
  body['randomOptions'] ??= 'false';
  final ids = [
    for (final a in answers)
      if (a.questionId.isNotEmpty) a.questionId,
  ];
  body['answerwqbid'] = ids.isEmpty ? '' : '${ids.join(',')},';
  for (final a in answers) {
    if (a.questionId.isEmpty) continue;
    body['answertype${a.questionId}'] = a.type;
    body['answer${a.questionId}'] = a.html;
  }

  // ② URL 参数（顺序按实测抓包）。
  final query = <String, String>{
    '_classId': fields['classId'] ?? '',
    'courseid': fields['courseId'] ?? '',
    // ⚠ token = enc_work（页面 JS：`"&token=" + $("#enc_work").val()`）
    'token': fields['enc_work'] ?? '',
    'totalQuestionNum': fields['totalQuestionNum'] ?? '',
    'wMicroNodeId': '',
    // 提交的 URL 里没有 pyFlag（它走表单原样 action）；暂存才有，且 = 1
    if (draft) 'pyFlag': pyFlag,
    'ua': userAgent,
    'formType': formType,
    'saveStatus': '1',
    'version': '1',
  };

  return ChaoxingWorkSubmitRequest(
    // ⚠ 两条路都是 …NewWeb（首轮以为是 …New，抓包证明是同一个端点）
    path: '/mooc-ans/work/addStudentWorkNewWeb',
    query: query,
    body: body,
    draft: draft,
  );
}
