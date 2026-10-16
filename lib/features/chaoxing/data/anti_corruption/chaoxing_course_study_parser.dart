/// 学习通 · 课程页「**学习记录**」解析（2026-10-17 立）。
///
/// ## 数据来源（实测）
/// 课程页壳里 `pageHeader=6` 那个 tab，它的 `data-url` =
/// `https://stat2-ans.chaoxing.com/study-data/index`，但**必须按壳的 JS 配方拼参数**：
/// ```
/// GET /study-data/index?courseid=…&clazzid=…&cpi=…&ut=s&t=<毫秒时间戳>&stuenc=<壳里的 enc>
/// → 200 · 42 KB（服务端渲染）
/// ```
/// ⚠ 少了 `t` / `stuenc` 会回 **403 + 1302 B**（正文「您长时间没有操作，或没有此页面访问权限…
/// 1003 请尝试重新进入课程」）—— 2026-10-17 实测踩过，这就是当初判它「403 打不通」的真因。
/// `stuenc` 取**课程页里那个 `enc`**（我们从章节页 `#enc` 拿，见数据源的 `_stuencByCourse`）。
///
/// ## 实测 DOM
/// ```html
/// <div class="newBox">
///   <div class="whiteBg …"><div class="topFlex"><div class="userDetails">
///     …<div class="userInfo">学习记录 · 姓名</div></div></div></div>
///   <div class="waterfall_table">
///     <div class="waterfall_cell waterfall_cell_<id>">      <!-- 一张统计卡 -->
///       <div class="whiteBg clearfix">
///         <div class="title"><h2 class="fl">章节任务点</h2>
///           <div class="r-link fr"><a>详情</a></div></div>
///         <div class="list fl"><ul>
///           <li><h2><span class="strong">25</span> <span>%</span></h2><p>完成率</p></li>
///           <li><h2><span class="strong">3</span> <span>名</span></h2><p>当前排名</p></li>
///           <a><li class="class-rank"><p><span class="rank-icon"></span>班级排名 …</p></li></a>
///         </ul></div>
///         <div class="chartDiv fr"><div class="chart"></div>
///           <div class="chartNum"><p>任务点</p><h2><span></span>12 / 40</h2></div></div>
///       </div>
///     </div>
///     …（共 7 张：章节任务点 / 在线学习 / 课程积分 / 签到 / …）
///   </div>
/// </div>
/// ```
///
/// ⚠ 模型与解析器同文件（纯输出 DTO，无行为、不落 Hive —— 学习记录每次按需取）。
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// 统计卡里的一条指标（`25` + `%` + `完成率`）。
class ChaoxingStudyMetric {
  const ChaoxingStudyMetric({
    this.value = '',
    this.unit = '',
    this.label = '',
  });

  final String value;
  final String unit;
  final String label;

  bool get hasData => value.isNotEmpty || label.isNotEmpty;

  /// `25%` / `3 名` 这样的展示串。
  String get display {
    if (value.isEmpty) return label;
    if (unit.isEmpty) return value;
    // 单位是「%」时不加空格（`25%`），其它（「名」「次」「分」）加空格。
    return unit == '%' ? '$value$unit' : '$value $unit';
  }
}

/// 一张统计卡（章节任务点 / 在线学习 / 课程积分 / 签到 …）。
class ChaoxingStudyCard {
  const ChaoxingStudyCard({
    this.title = '',
    this.detailText = '',
    this.metrics = const [],
    this.rankText = '',
    this.chartLabel = '',
    this.chartValue = '',
  });

  /// 卡名（`.title h2`）。
  final String title;

  /// 右上角链接文字（通常是「详情」）。
  final String detailText;

  /// 指标列表（`.list li`）。
  final List<ChaoxingStudyMetric> metrics;

  /// 班级排名那一行（`li.class-rank p`）。
  final String rankText;

  /// 图表下方的标签（`.chartNum p`）。
  final String chartLabel;

  /// 图表下方的数值（`.chartNum h2`）。
  final String chartValue;

  bool get hasData =>
      title.isNotEmpty ||
      metrics.any((m) => m.hasData) ||
      chartValue.isNotEmpty;
}

/// 一门课的**学习记录**视图。
class ChaoxingCourseStudy {
  const ChaoxingCourseStudy({
    this.courseId = '',
    this.headerText = '',
    this.cards = const [],
  });

  final String courseId;

  /// 页头那行（`div.userInfo`，形如「学习记录 · 姓名」）。
  final String headerText;

  /// 统计卡（页面顺序）。
  final List<ChaoxingStudyCard> cards;

  int get cardCount => cards.length;

  bool get hasData => cards.isNotEmpty;

  /// 按卡名找一张卡（界面里做「章节任务点」这种重点卡时用）。
  ChaoxingStudyCard? cardOf(String keyword) {
    for (final c in cards) {
      if (c.title.contains(keyword)) return c;
    }
    return null;
  }
}

/// 解析「学习记录」页 HTML。
ChaoxingCourseStudy parseChaoxingCourseStudy(
  String html, {
  String courseId = '',
}) {
  if (html.trim().isEmpty) return ChaoxingCourseStudy(courseId: courseId);
  final Document doc;
  try {
    doc = html_parser.parse(html);
  } catch (_) {
    return ChaoxingCourseStudy(courseId: courseId);
  }

  final cards = <ChaoxingStudyCard>[];
  for (final cell in doc.querySelectorAll('div.waterfall_cell')) {
    // ⚠ 卡名只取 `h2`：写成 `.title h2, .title` 会先命中**父** `.title`，
    // 于是标题里带上右上角「详情」（守卫抓到过）。
    final head = cell.querySelector('.title h2');
    final title = head != null
        ? _text(head)
        : _text(cell.querySelector('.title'))?.replaceAll('详情', '').trim() ?? '';
    final metrics = <ChaoxingStudyMetric>[];
    for (final li in cell.querySelectorAll('.list li')) {
      if (li.classes.contains('class-rank')) continue;
      final head = li.querySelector('h2');
      final label = _text(li.querySelector('p'));
      var value = _text(head?.querySelector('.strong'));
      var unit = '';
      if (head != null) {
        // 单位 = h2 里除 `.strong` 之外的文字（`%` / `名` / `次` / `分`）。
        final others = [
          for (final s in head.querySelectorAll('span'))
            if (!s.classes.contains('strong')) _text(s),
        ].where((s) => s.isNotEmpty).toList();
        unit = others.isEmpty ? '' : others.first;
        if (value.isEmpty) value = _text(head);
      }
      final m = ChaoxingStudyMetric(
        value: value.replaceAll(unit, '').trim(),
        unit: unit,
        label: label,
      );
      if (m.hasData) metrics.add(m);
    }
    final card = ChaoxingStudyCard(
      title: title,
      detailText: _text(cell.querySelector('.title .r-link a')),
      metrics: metrics,
      rankText: _text(cell.querySelector('li.class-rank p')),
      chartLabel: _text(cell.querySelector('.chartNum p')),
      chartValue: _text(
        cell.querySelector('.chartNum h2') ?? cell.querySelector('.chartNum'),
      ),
    );
    if (card.hasData) cards.add(card);
  }

  return ChaoxingCourseStudy(
    courseId: courseId,
    headerText: _text(doc.querySelector('.userInfo')),
    cards: cards,
  );
}

String _text(Node? node) {
  if (node == null) return '';
  final raw = node.text ?? '';
  return raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}
