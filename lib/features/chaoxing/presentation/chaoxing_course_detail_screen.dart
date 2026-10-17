/// 学习通 · **课程页**（用户 2026-10-17：「每个课程都有一个这个页面，我希望你针对这个页面做可视化」
/// → 2026-10-17 二轮：「我只要你做**作业、资料、学习记录、讨论、章节**这几个模块」，按序落地）。
///
/// ## 这一页是什么
/// 用户给的是 mooc2 课程页壳
/// （`mooc2-ans.chaoxing.com/mooc2-ans/mycourse/stu?courseid=…&clazzid=…&cpi=…&enc=…&pageHeader=…`）——
/// 实测它是 **100 KB 的壳**：`pageHeader` 只决定 JS 高亮哪个 tab，**服务端 HTML 完全一样**；
/// 各 tab 的内容都靠 XHR/iframe 另取，地址登记在壳的 `data-url` 里。本页把它们合成**一页六块**：
///
/// | 分类 | 数据来源 | 成本 |
/// |---|---|---|
/// | 概览 | 已在手的快照（作业 / 签到 / 通知）+ 章进度 | 0 |
/// | 章节 | `/mooc2-ans/mycourse/studentcourse`（HTML） | 1 请求（进分类时取） |
/// | 作业 | 已在手的快照按课程过滤 | 0 |
/// | 资料 | `/mooc2-ans/coursedata/stu-datalist`（HTML 表格） | 1 请求 |
/// | 学习记录 | `stat2-ans.chaoxing.com/study-data/index`（HTML；**要 `t`+`stuenc`**） | 1~2 请求 |
/// | 讨论 | `groupweb.chaoxing.com`（独立系统） | **未打通** —— 见下 |
///
/// ⚠ **按分类取数**：只有切到某个分类时才会 watch 它的 provider（`keepAlive` 保证同进程内不重复取），
/// 所以「打开课程页」不会一次发四个请求。
///
/// ⚠ **讨论为什么只有说明**：讨论区是 `groupweb` 域**独立的一套**。我们能取到它的外壳页
/// （109 KB，含话题工具条与空态文案），但它的话题列表接口
/// `POST /course/topic/<bbsid>/getTopicList` 用我们手上的 `bbsid` 回
/// `{"status":false,"msg":"你没有权限操作"}` —— 它还要 `Discuss.circle` 自己的会话/参数
/// （见 `reverse_engineering/学习通接口.md` §12.8）。**不猜、不编**：这一块如实写「未打通」。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_study_parser.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';

/// 打开课程页（**全模块唯一入口**：课程列表的「课程页」按钮走它）。
Future<void> openChaoxingCourseDetail(
  BuildContext context,
  ChaoxingCourse course,
) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChaoxingCourseDetailScreen(course: course),
    ),
  );
}

/// 课程页的分类（顺序 = 分类条顺序）。
enum ChaoxingCourseTab {
  overview('概览'),
  chapters('章节'),
  works('作业'),
  material('资料'),
  study('学习记录'),
  discuss('讨论');

  const ChaoxingCourseTab(this.label);
  final String label;
}

/// 课程页：六个分类（概览 / 章节 / 作业 / 资料 / 学习记录 / 讨论）。
class ChaoxingCourseDetailScreen extends ConsumerStatefulWidget {
  const ChaoxingCourseDetailScreen({super.key, required this.course});

  final ChaoxingCourse course;

  @override
  ConsumerState<ChaoxingCourseDetailScreen> createState() =>
      _ChaoxingCourseDetailScreenState();
}

