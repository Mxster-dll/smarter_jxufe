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
    this.raw = false,
  });

  final String value;
  final String unit;
  final String label;

  /// 这条是**接口原始键名**（我们的中文标签表里没有它）—— 界面据此加「原始字段」角标，
  /// 让人知道那是学习通的字段名、不是我们的说法。
  final bool raw;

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
    this.series = const [],
    this.seriesLabels = const [],
  });

  /// 卡名（`.title h2`）。
  final String title;

  /// 右上角链接文字（通常是「详情」）。
  final String detailText;

  /// 指标列表（`.list li` 或卡接口的 JSON 字段）。
  final List<ChaoxingStudyMetric> metrics;

  /// 班级排名那一行（`li.class-rank p`）。
  final String rankText;

  /// 图表下方的标签（`.chartNum p`）。
  final String chartLabel;

  /// 图表下方的数值（`.chartNum h2`）。
  final String chartValue;

  /// 序列（**近 7 天访问数**那种；界面画小柱状图）。
  final List<int> series;

  /// 序列对应的日期标签（`10-17` 这种）。
  final List<String> seriesLabels;

  String seriesDisplayLabel(int index) =>
      index < seriesLabels.length ? seriesLabels[index] : '第 ${index + 1} 天';

  bool get hasData =>
      title.isNotEmpty ||
      metrics.any((m) => m.hasData) ||
      chartValue.isNotEmpty ||
      series.isNotEmpty;
}

/// 统计端点没有返回可用数据时，对 GUI 和 CLI 使用同一个缺项标识。
class ChaoxingUnavailableStudyCard {
  const ChaoxingUnavailableStudyCard(this.id, this.title);

  final String id;
  final String title;
}

/// 一门课的**学习记录**视图。
class ChaoxingCourseStudy {
  static const emptyMessage = '学习记录页里没有可解析的统计卡。';
  static const unavailableTitle = '部分统计没取到';
  static const coverageNote = '统计已从学习通读取，页面上的空占位不作为数据。'
      '没有活动的指标可能为 0；未读取到的数据会单独说明。';

  const ChaoxingCourseStudy({
    this.courseId = '',
    this.headerText = '',
    this.cards = const [],
    this.unavailableCards = const [],
    this.remindText = '',
    this.requests = 0,
  });

  final String courseId;

  /// 页头那行（`div.userInfo`，形如「学习记录 · 姓名」）。
  final String headerText;

  /// 统计卡（页面顺序）。
  final List<ChaoxingStudyCard> cards;

  final List<ChaoxingUnavailableStudyCard> unavailableCards;

  /// 页面上「智能提醒」那段话（形如「章节任务点完成进度稍显滞后，低于班级 N% 的同学…」）。
  final String remindText;

  /// 这次取数实际发了几个请求（界面如实写；学习记录是**唯一**要 5 个的分类）。
  final int requests;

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

/// 学习记录页里**取卡数据要用的上下文**（2026-10-17 实测）。
///
/// ⚠ 关键事实：那一页 HTML 里的数字**全是空占位**（`span.strong` 恒为 `0`、
/// 「低于班级 __% 的同学」中间缺数），真值由 `/stat2/js/student/studyData.js`
/// 用 XHR 后填 —— 所以光解析 HTML 只能得到一堆 0（用户 2026-10-17 报「基本都是空数据」）。
/// 每个卡请求都要带上页面里的 `pEnc`（`statRequest.js` 的 `request()` 统一追加
/// `clazzid/courseid/cpi/ut/pEnc`），而 `pEnc` **不等于**章节页的 `enc`（实测不同值）。
class ChaoxingStudyContext {
  const ChaoxingStudyContext({
    this.pEnc = '',
    this.contextPath = '/stat2',
    this.remindText = '',
  });

  final String pEnc;
  final String contextPath;
  final String remindText;

