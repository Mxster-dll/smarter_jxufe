/// 学习通作业详情：独立阅读页、受控编辑与确认后提交。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_work_question.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/editor_work_answers.dart';

/// 全模块唯一的作业详情入口。
Future<void> openChaoxingWorkDetail(BuildContext context, ChaoxingWork work, {
  required DateTime now, String? courseName,
}) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
  ChaoxingWorkDetailScreen(work: work, now: now, courseName: courseName)));

class ChaoxingWorkDetailScreen extends ConsumerStatefulWidget {
  const ChaoxingWorkDetailScreen({super.key, required this.work,
    required this.now, this.courseName});
  final ChaoxingWork work;
  final DateTime now;
  final String? courseName;

  @override
  ConsumerState<ChaoxingWorkDetailScreen> createState() =>
      _ChaoxingWorkDetailScreenState();
}

class _ChaoxingWorkDetailScreenState extends ConsumerState<ChaoxingWorkDetailScreen> {
  ChaoxingWorkEditor _editor = ChaoxingWorkEditor();
  bool _busy = false;
  bool _allowPop = false;
  bool _leavingPrompt = false;
  ChaoxingWorkSubmitResult? _result;
  Object? _error;

  ChaoxingWorkPaperKey get _paperKey => (
    courseId: widget.work.courseId, workId: widget.work.workId,
    answerId: widget.work.answerId, redit: widget.work.redit,
  );
  String get _course => (widget.courseName ?? widget.work.courseName).trim();

  @override
  void didUpdateWidget(covariant ChaoxingWorkDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.work;
    final next = widget.work;
    if (old.courseId != next.courseId || old.workId != next.workId ||
        old.answerId != next.answerId || old.redit != next.redit) {
      _editor.dispose();
      _editor = ChaoxingWorkEditor();
      _result = null;
      _error = null;
      _allowPop = false;
    }
  }