class _ChaoxingCourseDetailScreenState
    extends ConsumerState<ChaoxingCourseDetailScreen> {
  ChaoxingCourseTab _tab = ChaoxingCourseTab.overview;

  ChaoxingCourse get course => widget.course;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final snapshot =
        ref.watch(chaoxingControllerProvider).valueOrNull ??
        ChaoxingSnapshot.empty;
    final works = [
      for (final w in snapshot.works)
        if (w.courseId == course.courseId) w,
    ];
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(title: const Text('课程页'), centerTitle: false),
      body: FluentPageBackground(
        maxContentWidth: 800,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            FluentSpacing.lg,
            FluentSpacing.xl,
            FluentSpacing.lg,
            48,
          ),
          children: [
            // ── 头部 ──
            Text(
              course.displayName,
              style: FluentType.title.copyWith(color: p.textPrimary),
            ),
            const SizedBox(height: FluentSpacing.sm),
            Text(
              [
                if (course.termLabel.isNotEmpty) course.termLabel,
                '作业 ${works.length} 条',
              ].join(' · '),
              style: FluentType.caption.copyWith(color: p.textTertiary),
            ),
            const SizedBox(height: FluentSpacing.lg),

            // ── 分类条 ──
            FluentSelectorBar(
              items: [for (final t in ChaoxingCourseTab.values) t.label],
              selectedIndex: _tab.index,
              onChanged: (i) =>
                  setState(() => _tab = ChaoxingCourseTab.values[i]),
            ),
            const SizedBox(height: FluentSpacing.lg),

            // ── 分类内容（**只有当前分类会取数**）──
            ...switch (_tab) {
              ChaoxingCourseTab.overview => _overview(context, snapshot, works),
              ChaoxingCourseTab.chapters => [_chapters(context)],
              ChaoxingCourseTab.works => _worksSection(context, works, now),
              ChaoxingCourseTab.material => [_material(context)],
              ChaoxingCourseTab.study => [_study(context)],
              ChaoxingCourseTab.discuss => [_discuss(context)],
            },
          ],
        ),
      ),
    );
  }

  // ───────────────────────────── 概览 ─────────────────────────────

  List<Widget> _overview(
    BuildContext context,
    ChaoxingSnapshot snapshot,
    List<ChaoxingWork> works,
  ) {
    final p = fluent(context);
    final todo = works.where((w) => w.status.isOpen).length;
    final signs = snapshot.signs.where((s) => s.courseId == course.courseId).length;
    final notices =
        snapshot.notices.where((n) => n.courseId == course.courseId).length;
    return [
      FluentCard(
        padding: const EdgeInsets.all(FluentSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('这门课', style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
            const SizedBox(height: FluentSpacing.md),
            _kv(context, '作业', '${works.length} 条${todo > 0 ? ' · 待做 $todo 条' : ''}'),
            _kv(context, '签到', signs == 0 ? '无记录' : '$signs 次'),
            _kv(context, '通知', notices == 0 ? '无' : '$notices 条'),
          ],
        ),
      ),
      const SizedBox(height: FluentSpacing.md),
      Text(
        '上面四个分类各自按需取数（章节 / 资料 / 学习记录 各 1~2 个请求，切过去才取）；'
        '作业来自本机已取到的快照，不额外发请求。',
        style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
      ),
    ];
  }

  Widget _kv(BuildContext context, String k, String v) {
    final p = fluent(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(k, style: FluentType.caption.copyWith(color: p.textTertiary)),
          ),
          Expanded(
            child: Text(v, style: FluentType.body.copyWith(color: p.textPrimary)),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────── 章节 ─────────────────────────────

  Widget _chapters(BuildContext context) {
    final progress = ref.watch(chaoxingCourseProgressProvider(course.courseId));
    return progress.when(
      loading: () => _loadingCard(context, '正在取章节与任务点进度…（1 个请求）'),
      error: (e, _) => _errorCard(
        context,
        '章节进度没取到',
        e,
        () => ref.invalidate(chaoxingCourseProgressProvider(course.courseId)),
      ),
      data: (data) => _chapterView(context, data),
    );
  }

  Widget _chapterView(BuildContext context, ChaoxingCourseProgress data) {
    final p = fluent(context);
    if (!data.hasData) {
      return _plainCard(context, '学习通这一页没有给出可解析的章节（可能是空的目录）。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentCard(
          padding: const EdgeInsets.all(FluentSpacing.lg),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: CircularProgressIndicator(
                        value: data.percent / 100,
                        strokeWidth: 6,
                        backgroundColor: p.controlSecondary,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          data.percent >= 100 ? p.success : p.accent,
                        ),
                      ),
                    ),
                    Text(
                      '${data.percent}%',
                      style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FluentSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('任务点进度', style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
                    const SizedBox(height: FluentSpacing.xs),
                    Text(
                      '已完成 ${data.donePoints} / ${data.totalPoints}'
                      '${data.pendingSections.isEmpty ? ' · 都做完了' : ' · ${data.pendingSections.length} 节有未完成任务点'}',
                      style: FluentType.caption.copyWith(color: p.textTertiary),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('chaoxingRefreshCourseProgress'),
                tooltip: '重新取章节进度（1 个请求）',
                icon: Icon(Icons.refresh, size: 18, color: p.textTertiary),
                onPressed: () =>
                    ref.invalidate(chaoxingCourseProgressProvider(course.courseId)),
              ),
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.md),
        FluentCard(
          padding: const EdgeInsets.all(FluentSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < data.chapters.length; i++) ...[
                if (i > 0) const SizedBox(height: FluentSpacing.lg),
                _chapterTile(context, data.chapters[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '⚠ 学习通那一页一次只返回一章（带 searchKeyFlag 也一样），所以上面是本次拿到的那一章；'
          '「待完成任务点」与作业能否打开直接相关 —— 任务点没做完，学习通会拦住对应作业。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  Widget _chapterTile(BuildContext context, ChaoxingChapter chapter) {
    final p = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                chapter.display,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
            ),
            const SizedBox(width: FluentSpacing.sm),
            FluentTag(
              text: chapter.complete
                  ? '已完成'
                  : '${chapter.donePoints}/${chapter.totalPoints}',
              tone: chapter.complete ? p.success : p.textSecondary,
              background: chapter.complete ? p.successBg : p.controlSecondary,
            ),
          ],
        ),
        const SizedBox(height: FluentSpacing.sm),
        ClipRRect(
          borderRadius: FluentRadius.controlAll,
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                Expanded(
                  flex: chapter.percent <= 0 ? 0 : chapter.percent,
                  child: Container(color: chapter.complete ? p.success : p.accent),
                ),
                Expanded(
                  flex: 100 - chapter.percent <= 0 ? 0 : 100 - chapter.percent,
                  child: Container(color: p.controlSecondary),
                ),
              ],
            ),
          ),
        ),
        if (chapter.sections.isNotEmpty) ...[
          const SizedBox(height: FluentSpacing.sm),
          for (final s in chapter.sections)
            Padding(
              padding: const EdgeInsets.only(bottom: FluentSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    s.cleared ? Icons.check_circle_outline : Icons.circle_outlined,
                    size: 16,
                    color: s.cleared ? p.success : p.cautionDeep,
                  ),
                  const SizedBox(width: FluentSpacing.sm),
                  Expanded(
                    child: Text(s.display, style: FluentType.body.copyWith(color: p.textPrimary)),
                  ),
                  if (!s.cleared)
                    Text(
                      '${s.pendingPoints} 个待完成',
                      style: FluentType.caption.copyWith(color: p.cautionDeep),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  // ───────────────────────────── 作业 ─────────────────────────────

  List<Widget> _worksSection(
    BuildContext context,
    List<ChaoxingWork> works,
    DateTime now,
  ) {
    final p = fluent(context);
    if (works.isEmpty) {
      return [_plainCard(context, '这门课没有作业记录。')];
    }
    final open = works.where((w) => w.status.isOpen).toList();
    final closed = works.where((w) => !w.status.isOpen).toList();
    return [
      FluentCard(
        padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
        child: Column(
          children: [
            for (final w in [...open, ...closed])
              ChaoxingWorkRow(
                work: w,
                now: now,
                showCourse: false,
                onTap: () => openChaoxingWorkDetail(
                  context,
                  w,
                  now: now,
                  courseName: course.displayName,
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: FluentSpacing.sm),
      Text(
        '作业来自本机快照（逐课扫描的结果），点开可看状态与题目（题目按需取 2 个请求）。',
        style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
      ),
    ];
  }

  // ───────────────────────────── 资料 ─────────────────────────────

  Widget _material(BuildContext context) {
    final material = ref.watch(chaoxingCourseMaterialProvider(course.courseId));
    return material.when(
      loading: () => _loadingCard(context, '正在取资料清单…（1 个请求）'),
      error: (e, _) => _errorCard(
        context,
        '资料没取到',
        e,
        () => ref.invalidate(chaoxingCourseMaterialProvider(course.courseId)),
      ),
      data: (data) => _materialView(context, data),
    );
  }

  Widget _materialView(BuildContext context, ChaoxingCourseMaterial data) {
    final p = fluent(context);
    if (data.isEmpty) {
      return _plainCard(context, '这门课的资料页里没有可解析的条目（可能是空目录）。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentCard(
          padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
          child: Column(
            children: [
              for (var i = 0; i < data.rows.length; i++) ...[
                if (i > 0) const FluentDivider(),
                _materialRow(context, data.rows[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '资料清单来自学习通资料页（只读：这一页的「移动 / 删除」在本模块永不调用）；'
          '文件本体要回学习通下载。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  Widget _materialRow(BuildContext context, ChaoxingMaterialRow row) {
    final p = fluent(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: FluentSpacing.md,
        vertical: FluentSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_iconOf(row.extension), size: 18, color: p.textTertiary),
          const SizedBox(width: FluentSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FluentType.body.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: FluentSpacing.xs),
                Text(
                  [
                    if (row.size.isNotEmpty) row.size,
                    if (row.creator.isNotEmpty) row.creator,
                    if (row.time.isNotEmpty) row.time,
                  ].join(' · '),
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 按扩展名给图标（不用 emoji）。
  IconData _iconOf(String ext) {
    if (const {'mp4', 'avi', 'mov', 'mkv', 'flv'}.contains(ext)) {
      return Icons.movie_outlined;
    }
    if (const {'mp3', 'wav', 'm4a'}.contains(ext)) return Icons.audiotrack_outlined;
    if (const {'png', 'jpg', 'jpeg', 'gif', 'webp'}.contains(ext)) {
      return Icons.image_outlined;
    }
    if (const {'ppt', 'pptx'}.contains(ext)) return Icons.slideshow_outlined;
    if (const {'xls', 'xlsx'}.contains(ext)) return Icons.table_chart_outlined;
    if (const {'zip', 'rar', '7z'}.contains(ext)) return Icons.folder_zip_outlined;
    if (const {'pdf', 'doc', 'docx', 'txt', 'md'}.contains(ext)) {
      return Icons.description_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  // ───────────────────────────── 学习记录 ─────────────────────────────

  Widget _study(BuildContext context) {
    final study = ref.watch(chaoxingCourseStudyProvider(course.courseId));
    return study.when(
      loading: () => _loadingCard(context, '正在取学习记录…（1~2 个请求）'),
      error: (e, _) => _errorCard(
        context,
        '学习记录没取到',
        e,
        () => ref.invalidate(chaoxingCourseStudyProvider(course.courseId)),
      ),
      data: (data) => _studyView(context, data),
    );
  }

  Widget _studyView(BuildContext context, ChaoxingCourseStudy data) {
    final p = fluent(context);
    if (!data.hasData) {
      return _plainCard(context, '学习记录页里没有可解析的统计卡。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (data.remindText.isNotEmpty) ...[
          FluentCard(
            padding: const EdgeInsets.all(FluentSpacing.lg),
            child: FluentInfoBar(
              severity: FluentInfoSeverity.informational,
              title: '智能提醒',
              message: data.remindText,
            ),
          ),
          const SizedBox(height: FluentSpacing.md),
        ],
        for (var i = 0; i < data.cards.length; i++) ...[
          if (i > 0) const SizedBox(height: FluentSpacing.md),
          _studyCard(context, data.cards[i]),
        ],
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '学习记录来自 stat2 的统计接口（只读）：**这一页的 HTML 里数字全是空占位**，'
          '真值要一张卡打一次接口（页面拿 pEnc 1 个 + 四张卡各 1 个 = 本次 ${data.requests} 个请求）。'
          '${data.headerText.isEmpty ? '' : '页头：${data.headerText}。'}'
          '数字是这门课的真实统计（这门课没活动就是 0，不是我们没取到）。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  /// 近 N 天的小柱状图（`weekPv` 那种序列）。零值也画一条 2px 底线，免得看起来像缺数据。
  Widget _sparkBars(BuildContext context, ChaoxingStudyCard card) {
    final p = fluent(context);
    final maxV = card.series.fold<int>(1, (a, b) => b > a ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 44,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < card.series.length; i++) ...[
                if (i > 0) const SizedBox(width: FluentSpacing.xs),
                Expanded(
                  child: Tooltip(
                    message:
                        '${i < card.seriesLabels.length ? card.seriesLabels[i] : '第 ${i + 1} 天'}：'
                        '${card.series[i]} 次',
                    child: Container(
                      height: card.series[i] <= 0
                          ? 2
                          : (44 * card.series[i] / maxV).clamp(4, 44),
                      decoration: BoxDecoration(
                        color: card.series[i] <= 0 ? p.controlSecondary : p.accent,
                        borderRadius: FluentRadius.controlAll,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.xs),
        Text(
          card.seriesLabels.isEmpty
              ? '近 ${card.series.length} 天'
              : '${card.seriesLabels.first} → ${card.seriesLabels.last}',
          style: FluentType.caption.copyWith(color: p.textTertiary),
        ),
      ],
    );
  }

  Widget _studyCard(BuildContext context, ChaoxingStudyCard card) {
    final p = fluent(context);
    return FluentCard(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  card.title,
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                ),
              ),
              if (card.detailText.isNotEmpty)
                Text(
                  card.detailText,
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
            ],
          ),
          if (card.chartValue.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  card.chartValue,
                  style: FluentType.title.copyWith(color: p.accent),
                ),
                if (card.chartLabel.isNotEmpty) ...[
                  const SizedBox(width: FluentSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      card.chartLabel,
                      style: FluentType.caption.copyWith(color: p.textTertiary),
                    ),
                  ),
                ],
              ],
            ),
          ],
          if (card.series.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.md),
            _sparkBars(context, card),
          ],
          if (card.metrics.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.md),
            // ⚠ 用户 2026-10-17：「我希望全都显示」—— 指标一个不筛，全平铺；
            // 中文标签表里没有的字段用**原始键名**显示，并标「原始」以示区别。
            Wrap(
              spacing: FluentSpacing.lg,
              runSpacing: FluentSpacing.md,
              children: [
                for (final m in card.metrics)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 84),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.display,
                          style: FluentType.bodyStrong.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: FluentSpacing.xs),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                m.label,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: FluentType.caption.copyWith(
                                  color: p.textTertiary,
                                ),
                              ),
                            ),
                            if (m.raw) ...[
                              const SizedBox(width: FluentSpacing.xs),
                              Text(
                                '原始',
                                style: FluentType.caption.copyWith(
                                  color: p.textTertiary,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (card.rankText.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.sm),
            Text(
              card.rankText,
              style: FluentType.caption.copyWith(color: p.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  // ───────────────────────────── 讨论 ─────────────────────────────

  Widget _discuss(BuildContext context) {
    final p = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentCard(
          padding: const EdgeInsets.all(FluentSpacing.lg),
          child: FluentInfoBar(
            severity: FluentInfoSeverity.warning,
            title: '讨论区暂未接入',
            message:
                '讨论区是 groupweb 域独立的一套系统：我们**能**取到它的页面'
                '（外壳 + 话题工具条 + 空态文案都拿到了，那门课当时也确实没有话题），'
                '但它的话题列表接口 `POST /course/topic/<bbsid>/getTopicList` '
                '用我们手上的 bbsid 回「你没有权限操作」—— 它还要它自己的会话/参数。'
                '本模块不猜不编，所以这一块**只做说明**；要打通得再挖它一次（见接口档 §12.8）。',
          ),
        ),
        const SizedBox(height: FluentSpacing.md),
        Text(
          '为什么不一并把「发帖 / 回复」做进来：那是写操作 —— 本模块的红线是一条写请求都不发。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  // ───────────────────────────── 小件 ─────────────────────────────

  Widget _loadingCard(BuildContext context, String text) {
    final p = fluent(context);
    return FluentCard(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: FluentSpacing.md),
          Expanded(
            child: Text(
              text,
              style: FluentType.body.copyWith(color: p.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorCard(
    BuildContext context,
    String title,
    Object e,
    VoidCallback onRetry,
  ) {
    return FluentCard(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FluentInfoBar(
            severity: FluentInfoSeverity.warning,
            title: title,
            message: friendlyErrorText(e),
          ),
          const SizedBox(height: FluentSpacing.md),
          FluentButton(label: '重试', dense: true, onPressed: onRetry),
        ],
      ),
    );
  }

  Widget _plainCard(BuildContext context, String text) {
    final p = fluent(context);
    return FluentCard(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Text(
        text,
        style: FluentType.body.copyWith(color: p.textTertiary),
      ),
    );
  }
}
