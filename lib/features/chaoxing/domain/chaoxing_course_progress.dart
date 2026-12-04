/// 学习通 · **课程页**（章节与任务点进度）—— 2026-10-17 立。
///
/// ## 数据来源（实测）
/// 课程页（`mooc2-ans/mycourse/stu?…&pageHeader=6`）是个 **100 KB 的壳**：里面登记了 10 个 tab
/// 的数据地址（`data-url`）。「章节」那个是：
/// ```
/// GET https://mooc2-ans.chaoxing.com/mooc2-ans/mycourse/studentcourse
///     ?courseid=…&clazzid=…&cpi=…&enc=…&ut=s
/// ```
/// 返回的 HTML **服务端渲染**，结构（实测原子）：
/// ```html
/// <div class="fanyaChapterWhite">
///   <div class="chapter_head"><h2 class="xs_head_name">
///     <i class="catalog_points_yi"></i> 已完成任务点: <span>0</span>/2
///     <div class="catalog_jindu"><div class="catalog_ressbar">
///       <div class="catalog_ressbar_width" style="width:0%"></div>
///     </div></div>
///   </h2></div>
///   <div class="chapter_body"><div class="chapter_td"><div class="chapter_unit">
///     <div class="chapter_item">                        <!-- 章 -->
///       <div class="catalog_title"><div class="catalog_num"><em>1</em></div>
///         <div class="catalog_name newCatalog_name"><a class="clicktitle">章名</a></div>
///       </div>
///     </div>
///     <div class="catalog_level"><ul>
///       <li><div class="chapter_item">                  <!-- 节 -->
///         <div class="catalog_name newCatalog_name"><a class="clicktitle">
///           <span class="catalog_sbar">1.1</span> 节名</a></div>
///         <div class="catalog_task"><div class="catalog_jindu">
///           <span class="catalog_points_yi">1</span>
///           <span class="bntHoverTips">1个待完成任务点</span>
///         </div></div>
///       </div></li>
///     </ul></div>
///   </div></div></div>
/// </div>
/// ```
///
/// ⚠ **这一页一次只返回一章**（实测：带不带 `searchKeyFlag=1` 都只给第 1 章 + 它的节）。
/// 所以 [ChaoxingCourseProgress] 是「本次拿到的那一章」，不是全课程；界面要如实写。
/// 学习记录页的统计XHR需使用HTML中contextPath、pEnc和实际页面Referer。
library;

import 'chaoxing_course.dart';

/// 一个**任务点小节**（章下的一节）。
class ChaoxingChapterSection {
  const ChaoxingChapterSection({
    this.code = '',
    this.name = '',
    this.pendingPoints = 0,
    this.knowledgeId = '',
  });

  /// 节号（页面上的 `1.1`）。
  final String code;

  /// 节名。
  final String name;

  /// **待完成任务点**数（页面上的「N 个待完成任务点」）；0 = 都做完了或没任务点。
  final int pendingPoints;

  /// 学习通章节任务点的 knowledgeId；空值表示页面没有提供可靠入口。
  final String knowledgeId;

  bool get canOpen => knowledgeId.isNotEmpty;

  bool get cleared => pendingPoints <= 0;

  String get display => code.isEmpty ? name : '$code $name';
}

/// **一章**（[ChaoxingCourseProgress] 里的一项；实测一次只拿到一章）。
class ChaoxingChapter {
  const ChaoxingChapter({
    this.index = '',
    this.name = '',
    this.donePoints = 0,
    this.totalPoints = 0,
    this.percent = 0,
    this.sections = const [],
  });

  /// 章号（页面 `catalog_num em`，形如 `1`）。
  final String index;

  /// 章名。
  final String name;

  /// 已完成任务点数（`已完成任务点: X/Y` 的 X）。
  final int donePoints;

  /// 任务点总数（Y）。
  final int totalPoints;

  /// 进度百分比（页面进度条的 `width:N%`；0~100）。
  final int percent;

  /// 本节列表。
  final List<ChaoxingChapterSection> sections;

  bool get complete => totalPoints > 0 && donePoints >= totalPoints;

  /// 这一章还有几个任务点没做完（页面没给总数时回落「节的待完成数之和」）。
  int get pendingPoints {
    if (totalPoints > 0) return (totalPoints - donePoints).clamp(0, totalPoints);
    var sum = 0;
    for (final s in sections) {
      sum += s.pendingPoints;
    }
    return sum;
  }

  String get display => index.isEmpty ? name : '$index. $name';
}

/// 课程页的「章节与任务点」视图（一次请求的产物）。
class ChaoxingCourseProgress {
  const ChaoxingCourseProgress({
    this.courseId = '',
    this.courseName = '',
    this.chapters = const [],
    this.enc = '',
  });

  final String courseId;
  final String courseName;

  /// 本次拿到的章（实测**只有一章** —— 学习通这一页是按章返回的）。
  final List<ChaoxingChapter> chapters;

  final String enc;

  /// Whether the reader has the course and section information needed to open.
  bool canOpenSection(ChaoxingCourse course, ChaoxingChapterSection section) =>
      course.courseId.isNotEmpty && course.classId.isNotEmpty &&
      course.cpi.isNotEmpty && enc.isNotEmpty && section.canOpen;

  int get chapterCount => chapters.length;

  int get donePoints {
    var sum = 0;
    for (final c in chapters) {
      sum += c.donePoints;
    }
    return sum;
  }

  int get totalPoints {
    var sum = 0;
    for (final c in chapters) {
      sum += c.totalPoints;
    }
    return sum;
  }

  /// 总进度（0~100）；没有任务点时为 0。
  int get percent {
    if (totalPoints <= 0) return 0;
    return ((donePoints / totalPoints) * 100).round().clamp(0, 100);
  }

  /// 所有节里「还有待完成任务点」的那些（界面按课列「未达标」用）。
  List<ChaoxingChapterSection> get pendingSections => [
    for (final c in chapters)
      for (final s in c.sections)
        if (!s.cleared) s,
  ];

  bool get hasData => chapters.isNotEmpty;

  /// The upstream chapter page does not attest to full-course coverage.
  String get coverageNotice => hasData
      ? '学习通一次只返回一章，进度仅统计本次读取到的章节；'
          '「待完成任务点」与作业能否打开直接相关 —— 任务点没做完，学习通会拦住对应作业。'
      : '学习通这一页没有给出可解析的章节（可能是空的目录）。';

  String? get progressLabel {
    if (!hasData) return null;
    final pending = pendingSections.length;
    return '已完成 $donePoints / $totalPoints'
        '${pending == 0 ? ' · 都做完了' : ' · $pending 节有未完成任务点'}';
  }
}
