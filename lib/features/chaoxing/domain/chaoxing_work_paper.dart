/// 学习通 · 作业**做题页**（`/mooc-ans/work/doHomeWorkNew`）与「能不能做」的判定。
///
/// ## 2026-10-17 实测的完整链路（照原页面自己的 JS 走，见接口档 §12.6）
/// 1. `GET /mooc-ans/work/isExpire?classId=&workRelationId=&cpi=&courseId=` → **JSON**：
///    `{"status":0|"1","standardEnc":"<32 位 hex>","finishStandard":N,"notShowLastAnswer":0}`
///    - `status == 0` → 能做题，并且**返回 `standardEnc`**；
///    - `status == 1` → 章节任务点没达标，原页面弹「章节任务点未完成 N%，不能做作业。」
///      —— 而且**不给 `standardEnc`**（所以做题页 URL 拼不出来、硬打也只会拿到门控页）。
/// 2. 拼 `做题页`：`…&standardEnc=<上一步的值>`（**少了它必被门控页拦下**，实测 1150 B vs 60 KB）。
/// 3. 做题页 HTML 里就是题干：mooc2 前端 = `div.TiMu[data=<qid>]`（题干在 `div.Zy_TItle`，
///    作答/选项在 `ul.Zy_ulTk`）；mooc1 前端 = `div.questionLi`（题干在 `h3.mark_name`）。
///
/// ⚠ **只读**：本模块只用上面两步 GET。做题页 HTML 里那些提交用的函数与隐藏签名
/// 一律**不调用**（名字见接口档 §12.6；守卫 `test/chaoxing_screen_test.dart` 盯着
/// `lib/features/chaoxing` 里不许出现它们）。
library;

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';

/// `/mooc-ans/work/isExpire` 的结果：这份作业**能不能做**、以及做题页要的 `standardEnc`。
class ChaoxingWorkGate {
  const ChaoxingWorkGate({
    this.open = false,
    this.standardEnc = '',
    this.finishStandard = 0,
    this.notShowLastAnswer = false,
  });

  /// `status == 0` → 可以做（[standardEnc] 才有值）。
  final bool open;

  /// 做题页 URL 末尾那个签名（32 位 hex）。**只在 [open] 时由服务端下发**。
  final String standardEnc;

  /// 章节任务点完成度（%）。原页面文案：`章节任务点未完成 N%，不能做作业。`
  final int finishStandard;

  /// 是否隐藏「上次答案」（`notShowLastAnswer`，原页面的开关，我们只留档）。
  final bool notShowLastAnswer;

  /// 门控文案（照学习通原话，供界面直接用）。
  String get blockedMessage {
    final n = finishStandard > 0 ? ' $finishStandard%' : '';
    return '章节任务点未完成$n，不能做作业。';
  }

  /// 容错解析（`status` 可能是 `0` 也可能是 `"0"`）。
  factory ChaoxingWorkGate.fromJson(Object? json) {
    if (json is! Map) return const ChaoxingWorkGate();
    final map = json.map((k, v) => MapEntry('$k', v));
    String s(Object? v) => v == null ? '' : v.toString().trim();
    final status = s(map['status']);
    final enc = s(map['standardEnc']);
    return ChaoxingWorkGate(
      open: (status == '0' || status == 'false') && enc.isNotEmpty,
      standardEnc: enc,
      finishStandard:
          int.tryParse(s(map['finishStandard']).split('.').first) ?? 0,
      notShowLastAnswer: s(map['notShowLastAnswer']) == '1',
    );
  }
}

/// 做题页里的一道题。
class ChaoxingWorkQuestion {
  const ChaoxingWorkQuestion({
    this.id = '',
    this.index = 0,
    this.label = '',
    this.typeName = '',
    this.stems = const [],
    this.options = const [],
    this.myAnswer = '',
  });

  /// 题目 id（mooc2 的 `div.TiMu[data]` / mooc1 的 `#question<qid>`）。
  final String id;

  /// 题号（1 起，按页面顺序）。
  final int index;

  /// 页面上的小题标（`i.fl` / `span.colorShallow`），形如题型或分值提示。
  final String label;

  /// 题型名（mooc2 的 `typeName` 属性；认不出为空串）。
  final String typeName;

  /// 题干段落（已剥标签）。
  final List<String> stems;

  /// 选项（选择题才有；简答/填空没有选项，为空）。
  final List<String> options;

  /// **我的作答**（页面上的 `textarea` 内容；空串 = 没答/学习通没回填）。
  final String myAnswer;

  bool get answered => myAnswer.trim().isNotEmpty;

  /// 题干合并成一段（界面用）。
  String get stemText => stems.join('\n');
}

/// 做题页的解析结果（题目 + 附件 + 门控 + **提交表单字段**）。
class ChaoxingWorkPaper {
  const ChaoxingWorkPaper({
    this.title = '',
    this.scoreText = '',
    this.questions = const [],
    this.attachments = const [],
    this.attachmentFiles = const [],
    this.gate = const ChaoxingWorkGate(),
    this.formFields = const {},
    this.answerUrlDraft = '',
    this.answerUrlSubmit = '',
    this.pageUrl = '',
  });

  /// 页面顶部那行（如 `一. 简答题（共1题，100分）`）。
  final String title;

  /// 从 [title] 里抠出的分值说明（`共 N 题，M 分`）；认不出为空串。
  final String scoreText;

  /// 题目（页面顺序）。
  final List<ChaoxingWorkQuestion> questions;

  /// 作业附件（`名字` 或 `名字 · 链接`，来自 `attach` 那一族）。
  final List<String> attachments;

  /// 同一附件列表中带真实href的条目；无URL的老页面仍保留在 [attachments]。
  final List<ChaoxingWorkAttachment> attachmentFiles;

  /// 「能不能做」的判定（[ChaoxingWorkGate.open] 为假时下面几项必然为空）。
  final ChaoxingWorkGate gate;

  /// **提交表单的隐藏域**（`<form id="form1">` 里的 `input[name]`，实测 25 个）。
  ///
  /// 提交时**原样序列化**进请求体（`$("#form1").serialize()` 的口径）：
  /// `courseId / classId / cpi / workRelationId / workAnswerId / knowledgeid / jobid /
  /// standardEnc / enc_work / totalQuestionNum / enc / openc / isdisplaytable / mooc /
  /// randomOptions / fullScore / workLibraryId / oldWorkId / isAccessibleCustomFid /
  /// pyFlag / workTimesEnc / blankobj / answerwqbid …`
  final Map<String, String> formFields;

  /// 「暂存」用的地址（留档；真正发出去的路径由提交 domain 决定）。
  final String answerUrlDraft;

  /// 做题页表单原样的 action（留档；真正发出去的路径由提交 domain 决定）。
  final String answerUrlSubmit;

  /// 做题页本身的 URL（提交时当 `Referer` 用 —— 抓包实测原页面就是这么发的）。
  final String pageUrl;

  int get questionCount => questions.length;

  int get answeredCount => questions.where((q) => q.answered).length;

  bool get hasQuestions => questions.isNotEmpty;

  /// 提交表单字段够不够（不够就**不许**提交，界面要说明）。
  bool get canBuildSubmission =>
      formFields.isNotEmpty &&
      formFields['workRelationId'] != null &&
      formFields['enc_work'] != null;

  /// 门控了的空卷（`workPaper` 在 `isExpire` 判定不通过时返回它）。
  factory ChaoxingWorkPaper.blocked(ChaoxingWorkGate gate) =>
      ChaoxingWorkPaper(gate: gate);
}
