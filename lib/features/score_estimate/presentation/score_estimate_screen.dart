/// 分数估计 · 课程列表页（功能宫格入口）。
///
/// 多课程本地管理：每门课配置平时/期末占比与平时分项计数，
/// 点入详情页实时估算、反推与预警。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/settings_section.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/dio_providers.dart';
import '../../../core/storage/local_data_revision.dart';
import '../../../design/app_theme.dart';
import '../../../design/feature_palette.dart';
import '../data/ge_curriculum.dart';
import '../data/ge_deadline_reminders.dart';
import '../data/ge_prior_grades.dart';
import '../data/ge_providers.dart';
import '../data/ge_schedule_import.dart';
import '../data/ge_store.dart';
import '../data/ge_summary.dart';
import '../domain/ge_models.dart';
import 'ge_common.dart';
import 'ge_dialogs.dart';
import 'ge_memo_card.dart';
import 'ge_ratio_bar.dart';
import 'course_detail_screen.dart';
import 'ge_summary_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/app_card.dart';

class ScoreEstimateScreen extends ConsumerStatefulWidget {
  const ScoreEstimateScreen({super.key});

  @override
  ConsumerState<ScoreEstimateScreen> createState() =>
      _ScoreEstimateScreenState();
}

class _ScoreEstimateScreenState extends ConsumerState<ScoreEstimateScreen> {
  GeStore? _store;
  List<GeCourse> _courses = const [];

  /// 教务成绩缓存中的已出成绩（离线可读，用于合计总加权平均）。
  List<GePriorGrade> _prior = const [];

  /// 本专业培养方案的学分索引（加权用学分优先取这里）。
  GeCurriculumIndex _curriculum = const GeCurriculumIndex.empty();
  bool _loading = true;
  String? _error;
  bool _importing = false;