  bool get usable => pEnc.isNotEmpty;
}

/// 从学习记录页 HTML 里抠出上下文（`#pEnc` / `#contextPath` / 智能提醒文案）。
ChaoxingStudyContext parseChaoxingStudyContext(String html) {
  if (html.trim().isEmpty) return const ChaoxingStudyContext();
  String field(String id) =>
      RegExp('id="$id"[^>]*value="([^"]*)"').firstMatch(html)?.group(1)?.trim() ??
      '';
  // 智能提醒：那段话在 `.tips`/`.remind` 一类的块里，取不到就算了。
  final doc = html_parser.parse(html);
  final remind = _text(
    doc.querySelector('.smartTips, .remindText, .tipsBox, #studyTaskRemind'),
  );
  return ChaoxingStudyContext(
    pEnc: field('pEnc'),
    contextPath: field('contextPath').isEmpty
        ? '/stat2'
        : field('contextPath'),
    remindText: remind,
  );
}

/// JSON 里认识的数值字段 → 中文指标名。
///
/// **2026-10-17 口径变更**（用户：「为什么会有『另有 N 项未展示』这种提示，我希望全都显示」）：
/// 这张表**只决定「叫什么名字」**，不再当白名单用 —— 表里没有的字段**原样显示键名**
/// （在 UI 里标注为「原始字段」），保证卡片上**一个数字都不漏**。
const Map<String, ({String label, String unit})> _studyMetricLabels = {
  // 章节任务点（GET /study-data/job —— 实测 13 个字段）
  'job': (label: '已完成任务点', unit: '个'),
  'publishJobNum': (label: '发布任务点', unit: '个'),
  'jobPer': (label: '完成率', unit: '%'),
  'jobFinishRate': (label: '任务点完成率', unit: '%'),
  'jobRank': (label: '当前排名', unit: '名'),
  'studentCount': (label: '班级人数', unit: '人'),
  'jobFinishLowRate': (label: '低于班级', unit: '%'),
  'isSlowJob': (label: '任务点偏慢', unit: ''),
  'liveJobCount': (label: '直播任务点', unit: '个'),
  'liveJobFinishCount': (label: '直播已完成', unit: '个'),
  'liveAttachmentCount': (label: '直播附件', unit: '个'),
  'cxClassJobCount': (label: '课程任务点', unit: '个'),
  'cxClassJobFinishCount': (label: '课程任务点已完成', unit: '个'),
  'cxClassAttachmentCount': (label: '课程附件', unit: '个'),
  // 课程积分（POST /study-data/point —— 实测 4 个字段）
  'ponits': (label: '课程积分', unit: '分'),
  'points': (label: '课程积分', unit: '分'),
  'activeLimit': (label: '积分上限', unit: '分'),
  'activityParticipationRate': (label: '活动参与率', unit: '%'),
  'bbsStatisticType': (label: '统计口径', unit: ''),
  // 签到（POST /study-data/sign —— 实测 11 个字段，全部对上）
  'attendanceCount': (label: '出勤', unit: '次'),
  'allCount': (label: '总次数', unit: '次'),
  'signPer': (label: '出勤率', unit: '%'),
  'lateCount': (label: '迟到', unit: '次'),
  'earlyCount': (label: '早退', unit: '次'),
  'absenceCount': (label: '缺勤', unit: '次'),
  'realAbsenceCount': (label: '实际缺勤', unit: '次'),
  'sickCount': (label: '病假', unit: '次'),
  'personnalCount': (label: '事假', unit: '次'),
  'publicCount': (label: '公假', unit: '次'),
  'overdueCount': (label: '已过期', unit: '次'),
  // 兼容别处见过的写法
  'attendCount': (label: '出勤', unit: '次'),
  'signCount': (label: '签到', unit: '次'),
  'leaveCount': (label: '请假', unit: '次'),
  'absentCount': (label: '缺勤', unit: '次'),
  'attendanceRate': (label: '出勤率', unit: '%'),
  'signRate': (label: '签到率', unit: '%'),
  // 在线学习（GET /study-data/weekPv —— counts/dates 走专用解析）
  'weekPv': (label: '本周访问', unit: '次'),
  'pv': (label: '访问量', unit: '次'),
  'studyTime': (label: '学习时长', unit: '分钟'),
  'learnTime': (label: '学习时长', unit: '分钟'),
  'chapterCount': (label: '章节学习次数', unit: '次'),
};

/// 把一张卡的 JSON 变成卡片。
///
/// 兼容两种形态：`{"status":true,"data":{…}}`（job 那种）与**扁平**（point/sign 那种，
/// 实测 `{"ponits":0,"activeLimit":300,…}` 直接摊在顶层）。
ChaoxingStudyCard? chaoxingStudyCardFromJson(
  String title, {
  Object? json,
  String detailText = '详情',
}) {
  final map = _dataMapOf(json);
  if (map == null) return null;
  final metrics = <ChaoxingStudyMetric>[];
  for (final e in map.entries) {
    final v = e.value;
    // 数组/对象不是「一个数」，交给各自的专用解析（如 weekPv 的 counts/dates）。
    if (v == null || v is Map || v is List) continue;
    final meta = _studyMetricLabels[e.key];
    // ⚠ 未知字段**也显示**（用户 2026-10-17：「我希望全都显示」）—— 名字就用原始键名。
    final label = meta?.label ?? e.key;
    final unit = meta?.unit ?? '';
    // 布尔（如 `isSlowJob`）显示成「是 / 否」；整数不带小数尾巴。
    final text = switch (v) {
      bool b => b ? '是' : '否',
      num n => n == n.roundToDouble() ? n.toInt().toString() : n.toString(),
      _ => v.toString().trim(),
    };
    if (text.isEmpty) continue;
    metrics.add(
      ChaoxingStudyMetric(
        value: text,
        unit: unit,
        label: label,
        raw: meta == null,
      ),
    );
  }
  if (metrics.isEmpty) return null;
  // ⚠ 稳定展示序：接口返回的键序不固定（实测 job 里 `job` 排在 `jobPer` 后面），
  // 直接按 JSON 键序画会让卡片顺序每次不一样 —— 按语义排（做完多少 → 发布多少 →
  // 完成率 → 排名 → 班级 → 对比），认不出的（原始键名）排最后。
  const order = [
    '已完成任务点', '发布任务点', '课程任务点', '课程任务点已完成', '直播任务点',
    '直播已完成', '任务点完成率', '完成率', '任务点偏慢',
    '出勤', '总次数', '出勤率', '签到', '签到率',
    '课程积分', '积分上限', '活动参与率', '统计口径',
    '本周访问', '今日访问', '访问量', '学习时长', '章节学习次数',
    '当前排名', '班级人数', '低于班级',
    '迟到', '早退', '请假', '缺勤', '实际缺勤', '病假', '事假', '公假', '已过期',
    '课程附件', '直播附件',
  ];
  metrics.sort((a, b) {
    final ia = order.indexOf(a.label);
    final ib = order.indexOf(b.label);
    if (ia < 0 && ib < 0) return 0;
    if (ia < 0) return 1;
    if (ib < 0) return -1;
    return ia.compareTo(ib);
  });
  return ChaoxingStudyCard(
    title: title,
    detailText: detailText,
    metrics: metrics,
    rankText: '',
  );
}

/// **在线学习**卡（`GET /study-data/weekPv`）—— 实测它给的是**近 7 天**：
/// ```json
/// {"status":true,"data":{"counts":[2,…7 项],"dates":["10-17",…7 项]}}
/// ```
/// 所以这张卡同时出两个指标（本周合计 / 今日）与一条**序列**（界面画小柱状图）。
ChaoxingStudyCard? chaoxingStudyWeekPvCard(
  Object? json, {
  String title = '在线学习',
}) {
  final map = _dataMapOf(json);
  if (map == null) return null;
  final rawCounts = map['counts'];
  if (rawCounts is! List || rawCounts.isEmpty ||
      rawCounts.any((v) => v is! num || !v.isFinite)) {
    return null;
  }
  final counts = [for (final v in rawCounts.cast<num>()) v.toInt()];
  final rawLabels = map['dates'];
  final labels = rawLabels is List && rawLabels.length == counts.length &&
          rawLabels.every((v) => v is String && v.trim().isNotEmpty)
      ? List<String>.from(rawLabels)
      : const <String>[];
  final total = counts.fold<int>(0, (a, b) => a + b);
  return ChaoxingStudyCard(
    title: title,
    detailText: '详情',
    metrics: [
      ChaoxingStudyMetric(value: '$total', unit: '次', label: '本周访问'),
      ChaoxingStudyMetric(value: '${counts.last}', unit: '次', label: '今日访问'),
    ],
    series: counts,
    seriesLabels: labels,
    chartValue: '$total',
    chartLabel: '本周访问',
  );
}

/// 区分带元数据的响应信封和真实的扁平指标，失败信息不能成为卡片。
Map<String, dynamic>? _dataMapOf(Object? json) {
  if (json is! Map) return null;
  final map = json.map((k, v) => MapEntry('$k', v));
  if (map['status'] == false) return null;
  if (map.containsKey('data') || map['status'] is bool) {
    final data = map['data'];
    return data is Map ? data.map((k, v) => MapEntry('$k', v)) : null;
  }
  return map;
}

/// 解析「学习记录」页 HTML（**兜底**：拿不到卡接口时用，数字会是 0 —— 见
/// [ChaoxingStudyContext] 的说明）。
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
        : _text(cell.querySelector('.title')).replaceAll('详情', '').trim();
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
