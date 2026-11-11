/// 学习通 · **做题页**解析（题目 / 选项 / 我的作答 / 附件 / 门控）。
///
/// 两个前端都要认（实测各见一例，见接口档 §12.6）：
///
/// **mooc2**（用户 2026-10-17 给的做题页，60 KB 那份）：
/// ```html
/// <div class="TiMu singleQuesId" data="215259687">
///   <div class="Zy_TItle clearfix">
///     <i class="fl">1</i>
///     <div class="clearfix fontLabel"><p>题干第一段</p><p>第二段<br></p></div>
///   </div>
///   <ul class="Zy_ulTk"><li><span>…</span><textarea id="answer215259687"></textarea></li></ul>
/// </div>
/// ```
///
/// **mooc1**（另一份做题页）：
/// ```html
/// <div class="padBom50 questionLi fontLabel singleQuesId" typeName="简答题" id="question215259687">
///   <h3 class="mark_name colorDeep workTextWrap">…<p>题干</p>…</h3>
///   <div class="stem_answer"><div class="eidtDiv"><textarea id="answer215259687"></textarea></div></div>
/// </div>
/// ```
///
/// ⚠ **只读解析**：只把 HTML 读成数据，不碰页内任何提交用的函数与签名
/// （名字见 `reverse_engineering/学习通接口.md` §12.6；守卫盯着 `lib/` 里不许出现它们）。
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';

/// `isExpire` 的 JSON → 门控判定。
ChaoxingWorkGate parseChaoxingWorkGate(Object? json) =>
    ChaoxingWorkGate.fromJson(json);

/// 做题页 HTML → 试卷（题目 + 附件 + 标题）。
ChaoxingWorkPaper parseChaoxingWorkPaper(
  String html, {
  ChaoxingWorkGate gate = const ChaoxingWorkGate(),
  String baseUrl = '',
}) {
  if (html.trim().isEmpty) return ChaoxingWorkPaper(gate: gate);
  final Document doc;
  try {
    doc = html_parser.parse(html);
  } catch (_) {
    return ChaoxingWorkPaper(gate: gate);
  }

  final nodes = doc.querySelectorAll('div.TiMu, div.questionLi, li.TiMu');
  final questions = <ChaoxingWorkQuestion>[];
  for (var i = 0; i < nodes.length; i++) {
    final q = _questionOf(nodes[i], i + 1);
    if (q.stems.isEmpty && q.options.isEmpty && q.myAnswer.isEmpty) continue;
    questions.add(q);
  }

  final title = _text(doc.querySelector('h2.type_tit, .type_tit, h2'));
  final score = _scoreTextOf(title);
  // 提交表单（实测 `<form id="form1" action="<提交端点>?…">`）：
  // 25 个隐藏域 = 提交时请求体的全部内容（`$("#form1").serialize()`）。
  final form = doc.querySelector('form#form1, form[name="form1"]');
  final formFields = <String, String>{};
  if (form != null) {
    for (final input in form.querySelectorAll('input[name]')) {
      final name = (input.attributes['name'] ?? '').trim();
      if (name.isEmpty) continue;
      formFields[name] = (input.attributes['value'] ?? '').trim();
    }
  }
  final action = (form?.attributes['action'] ?? '').trim();
  return ChaoxingWorkPaper(
    title: title,
    scoreText: score,
    questions: questions,
    attachments: _attachmentsOf(doc),
    attachmentFiles: _attachmentFilesOf(doc, baseUrl),
    gate: gate,
    formFields: formFields,
    // 只记**页面原样的 action**（诊断/留档用）；真正发出去的路径由
    // `domain/chaoxing_work_submit.dart` 的 `buildChaoxingWorkSubmitRequest` 决定
    // （那里是**唯一**允许出现两个写端点字面量的地方，源码守卫钉着）。
    answerUrlSubmit: action,
  );
}

/// 单题。
ChaoxingWorkQuestion _questionOf(Element node, int index) {
  final rawId = (node.attributes['data'] ?? '').trim();
  final nodeId = (node.attributes['id'] ?? '').trim();
  final id = rawId.isNotEmpty
      ? rawId
      : (nodeId.startsWith('question') ? nodeId.substring(8) : nodeId);

  final label = _text(node.querySelector('i.fl, span.colorShallow'));
  final typeName = (node.attributes['typename'] ??
          node.attributes['typeName'] ??
          '')
      .trim();

  // 题干：mooc2 = `.Zy_TItle`，mooc1 = `h3.mark_name`；段落优先，没有段落就用整块文字。
  final stemNode = node.querySelector(
    '.Zy_TItle .fontLabel, .Zy_TItle, h3.mark_name, .mark_name',
  );
  final stems = <String>[];
  if (stemNode != null) {
    for (final p in stemNode.querySelectorAll('p')) {
      final t = _text(p);
      if (t.isNotEmpty) stems.add(t);
    }
    if (stems.isEmpty) {
      final t = _text(stemNode);
      if (t.isNotEmpty) stems.add(t);
    }
  }

  // 选项：选择题才有。⚠ 简答题的 `ul.Zy_ulTk > li` 里装的是作答框，必须排除。
  final options = <String>[];
  for (final li in node.querySelectorAll(
    'ul.Zy_ulTk > li, ul.Cy_ulTop > li, .lineOption, .B-answerCon li',
  )) {
    if (li.querySelector('textarea, input, script') != null) continue;
    final t = _text(li);
    if (t.isNotEmpty && !options.contains(t)) options.add(t);
  }

  final myAnswer = (node.querySelector('textarea')?.text ?? '').trim();

  return ChaoxingWorkQuestion(
    id: id,
    index: index,
    label: label,
    typeName: typeName,
    stems: stems,
    options: options,
    myAnswer: myAnswer,
  );
}

/// 附件（`attach` / `workAttach` / `attachNew` 那一族的链接与文字）。
List<String> _attachmentsOf(Document doc) {
  final out = <String>[];
  for (final a in doc.querySelectorAll(
    '.workAttach a, .attach a, .attachNew a, ul.attachList a',
  )) {
    final name = _text(a);
    if (name.isEmpty || out.contains(name)) continue;
    out.add(name);
  }
  return out;
}

List<ChaoxingWorkAttachment> _attachmentFilesOf(Document doc, String baseUrl) {
  final out = <ChaoxingWorkAttachment>[];
  final base = Uri.tryParse(baseUrl);
  for (final a in doc.querySelectorAll(
    '.workAttach a, .attach a, .attachNew a, ul.attachList a',
  )) {
    final name = _text(a);
    final href = (a.attributes['href'] ?? '').trim();
    if (name.isEmpty || href.isEmpty || href == '#') continue;
    final parsed = Uri.tryParse(href);
    if (parsed == null) continue;
    final uri = parsed.hasScheme ? parsed : base?.resolveUri(parsed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) continue;
    if (out.any((item) => item.url == uri.toString())) continue;
    out.add(ChaoxingWorkAttachment(name: name, url: uri.toString()));
  }
  return out;
}

/// `一. 简答题（共1题，100分）` → `共1题，100分`；认不出空串。
String _scoreTextOf(String title) {
  final m = RegExp(r'（(共\s*\d+\s*题[^）]*)）').firstMatch(title);
  return m?.group(1)?.trim() ?? '';
}

String _text(Node? node) {
  if (node == null) return '';
  final raw = node.text ?? '';
  final t = raw.replaceAll('\u00a0', ' ');
  return t.replaceAll(RegExp(r'[ \t\r\n]+'), ' ').trim();
}