  @override
  void dispose() { _editor.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    // 保持既有提交适配器存活；结果属于本页面，不能显示另一份作业的回执。
    ref.watch(chaoxingWorkSubmitProvider.select((_) => null));
    final p = fluent(context);
    final work = widget.work;
    return PopScope(
      canPop: _allowPop || (!_busy && !_editor.dirty),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('作业详情'), centerTitle: false),
        body: SafeArea(top: false, child: FluentPageBackground(
          maxContentWidth: 800,
          child: ListView(padding: const EdgeInsets.fromLTRB(
            FluentSpacing.lg, FluentSpacing.xl, FluentSpacing.lg, 48),
            children: [
              ChaoxingDetailHeader(
                title: work.title.isEmpty ? '（无标题）' : work.title,
                subtitle: [if (_course.isNotEmpty) _course,
                  if (work.dueAt != null) '截止 ${chaoxingMomentText(work.dueAt)}'].join(' · '),
                tags: [ChaoxingWorkStatusChip(work: work, now: widget.now)],
              ),
              const SizedBox(height: FluentSpacing.xl),
              ChaoxingDetailSection(title: '关键信息', child:
                ChaoxingDetailMetadata(rows: [
                  ('状态', chaoxingWorkStatusText(work)),
                  if (_course.isNotEmpty) ('课程', _course),
                  ('开始时间', chaoxingMomentText(work.startAt)),
                  ('截止时间', chaoxingMomentText(work.dueAt)),
                  if (work.status.isOpen)
                    ('剩余', chaoxingCountdownText(work.dueAt, widget.now)),
                ])),
              const SizedBox(height: FluentSpacing.xl),
              _buildPaperCard(context),
              if (!work.status.isOpen) ...[
                const SizedBox(height: FluentSpacing.xl),
                FluentInfoBar(
                  severity: work.status == ChaoxingWorkStatus.done
                      ? FluentInfoSeverity.success : FluentInfoSeverity.informational,
                  title: work.status == ChaoxingWorkStatus.done
                      ? '这门作业已完成' : '这门作业已提交',
                  message: work.status == ChaoxingWorkStatus.done
                      ? '${chaoxingWorkStatusText(work)}。如果学习通未返回已有作答，'
                        '这里仍看不到你交了什么。学习通允许的情况下，仍可修改答案后再次提交。'
                      : '等老师批阅。题目区显示学习通返回的已有作答；列表状态会在下次更新时同步。',
                ),
              ],
              const SizedBox(height: FluentSpacing.xl),
              FluentInfoBar(title: '题目是打开这一页时自动取的',
                message: '题目会按需读取并缓存。有些作业需要先完成章节任务点，'
                    '不能打开时会显示学习通给出的原因。暂存与正式提交都需要你单独确认。'),
              const SizedBox(height: FluentSpacing.sm),
              Text('附件上传暂未接入。返回前请先暂存需要保留的修改。',
                style: FluentType.caption.copyWith(color: p.textTertiary)),
            ]),
        )),
      ),
    );
  }

  Widget _buildPaperCard(BuildContext context) {
    final paper = ref.watch(chaoxingWorkPaperProvider(_paperKey));
    return paper.when(
      loading: () => const FluentLoading(message: '正在到学习通取题目…（2 个请求）'),
      error: (e, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FluentInfoBar(severity: FluentInfoSeverity.warning, title: '题目没取到',
          message: '${friendlyErrorText(e)}${_editor.dirty ? ' 你的编辑仍保留在本页。' : ''}'),
        const SizedBox(height: FluentSpacing.sm),
        FluentButton(label: '重试', onPressed: _busy ? null : _refreshPaper),
      ]),
      data: (paper) => _paperView(context, paper),
    );
  }

  Widget _paperView(BuildContext context, ChaoxingWorkPaper paper) {
    final p = fluent(context);
    _editor.reconcile(paper);
    if (!paper.gate.open) {
      return FluentInfoBar(severity: FluentInfoSeverity.warning,
        title: '这份作业现在打不开', message: '${paper.gate.blockedMessage}'
          '（学习通按「章节任务点」放行：把该章节的视频 / 阅读任务点做完再来看。）');
    }
    if (!paper.hasQuestions) {
      return const FluentInfoBar(title: '没有可显示的题目',
        message: '这一页里没有可解析的题目（学习通可能换了渲染方式）。');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm, children: [
          Text('题目', style: FluentType.subtitle.copyWith(color: p.textPrimary)),
          IconButton(key: const Key('chaoxingRefreshPaper'),
            tooltip: '重新取题目（2 个请求）', icon: const Icon(Icons.refresh),
            onPressed: _busy ? null : _refreshPaper),
        ]),
      Wrap(spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm, children: [
        FluentTag(text: '共 ${paper.questionCount} 题 · 已答 ${_editor.answeredCount(paper)}',
          tone: p.textSecondary, background: p.controlSecondary),
        if (_editor.dirty) FluentTag(text: '有未暂存的修改',
          tone: p.cautionDeep, background: p.cautionBg),
        if (paper.scoreText.isNotEmpty) Text(paper.scoreText,
          style: FluentType.caption.copyWith(color: p.textTertiary)),
      ]),
      const SizedBox(height: FluentSpacing.md),
      for (final question in paper.questions) ...[
        ChaoxingWorkQuestionCard(question: question,
          controller: _editor.field(question.id), enabled: !_busy,
          onChanged: (_) => setState(() { _result = null; _error = null; })),
        const SizedBox(height: FluentSpacing.md),
      ],
      if (paper.attachments.isNotEmpty) ...[
        ChaoxingDetailSection(title: '作业附件（${paper.attachments.length}）',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final attachment in paper.attachments)
              Padding(padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
                child: Text(attachment, style: FluentType.body.copyWith(color: p.textPrimary))),
          ])),
        const SizedBox(height: FluentSpacing.xl),
      ],
      _submitSection(context, paper),
    ]);
  }

  Widget _submitSection(BuildContext context, ChaoxingWorkPaper paper) {
    if (!paper.canBuildSubmission) {
      return const FluentInfoBar(severity: FluentInfoSeverity.warning,
        title: '这一页不能提交', message: '学习通没有提供完整的作答表单。'
          '为避免错误提交，这里保留阅读功能，请到学习通检查这份作业。');
    }
    return ChaoxingDetailSection(title: '保存与提交',
      description: _editor.dirty ? '修改尚未保存到学习通' : '答案与本页最近确认的保存状态一致',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_result != null) ...[
          FluentInfoBar(key: const Key('chaoxingSubmitResultBar'),
            severity: _result!.ok ? FluentInfoSeverity.success : FluentInfoSeverity.warning,
            title: _result!.ok ? '操作成功' : '没成功', message: _result!.display),
          const SizedBox(height: FluentSpacing.md),
        ],
        if (_error != null) ...[
          FluentInfoBar(key: const Key('chaoxingSubmitErrorBar'),
            severity: FluentInfoSeverity.warning, title: '尚未确认操作结果',
            message: '${friendlyErrorText(_error!)} 答案仍保留在本页。'
              '请先重新读取学习通上的状态，再决定是否重试。'),
          const SizedBox(height: FluentSpacing.md),
        ],
        Wrap(spacing: FluentSpacing.md, runSpacing: FluentSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center, children: [
          FluentButton(key: const Key('chaoxingSaveDraftButton'),
            label: '暂存到学习通', icon: Icons.save_outlined,
            onPressed: _busy ? null : () => _doSubmit(context, paper, draft: true)),
          FluentButton(key: const Key('chaoxingSubmitWorkButton'),
            label: '提交作业', icon: Icons.send, accent: true,
            onPressed: _busy ? null : () => _doSubmit(context, paper, draft: false)),
          if (_busy) const Text('正在处理，请稍候…'),
        ]),
        const SizedBox(height: FluentSpacing.md),
        const Text('暂存只保存答案，尚未提交；正式提交后不可撤回。两步都会先让你确认。'),
      ]));
  }

  Future<void> _refreshPaper() async {
    if (_busy) return;
    var keepEdits = true;
    if (_editor.dirty) {
      final choice = await showDialog<bool>(context: context, builder: (ctx) =>
        AlertDialog(scrollable: true, title: const Text('刷新时如何处理修改？'),
          content: const Text('本页有尚未暂存的修改。可以保留修改并读取最新题目，'
            '也可以丢弃修改，重新使用学习通上的答案。'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
            TextButton(key: const Key('chaoxingDiscardAndRefresh'),
              onPressed: () => Navigator.of(ctx).pop(false), child: const Text('丢弃修改并刷新')),
            FilledButton(key: const Key('chaoxingKeepAndRefresh'),
              onPressed: () => Navigator.of(ctx).pop(true), child: const Text('保留修改并刷新')),
          ]));
      if (!mounted || choice == null) return;
      keepEdits = choice;
    }
    _editor.prepareRefresh(keepEdits: keepEdits);
    setState(() { _result = null; _error = null; });
    ref.invalidate(chaoxingWorkPaperProvider(_paperKey));
  }

  Future<void> _requestLeave() async {
    if (_busy || _leavingPrompt || !mounted) return;
    _leavingPrompt = true;
    final leave = await showDialog<bool>(context: context, builder: (ctx) =>
      AlertDialog(scrollable: true, title: const Text('离开并放弃修改？'),
        content: const Text('这些修改还没有暂存到学习通。留在本页可以先暂存答案。'),
        actions: [
          TextButton(key: const Key('chaoxingKeepEditing'),
            onPressed: () => Navigator.of(ctx).pop(false), child: const Text('继续编辑')),
          FilledButton(key: const Key('chaoxingDiscardAndLeave'),
            onPressed: () => Navigator.of(ctx).pop(true), child: const Text('放弃修改并离开')),
        ]));
    _leavingPrompt = false;
    if (!mounted || leave != true) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  /// 确认在请求构建和提交之前；忙碌标记覆盖确认框，防止连续弹框和重复请求。
  Future<void> _doSubmit(BuildContext context, ChaoxingWorkPaper paper, {
    required bool draft,
  }) async {
    if (_busy || !paper.canBuildSubmission) return;
    setState(() => _busy = true);
    try {
      final ok = await _confirmSubmit(context, paper: paper, draft: draft);
      if (!mounted || ok != true) return;
      final request = buildChaoxingWorkSubmitRequest(formFields: paper.formFields,
        answers: _editor.answers(paper), draft: draft);
      final result = await ref.read(chaoxingWorkSubmitProvider.notifier)
          .submit(request: request, referer: paper.pageUrl);
      if (!mounted) return;
      _result = result;
      _error = result == null
          ? (ref.read(chaoxingWorkSubmitProvider).error ??
              StateError('学习通没有返回明确的操作结果'))
          : null;
      if (result?.ok == true) {
        _editor.markSaved(paper);
        ref.invalidate(chaoxingWorkPaperProvider(_paperKey));
      }
    } catch (e) {
      if (mounted) { _error = e; _result = null; }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirmSubmit(BuildContext context, {
    required ChaoxingWorkPaper paper, required bool draft,
  }) {
    final answered = _editor.answeredCount(paper);
    return showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(draft ? '暂存到学习通？' : '确认提交这份作业？'),
      content: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // AlertDialog 会询问固有宽度，这里仅放可计算固有尺寸的普通文本。
          Text('作业：${widget.work.title.isEmpty ? '（无标题）' : widget.work.title}'),
          if (_course.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.sm),
            Text('课程：$_course'),
          ],
          const SizedBox(height: FluentSpacing.sm),
          Text('已答 $answered / ${paper.questionCount} 题'
            ' · 未答 ${paper.questionCount - answered} 题'),
          const SizedBox(height: FluentSpacing.lg),
          Text(draft ? '答案会保存到学习通，但这一步不会正式提交；之后仍可继续修改。'
              : '这份作业会正式提交给学习通，提交后不可撤回。请确认答案都填好了再继续。'),
        ]),
      actions: [
        TextButton(key: const Key('chaoxingSubmitCancel'),
          onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
        FilledButton(key: const Key('chaoxingSubmitConfirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(draft ? '确认暂存' : '确认提交')),
      ],
    ));
  }
}
