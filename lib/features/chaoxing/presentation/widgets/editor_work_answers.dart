import 'package:flutter/widgets.dart';

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';

/// 一份作业的编辑会话：输入框、摘要和提交使用同一份答案。
/// 未改过的富文本原样提交，避免只打开再暂存就丢掉原答案格式。
class ChaoxingWorkEditor {
  final Map<String, TextEditingController> _fields = {};
  final Map<String, String> _baseline = {};
  final Map<String, String> _originalHtml = {};
  final Set<String> _retained = {};

  bool get dirty => _fields.entries.any((e) => e.value.text != _baseline[e.key]);
  TextEditingController field(String id) => _fields[id]!;

  void reconcile(ChaoxingWorkPaper paper) {
    // 失败或门控不代表已编辑的题目被删除，原答案仍留在会话里。
    for (final question in paper.questions) {
      final id = question.id;
      final initial = chaoxingAnswerPlainText(question.myAnswer);
      final existing = _fields[id];
      if (existing == null) {
        _fields[id] = TextEditingController(text: initial);
        _baseline[id] = initial;
        _originalHtml[id] = question.myAnswer;
      } else if (!_retained.contains(id) && existing.text == _baseline[id]) {
        _baseline[id] = initial;
        _originalHtml[id] = question.myAnswer;
        if (existing.text != initial) existing.text = initial;
      }
    }
  }

  int answeredCount(ChaoxingWorkPaper paper) => paper.questions
      .where((q) => _fields[q.id]!.text.trim().isNotEmpty).length;

  List<ChaoxingWorkAnswer> answers(ChaoxingWorkPaper paper) => [
    for (final question in paper.questions)
      ChaoxingWorkAnswer(
        questionId: question.id,
        type: paper.formFields['answertype${question.id}'] ?? '0',
        text: _fields[question.id]!.text == _baseline[question.id]
            ? (_originalHtml[question.id] ?? _fields[question.id]!.text)
            : _fields[question.id]!.text,
      ),
  ];

  /// 成功回执后才设新基线；随后的自动读取保留刚确认写入的答案。
  void markSaved(ChaoxingWorkPaper paper) {
    final saved = answers(paper);
    for (final answer in saved) {
      _baseline[answer.questionId] = _fields[answer.questionId]!.text;
      _originalHtml[answer.questionId] = answer.html;
      _retained.add(answer.questionId);
    }
  }

  /// 手动刷新保留当前修改；用户选择丢弃时先还原，再接受下一份服务器数据。
  void prepareRefresh({required bool keepEdits}) {
    _retained.clear();
    for (final entry in _fields.entries) {
      if (keepEdits && entry.value.text != _baseline[entry.key]) {
        _retained.add(entry.key);
      } else if (!keepEdits) {
        entry.value.text = _baseline[entry.key] ?? '';
      }
    }
  }

  void dispose() {
    for (final field in _fields.values) { field.dispose(); }
  }
}

String chaoxingAnswerPlainText(String html) {
  var text = html.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'</p>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'<[^>]+>'), '');
  return text.replaceAll('&nbsp;', ' ').replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<').replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"').replaceAll('&#39;', "'").trim();
}
