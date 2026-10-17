/// 学习通 · **作业提交**（暂存 / 正式提交）—— 2026-10-17 抓包实证后落地。
///
/// ## 口径来源（`reverse_engineering/学习通接口.md` §12.9，真实提交一次抓包）
///
/// **暂存**（`saveStatus=1`，成功文案「保存成功！」，**不改变作业状态、可反复跑**）：
/// ```
/// POST /mooc-ans/work/addStudentWorkNew?_classId=…&courseid=…&pyFlag=…&token=<enc_work>
///      &totalQuestionNum=…&wMicroNodeId=0&ua=…&formType=0&saveStatus=1&version=1
/// ```
/// **正式提交**（`saveStatus=0`，**不可撤回**）：
/// ```
/// POST /mooc-ans/work/addStudentWorkNewWeb?…（同上参数）
/// ```
/// 两者的**请求体完全相同**：`$("#form1").serialize()`（做题页里的 25 个隐藏域）
/// + 每题 `answertype<qid>` / `answer<qid>` + `answerwqbid`（题目 id 逗号分隔）。
/// 答案是**富文本 HTML**（纯文本要包成 `<p>…</p>`；带图先走 `upload-ans/ueditorupload/attachment`）。
///
/// 成功判定：HTTP 200 + `{"msg":"success!","stuStatus":3,…}`。
///
/// ⚠ **本模块唯一的写操作**。红线由此收窄为「**写操作只允许这两个端点，且必须经过确认对话框**」
/// （源码守卫 + 界面守卫双钉，见 `test/chaoxing_screen_test.dart`）。
library;

/// 一题的作答（提交时按 `answer<qid>` / `answertype<qid>` 落到请求体）。
class ChaoxingWorkAnswer {
  const ChaoxingWorkAnswer({
    required this.questionId,
    this.type = '0',
    this.text = '',
  });

  /// 题目 id（做题页 `div.TiMu[data]` / `#question<qid>` 的那个）。
  final String questionId;

  /// 作答类型（做题页 `answertype<qid>` 的原值；简答题实测 `4`）。
  final String type;

  /// 用户输入的**纯文本**；提交时包成 `<p>…</p>`。
  final String text;

  bool get isEmpty => text.trim().isEmpty;

  /// 提交用的 HTML（纯文本 → 段落；已含标签的（如回填的富文本）原样保留）。
  String get html {
    final t = text.trim();
    if (t.isEmpty) return '';
    if (t.startsWith('<')) return t;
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

  bool get hasMessage => message.trim().isNotEmpty;

  /// 容错解析：不是 JSON / 没有 msg → 视为失败（**绝不**把「不知道」当成功）。
  factory ChaoxingWorkSubmitResult.fromJson(
    Object? json, {
    required bool draft,
  }) {
    if (json is! Map) {
      return ChaoxingWorkSubmitResult(draft: draft, message: '学习通没有返回可解析的结果');
    }
    final map = json.map((k, v) => MapEntry('$k', v));
    final msg = (map['msg'] ?? '').toString().trim();
    final status = map['stuStatus'];
    return ChaoxingWorkSubmitResult(
      ok: msg == 'success!' || msg == 'success',
      message: msg,
      stuStatus: status is num
          ? status.toInt()
          : int.tryParse('${status ?? ''}') ?? 0,
      redirectUrl: (map['url'] ?? '').toString().trim(),
      draft: draft,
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
/// 实测口径（§12.9）：
/// - `token` **就是** `enc_work`（页面里没有 `#token`）；
/// - `totalQuestionNum` 用隐藏域里的 32 位 hex 原值；
/// - 请求体 = 隐藏域**全部原样** + `answerwqbid` + 每题 `answertype<qid>`/`answer<qid>`；
/// - URL 上再追加 `ua` / `formType` / `saveStatus` / `version=1`。
ChaoxingWorkSubmitRequest buildChaoxingWorkSubmitRequest({
  required Map<String, String> formFields,
  required List<ChaoxingWorkAnswer> answers,
  required bool draft,
  String userAgent = 'Mozilla/5.0',
  String formType = '0',
}) {
  final fields = Map<String, String>.from(formFields);

  // ① 请求体：隐藏域原样 + 逐题作答。
  final body = <String, String>{
    for (final e in fields.entries)
      if (e.value.isNotEmpty || e.key == 'jobid' || e.key == 'pyFlag')
        e.key: e.value,
  };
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
    'pyFlag': fields['pyFlag'] ?? '',
    // ⚠ token = enc_work（页面 JS：`"&token=" + $("#enc_work").val()`）
    'token': fields['enc_work'] ?? '',
    'totalQuestionNum': fields['totalQuestionNum'] ?? '',
    'wMicroNodeId': '0',
    'ua': userAgent,
    'formType': formType,
    'saveStatus': draft ? '1' : '0',
    'version': '1',
  };

  return ChaoxingWorkSubmitRequest(
    path: draft
        ? '/mooc-ans/work/addStudentWorkNew'
        : '/mooc-ans/work/addStudentWorkNewWeb',
    query: query,
    body: body,
    draft: draft,
  );
}