  /// 「按培养方案补齐学分」进行中（避免重复点击）。
  bool _creditsSyncing = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final store = await ref.read(geStoreProvider.future);
      final courses = await store.loadCourses();
      final prior = await ref.read(gePriorGradesProvider.future);
      final curriculum = await ref.read(geCurriculumIndexProvider.future);
      if (!mounted) return;
      setState(() {
        _store = store;
        _courses = courses;
        _prior = prior;
        _curriculum = curriculum;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '存储初始化失败：$e';
        _loading = false;
      });
    }
  }

  Future<void> _reload() async {
    final store = _store;
    if (store == null) return;
    final courses = await store.loadCourses();
    // 成绩页可能刚刷新过缓存 → 作废 provider 缓存后重读。
    ref.invalidate(gePriorGradesProvider);
    final prior = await ref.read(gePriorGradesProvider.future);
    if (!mounted) return;
    setState(() {
      _courses = courses;
      _prior = prior;
    });
  }

  /// 列表视图：顶部总加权平均汇总卡 + 逐课卡片（含当前分数与逐课贡献）。
  ///
  /// 总加权平均 = 成绩页全部已出成绩课程（按成绩页口径排除名单过滤）
  /// + 本模块已填期末的估计课程；同名课程以教务真实成绩计入，不重复。
  Widget _buildList(BuildContext context) {
    // 加权平均参与项 = 教务已出成绩（全量，排除名单已在读取层过滤）
    // + 本模块估计（同名课程由真实成绩计入，不重复；未填期末不计入）。
    // 估计侧学分用「培养方案优先」的有效学分（geEffectiveCredits）。
    final data = geSummarize(
      prior: _prior,
      courses: _courses,
      index: _curriculum,
    );
    final summary = data.summary;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 96),
      children: [
        GeWeightedSummaryCard(summary: summary),
        const SizedBox(height: 12),
        for (var i = 0; i < _courses.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _CourseCard(
            course: _courses[i],
            score: data.scores[i],
            onTap: () => _openDetail(_courses[i], data.scores[i].planCredits),
            onDelete: () => _deleteCourse(_courses[i]),
          ),
        ],
      ],
    );
  }

  // ---- 新建课程：弹窗填名称与占比 → 落库 → 进入详情配置分项 ----
  Future<void> _addCourse() async {
    final account = ref.read(currentAccountProvider);
    final draft = await showGeCourseDialog(
      context,
      title: '添加课程',
      initialName: '',
      initialDailyPercent: 30,
      initialCredits: 1,
    );
    if (draft == null || !mounted || ref.read(currentAccountProvider) != account) return;
    final course = await AppKernel.instance.addScoreEstimateCourse(
      account: account,
      name: draft.name,
      dailyPercent: draft.dailyPercent,
      credits: draft.credits,
      note: draft.note,
    );
    if (!mounted || ref.read(currentAccountProvider) != account) return;
    await _reload();
    if (!mounted || ref.read(currentAccountProvider) != account) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CourseDetailScreen(
          course: course,
          planCredits: _curriculum.creditsOf(course.ref.asRecord),
        ),
      ),
    );
    await _reload();
  }

  Future<void> _deleteCourse(GeCourse c) async {
    final account = ref.read(currentAccountProvider);
    final ok = await geConfirmDelete(
      context,
      title: '删除课程',
      message: '「${c.name}」及其全部平时分项与进度将被删除，无法恢复。',
    );
    if (!ok || !mounted || ref.read(currentAccountProvider) != account) return;
    final kernel = AppKernel.instance;
    try {
      await kernel.deleteScoreEstimateCourse(account: account, id: c.id);
    } catch (error) {
      _snack(friendlyErrorText(error));
      return;
    }
    if (!mounted || ref.read(currentAccountProvider) != account) return;
    // 截止提醒的排期也要立刻对齐（否则被删课程的提醒到点还会响）。
    await syncGeDeadlineReminders(
      courses: await kernel.loadScoreEstimateCourses(account),
    );
    await _reload();
  }

  Future<void> _openDetail(GeCourse c, double? planCredits) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CourseDetailScreen(
          course: c,
          planCredits: planCredits,
        ),
      ),
    );
    await _reload();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 按本专业培养方案补齐课程学分（先预览再写库，不静默改数据）。
  ///
  /// 学分的权威来源是培养方案：课表带来的学分可能缺失或与方案不一致
  /// （同名课在不同专业学分不同），这里把匹配到的课程学分写成本专业口径，
  /// 并列出未匹配的课程（如慕课/任选课）保留原学分。
  Future<void> _syncCreditsFromPlan() async {
    if (_creditsSyncing) return;
    final account = ref.read(currentAccountProvider);
    setState(() => _creditsSyncing = true);
    try {
      final sync = AppKernel.instance.scoreEstimateCreditSync(account);
      final preview = await sync.preview();
      if (!mounted || ref.read(currentAccountProvider) != account) return;
      if (preview == null) {
        _snack('未能读取本专业培养方案（需先在「教务」页登录并同步过学籍/培养方案），暂无法补齐学分。');
        return;
      }
      setState(() => _curriculum = preview.index);
      final changes = preview.changes;
      final unmatched = preview.unmatched;
      if (changes.isEmpty) {
        _snack(
          '全部课程的学分已与培养方案一致'
          '${unmatched.isEmpty ? '。' : '（另有 ${unmatched.length} 门未在方案中匹配到，保留原学分）。'}',
        );
        return;
      }

      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => _CreditSyncDialog(
          majorName: preview.index.majorName,
          changes: changes,
          unmatched: unmatched,
        ),
      );
      if (ok != true || !mounted || ref.read(currentAccountProvider) != account) return;
      final applied = await sync.apply(preview);
      if (!mounted || ref.read(currentAccountProvider) != account) return;
      await _reload();
      _snack(
        '已按培养方案更新 ${applied.length} 门课程的学分'
        '${unmatched.isEmpty ? '。' : '，另有 ${unmatched.length} 门未匹配保留原学分。'}',
      );
    } catch (e) {
      _snack(friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _creditsSyncing = false);
    }
  }

  Future<void> _importFromSchedule() async {
    if (_importing) return;
    final account = ref.read(currentAccountProvider);
    if (account.isEmpty) {
      _snack('尚未登录教务账号，无法读取课表。请先在「教务」页登录后再试。');
      return;
    }
    setState(() => _importing = true);
    try {
      final importer = AppKernel.instance.scoreEstimateScheduleImport(account);
      final preview = await importer.preview(now: DateTime.now());
      if (!mounted || ref.read(currentAccountProvider) != account) return;
      if (preview == null || preview.candidates.isEmpty) {
        _snack('本学期课表中的课程已全部添加过了。');
        return;
      }

      final term = preview.term;
      final termLabel = '${term.xn}-${term.xn + 1} 学年 · 第${term.xq + 1}学期';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => _ImportPreviewDialog(
          term: termLabel,
          fresh: preview.candidates,
          skipped: preview.skipped,
        ),
      );
      if (confirmed != true || !mounted ||
          ref.read(currentAccountProvider) != account) {
        return;
      }

      final added = await importer.apply(preview, now: DateTime.now());
      if (!mounted || ref.read(currentAccountProvider) != account) return;
      await _reload();
      _snack(added.isEmpty
          ? '预览中的课程已添加，无需重复导入。'
          : '已从课表导入 ${added.length} 门课程，点入可设置平时占比与分项。');
    } catch (e) {
      final text = '$e';
      final msg = (text.contains('timeout') || text.contains('timed out'))
          ? '教务服务器响应超时，请检查网络后重试。'
          : text.contains('凭证已失效')
          ? '登录教务的会话已过期，请先在「教务」页重新登录后再导入。'
          : text;
      _snack('课表拉取失败：$msg');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 云同步「从云端恢复」整体改写了本机落盘：偏好 store 自己订阅了 box 会跟上，
    // 但本页的课程列表是**读进 State** 的 → 靠这个版本号重读一次。
    ref.listen(localDataRevisionProvider, (_, _) => unawaited(_reload()));
    return Scaffold(
      appBar: paneAppBar(
        context,
        title: const Text('分数估计'),
        centerTitle: false,
        actions: _headerActions(context),
        // 本页读的是教务成绩缓存 → 相关设置是教务会话。
        settingsSections: const [SettingsSection.imsSession],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addCourse,
        icon: const Icon(Icons.add),
        label: const Text('添加课程'),
      ),
      body: PaneBody(
        actions: _headerActions(context),
        padding: const EdgeInsets.only(right: 12),
        child: _loading
            ? const AppLoadingState()
            : _error != null
            ? _ErrorRetry(message: _error!, onRetry: _init)
            : _courses.isEmpty
            ? _EmptyHint(
                accent: fp(context).cardAccent,
                onAdd: _addCourse,
                onImport: _importFromSchedule,
              )
            : _buildList(context),
      ),
    );
  }

  /// 原导航栏的三个按钮（补齐学分 / 从课表导入 / 计分模型说明）。
  ///
  /// 整页模式进 `AppBar.actions`；侧栏内嵌模式（面板首路由）由 `PaneBody` 下沉到
  /// 内容首行 —— 用户 2026-09-16 裁定：面板顶部不留 chrome（见 AGENTS.md §19）。
  List<Widget> _headerActions(BuildContext context) => [
    IconButton(
      tooltip: _creditsSyncing ? '正在读取培养方案…' : '按培养方案补齐学分',
      icon: _creditsSyncing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            )
          : const Icon(Icons.school_outlined),
      onPressed: _creditsSyncing ? null : _syncCreditsFromPlan,
    ),
    IconButton(
      tooltip: _importing ? '正在读取课表…' : '从课表导入',
      icon: _importing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            )
          : const Icon(Icons.playlist_add),
      onPressed: _importing ? null : _importFromSchedule,
    ),
    IconButton(
      tooltip: '计分模型说明',
      icon: const Icon(Icons.help_outline),
      onPressed: () => geShowModelSheet(context),
    ),
  ];
}

