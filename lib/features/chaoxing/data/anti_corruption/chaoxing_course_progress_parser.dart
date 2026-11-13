/// 学习通 · **课程页「章节与任务点」解析**（2026-10-17 立）。
///
/// 输入 = `/mooc2-ans/mycourse/studentcourse` 的 HTML（服务端渲染，实测原子见
/// `domain/chaoxing_course_progress.dart` 的文件头）。输出 = 章 → 节 + 进度。
///
/// 容错口径：认不出的块**跳过**，不抛；整页一条都认不出 → 空结果
/// （界面据此说「这一页没给可解析的章节」，而不是报错）。
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';

/// 解析课程页的章节视图。
ChaoxingCourseProgress parseChaoxingCourseProgress(
  String html, {
  String courseId = '',
  String courseName = '',
}) {
  final result = ChaoxingCourseProgress(
    courseId: courseId,
    courseName: courseName,
  );
  if (html.trim().isEmpty) return result;
  final Document doc;
  try {
    doc = html_parser.parse(html);
  } catch (_) {
    return result;
  }

  final chapters = <ChaoxingChapter>[];
  // ⚠ `div.fanyaChapter` 是**整页包裹**、`div.fanyaChapterWhite` 才是**章容器**：
  // 两个都选会把同一章算两遍（守卫抓到过）。优先白容器，没有再退回老版包裹。
  var blocks = doc.querySelectorAll('div.fanyaChapterWhite');
  if (blocks.isEmpty) blocks = doc.querySelectorAll('div.fanyaChapter');
  for (final block in blocks) {
    final parsed = _chapterOf(block);
    if (parsed != null) chapters.add(parsed);
  }
  // 兜底：没有 fanyaChapterWhite 时，直接把整页当一章解析（老版页面）。
  if (chapters.isEmpty) {
    final root = doc.querySelector('div.fanyaChapter') ?? doc.body;
    final chapter = root == null ? null : _chapterOf(root);
    if (chapter != null &&
        (chapter.sections.isNotEmpty || chapter.totalPoints > 0)) {
      chapters.add(chapter);
    }
  }

  final enc = doc.querySelector('#enc')?.attributes['value']?.trim() ?? '';
  return ChaoxingCourseProgress(
    courseId: courseId,
    courseName: courseName,
    chapters: chapters,
    enc: enc,
  );
}

/// 从一个章容器里抠出章名 / 章号 / 进度 / 节列表。
ChaoxingChapter? _chapterOf(Element block) {
  final head = block.querySelector('.xs_head_name');
  final counts = _pointsOf(head?.text ?? '');
  final percent = _percentOf(block);

  // 章名 = 顶层 `.chapter_unit` 里**第一个** `.catalog_name`（节在 `.catalog_level` 里）。
  final unit = block.querySelector('.chapter_unit') ?? block;
  final index = _text(unit.querySelector('.catalog_num em, .catalog_num span'));
  Element? titleNode;
  for (final item in unit.children) {
    final found = item.querySelector('.catalog_name.newCatalog_name, .catalog_name');
    if (found != null) {
      titleNode = found;
      break;
    }
  }
  titleNode ??= unit.querySelector('.catalog_name.newCatalog_name, .catalog_name');
  final name = _text(titleNode);

  // 节：`.catalog_level ul > li` 里每一项。
  final sections = <ChaoxingChapterSection>[];
  for (final li in block.querySelectorAll('.catalog_level li')) {
    final title = li.querySelector('.catalog_name.newCatalog_name, .catalog_name');
    if (title == null) continue;
    final code = _text(title.querySelector('.catalog_sbar'));
    // 节名 = clicktitle 的文本去掉节号。
    var label = _text(title);
    if (code.isNotEmpty && label.startsWith(code)) {
      label = label.substring(code.length).trim();
    }
    final pending = _pendingOf(li);
    final knowledgeId = RegExp(r"toOld\([^,]+,\s*'?(\d+)'?")
        .firstMatch(li.querySelector('.chapter_item')?.attributes['onclick'] ?? '')
        ?.group(1) ?? '';
    if (label.isEmpty && code.isEmpty) continue;
    sections.add(
      ChaoxingChapterSection(code: code, name: label, pendingPoints: pending,
        knowledgeId: knowledgeId),
    );
  }

  if (name.isEmpty && sections.isEmpty && counts.total <= 0) return null;
  return ChaoxingChapter(
    index: index,
    name: name,
    donePoints: counts.done,
    totalPoints: counts.total,
    percent: percent,
    sections: sections,
  );
}

/// `已完成任务点: 0/2` → (done: 0, total: 2)。
({int done, int total}) _pointsOf(String text) {
  final m = RegExp(r'(\d+)\s*/\s*(\d+)').firstMatch(text);
  if (m == null) return (done: 0, total: 0);
  return (
    done: int.tryParse(m.group(1)!) ?? 0,
    total: int.tryParse(m.group(2)!) ?? 0,
  );
}

/// 进度条宽度 `style="width:0%"` → 0（0~100）。
int _percentOf(Element block) {
  final bar = block.querySelector('.catalog_ressbar_width');
  final style = bar?.attributes['style'] ?? '';
  final m = RegExp(r'width:\s*(\d+)').firstMatch(style);
  final v = int.tryParse(m?.group(1) ?? '') ?? 0;
  return v.clamp(0, 100);
}

/// 一节的「待完成任务点」数：优先 `N个待完成任务点`，回落 `.catalog_points_yi` 的数字。
int _pendingOf(Element li) {
  final tip = _text(li.querySelector('.bntHoverTips'));
  final m = RegExp(r'(\d+)\s*个待完成').firstMatch(tip);
  if (m != null) return int.tryParse(m.group(1)!) ?? 0;
  final v = int.tryParse(_text(li.querySelector('.catalog_points_yi'))) ?? 0;
  return v;
}

String _text(Node? node) {
  if (node == null) return '';
  final raw = node.text ?? '';
  return raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}
