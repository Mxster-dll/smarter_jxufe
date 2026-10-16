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

  bool get hasData =>
      title.isNotEmpty ||
      metrics.any((m) => m.hasData) ||
      chartValue.isNotEmpty ||
      series.isNotEmpty;
}

/// 一门课的**学习记录**视图。
class ChaoxingCourseStudy {
  const ChaoxingCourseStudy({
    this.courseId = '',
    this.headerText = '',
    this.cards = const [],
    this.remindText = '',
    this.requests = 0,
  });

  final String courseId;

  /// 页头那行（`div.userInfo`，形如「学习记录 · 姓名」）。
  final String headerText;

  /// 统计卡（页面顺序）。
  final List<ChaoxingStudyCard> cards;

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
/// **白名单口径**：只把这张表里的键显示成人话，其余数值键**不猜**（界面在脚注里说明
/// 「还有 N 项未展示的字段」），免得把 `cxClassAttachmentCount` 这种东西印给用户。
const Map<String, ({String label, String unit})> _studyMetricLabels = {
  // 章节任务点（GET /study-data/job）
  'job': (label: '已完成任务点', unit: '个'),
  'publishJobNum': (label: '发布任务点', unit: '个'),
  'jobPer': (label: '完成率', unit: '%'),
  'jobRank': (label: '当前排名', unit: '名'),
  'studentCount': (label: '班级人数', unit: '人'),
  'jobFinishLowRate': (label: '低于班级', unit: '%'),
  // 课程积分（POST /study-data/point）
  'ponits': (label: '课程积分', unit: '分'),
  'points': (label: '课程积分', unit: '分'),
  'activeLimit': (label: '积分上限', unit: '分'),
  'activityParticipationRate': (label: '活动参与率', unit: '%'),
  // 签到（POST /study-data/sign）
  'attendanceCount': (label: '出勤', unit: '次'),
  'attendCount': (label: '出勤', unit: '次'),
  'signCount': (label: '签到', unit: '次'),
  'leaveCount': (label: '请假', unit: '次'),
  'absentCount': (label: '缺勤', unit: '次'),
  'lateCount': (label: '迟到', unit: '次'),
  'earlyCount': (label: '早退', unit: '次'),
  'attendanceRate': (label: '出勤率', unit: '%'),
  'signRate': (label: '签到率', unit: '%'),
  // 在线学习（GET /study-data/weekPv）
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
  var ignored = 0;
  for (final e in map.entries) {
    final meta = _studyMetricLabels[e.key];
    final v = e.value;
    final isNumber = v is num;
    if (meta == null) {
      if (isNumber) ignored++;
      continue;
    }
    // `jobPer`/`jobFinishLowRate` 这类是小数（0.0 / 10.1），`job`/`ponits` 是整数。
    final text = v is num
        ? (v == v.roundToDouble() ? v.toInt().toString() : v.toString())
        : (v?.toString() ?? '');    if (text.isEmpty) continue;
    metrics.add(
      ChaoxingStudyMetric(value: text, unit: meta.unit, label: meta.label),
    );
  }
  if (metrics.isEmpty) return null;
  // ⚠ 稳定展示序：接口返回的键序不固定（实测 job 里 `job` 排在 `jobPer` 后面），
  // 直接按 JSON 键序画会让卡片顺序每次不一样 —— 按语义排（做完多少 → 发布多少 →
  // 完成率 → 排名 → 班级 → 对比），认不出的排最后。
  const order = [
    '已完成任务点', '发布任务点', '完成率', '出勤', '签到', '课程积分', '积分上限',
    '本周访问', '今日访问', '访问量', '学习时长', '章节学习次数',
    '当前排名', '班级人数', '低于班级', '活动参与率',
    '迟到', '早退', '请假', '缺勤', '出勤率', '签到率',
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
    rankText: ignored > 0 ? '另有 $ignored 项字段未展示' : '',
  );
}

/// **在线学习**卡（`GET /study-data/weekPv`）—— 实测它给的是**近 7 天**：
/// ```json
/// {"status":true,"data":{"counts":[2,…7 项],"dates":["10-17",…7 项]}}
/// ```
/// 所以这张卡同时出两个指标（本周合计 / 今日）与一条**序列**（界面画小柱状图）。
ChaoxingStudyCard? chaoxingStudyWeekPvCard(Object? json) {
  final map = _dataMapOf(json);
  if (map == null) return null;
  final counts = [
    for (final v in (map['counts'] as List? ?? const []))
      if (v is num) v.toInt(),
  ];
  if (counts.isEmpty) return null;
  final labels = [
    for (final v in (map['dates'] as List? ?? const [])) '$v',
  ];
  final total = counts.fold<int>(0, (a, b) => a + b);
  return ChaoxingStudyCard(
    title: '在线学习',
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

/// 取 `data` 子对象（没有就退回顶层）；不是 Map 返回 null。
Map<String, dynamic>? _dataMapOf(Object? json) {
  if (json is! Map) return null;
  final map = json.map((k, v) => MapEntry('$k', v));
  final data = map['data'];
  if (data is Map) return data.map((k, v) => MapEntry('$k', v));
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