/// 课程卡片：名称 / 占比 / 分项数 / 当前分数与对总平均的贡献。
class _CourseCard extends StatelessWidget {
  final GeCourse course;
  final GeCourseScore score;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _CourseCard({
    required this.course,
    required this.score,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final calc = score.calculation;
    final hasParts = course.parts.isNotEmpty;
    final pending = score.kind == GeScoreKind.pending;

    final detail = hasParts
        ? '平时 ${geFmt(course.dailyPercent)}% · 平时均分 ${geFmt(calc.dailyMean)}'
              ' · ${course.parts.length} 个分项'
        : '平时 ${geFmt(course.dailyPercent)}% · 尚未配置平时分项 · 点此设置';
    // 分数来源已由右侧分数块标注，这里只报「学分 + 来源」与未计入原因，
    // 避免过长被省略号截断（窄屏卡片可用宽度约 200px）。
    final stateText = switch (score.pendingReason) {
      GePendingReason.noCredits => '学分为 0',
      GePendingReason.noFinal => '未填期末',
      null => '',
    };
    final creditsSource = switch (score.creditsSource) {
      GeCreditsSource.grades => '教务成绩',
      GeCreditsSource.curriculum => '培养方案',
      GeCreditsSource.course => '课程录入',
    };

    return AppCard(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: geCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: fp(context).cardAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.calculate_outlined,
                  size: 22,
                  color: fp(context).cardAccent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            course.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        // 有备忘录（文字 / 图片）→ 课程名后一个小图标。
                        if (course.memo.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          GeMemoBadge(memo: course.memo),
                        ],
                        // 估计计入的课无需胶囊；未计入 / 教务成绩各给一个。
                        if (score.kind != GeScoreKind.estimate) ...[
                          const SizedBox(width: 6),
                          _pill(context),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    // 构成占比细条：平时分按分项分值断开（点行进详情页可调比例）。
                    const SizedBox(height: 6),
                    GeRatioBar(
                      parts: course.parts,
                      dailyPercent: course.dailyPercent,
                      height: geRatioBarThinHeight,
                      gap: 1.5,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '学分 ${geFmt(score.credits)}'
                      '（$creditsSource）'
                      '${stateText.isEmpty ? '' : ' · $stateText'}',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: pending
                            ? AppColors.caution(context)
                            : scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              _scoreBlock(context),
              IconButton(
                tooltip: '删除课程',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, size: 20),
                color: scheme.onSurfaceVariant,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 右上角状态胶囊：暂不计入 / 教务成绩。
  Widget _pill(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (score.kind) {
      GeScoreKind.pending => ('暂不计入', AppColors.caution(context)),
      GeScoreKind.grades => ('教务成绩', AppColors.success(context)),
      GeScoreKind.estimate => ('', scheme.onSurfaceVariant),
    };
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  /// 右侧分数块：当前分数 + 分数来源 + 对加权平均的贡献。
  Widget _scoreBlock(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pending = score.kind == GeScoreKind.pending;
    final color = switch (score.kind) {
      GeScoreKind.grades => AppColors.success(context),
      GeScoreKind.estimate => fp(context).cardAccent,
      GeScoreKind.pending => scheme.onSurfaceVariant,
    };
    final label = switch (score.kind) {
      GeScoreKind.grades => '教务成绩',
      GeScoreKind.estimate => '估计总评',
      GeScoreKind.pending => '平时折算',
    };
    return SizedBox(
      width: 74,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            geFmt(score.score),
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              height: 1.15,
              color: color,
            ),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 1),
          Text(
            pending ? '未计入' : '贡献 ${geFmt(score.contribution, decimals: 2)}',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: pending
                  ? scheme.onSurfaceVariant
                  : fp(context).cardAccent.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final Color accent;
  final VoidCallback onAdd;
  final VoidCallback onImport;

  const _EmptyHint({
    required this.accent,
    required this.onAdd,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(Icons.calculate_outlined, size: 34, color: accent),
            ),
            const SizedBox(height: 16),
            const Text(
              '还没有课程',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '添加一门课，设置平时/期末占比与平时分项（计数 / 直接分数），\n即可实时估算总评、反推期末目标分数。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('添加课程'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.playlist_add),
              label: const Text('从本学期课表导入'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 导入预览确认弹窗。
class _ImportPreviewDialog extends StatelessWidget {
  final String term;
  final List<GeScheduleImportCandidate> fresh;
  final int skipped;

  const _ImportPreviewDialog({
    required this.term,
    required this.fresh,
    required this.skipped,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    return AlertDialog(
      scrollable: true,
      icon: const Icon(Icons.playlist_add, size: 26),
      title: const Text('从课表导入'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '将添加 $term 课表中的 ${fresh.length} 门课程'
            '${skipped > 0 ? '（已跳过 $skipped 门已存在）' : ''}：',
            style: style,
          ),
          const SizedBox(height: 2),
          // 注意：AlertDialog 内容不能用 ListView（IntrinsicWidth 约束），
          // 行直接展开，超出部分由 scrollable: true 的外层滚动兜底。
          for (final e in fresh)
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.menu_book_outlined,
                size: 18,
                color: scheme.primary,
              ),
              title: Text(
                e.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: e.teacher.isNotEmpty
                  ? Text(
                      e.teacher,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : null,
            ),
          const SizedBox(height: 6),
          Text('导入后默认平时 30% / 期末 70%，点入课程即可设置分项开始计分。', style: style),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text('导入 ${fresh.length} 门'),
        ),
      ],
    );
  }
}

/// 按培养方案补齐学分的确认弹窗：列出「课程 旧学分 → 新学分」与未匹配课程。
class _CreditSyncDialog extends StatelessWidget {
  final String majorName;
  final List<({GeCourse course, double next})> changes;
  final List<String> unmatched;

  const _CreditSyncDialog({
    required this.majorName,
    required this.changes,
    required this.unmatched,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    return AlertDialog(
      scrollable: true,
      icon: const Icon(Icons.school_outlined, size: 26),
      title: const Text('按培养方案补齐学分'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('培养方案：$majorName。以下 ${changes.length} 门课程的学分将更新：', style: style),
          const SizedBox(height: 2),
          // 注意：AlertDialog 内容不能用 ListView（IntrinsicWidth 约束），
          // 行直接展开，超出部分由 scrollable: true 的外层滚动兜底。
          for (final x in changes)
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              title: Text(
                x.course.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              trailing: Text(
                '${geFmt(x.course.credits)} → ${geFmt(x.next)} 学分',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fp(context).cardAccent,
                ),
              ),
            ),
          if (unmatched.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('未在培养方案中找到（保留原学分）：', style: style),
            const SizedBox(height: 2),
            Text(
              unmatched.join('、'),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text('学分只影响「总加权平均」，不影响单门课的估分与达线预警。', style: style),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text('更新 ${changes.length} 门'),
        ),
      ],
    );
  }
}

class _ErrorRetry extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorRetry({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 40),
          const SizedBox(height: 10),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 10),
          FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}
