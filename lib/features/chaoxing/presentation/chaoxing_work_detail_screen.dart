/// 学习通作业详情：独立阅读页、受控编辑与确认后提交。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_submit.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_attachment_screen.dart';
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
  int _lastQuestionCount = 0;

  ChaoxingWorkPaperKey get _paperKey => (
    courseId: widget.work.courseId, workId: widget.work.workId,
    answerId: widget.work.answerId, redit: widget.work.redit,
  );
  String get _course => (widget.courseName ?? widget.work.courseName).trim();

  String? _workClassId(AsyncValue<ChaoxingSnapshot> state) => state.valueOrNull
      ?.courses.where((course) => course.courseId == widget.work.courseId)
      .singleOrNull?.classId;

  ChaoxingWorkSubmissionBlock? _submissionBlock(
    ChaoxingWorkPaper paper, String? classId,
  ) => paper.submissionBlock(
    courseId: widget.work.courseId, classId: classId, workId: widget.work.workId,
  );

  bool _canWriteCurrentPaper(ChaoxingWorkPaper paper) {
    final current = ref.read(chaoxingWorkPaperProvider(_paperKey));
    return !current.isLoading && !current.hasError && identical(current.valueOrNull, paper) &&
        _submissionBlock(paper, _workClassId(ref.read(chaoxingControllerProvider))) == null;
  }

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
      _lastQuestionCount = 0;
      _allowPop = false;
    }
  }

  @override
  void dispose() { _editor.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    // Keep the submit adapter alive; receipts belong to this page instance.
    ref.watch(chaoxingWorkSubmitProvider.select((_) => null));
    final work = widget.work;
    final paper = ref.watch(chaoxingWorkPaperProvider(_paperKey));
    final loadedPaper = paper.valueOrNull;
    if (loadedPaper != null) _lastQuestionCount = loadedPaper.questionCount;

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
            FluentSpacing.lg, FluentSpacing.xl, FluentSpacing.lg, FluentSpacing.xl),
            children: [
              ChaoxingDetailHeader(
                title: work.title.isEmpty ? '（无标题）' : work.title,
                subtitle: _course,
              ),
              const SizedBox(height: FluentSpacing.lg),
              ChaoxingDetailSection(title: '作业信息', child:
                ChaoxingDetailMetadata(rows: [
                  ('状态', chaoxingWorkStatusText(work)),
                  ('开始时间', chaoxingMomentText(work.startAt)),
                  ('截止时间', chaoxingMomentText(work.dueAt)),
                  if (work.status.isOpen)
                    ('剩余时间', chaoxingCountdownText(work.dueAt, widget.now)),
                ])),
              const SizedBox(height: FluentSpacing.lg),
              _buildPaperCard(context, paper),
              if (!work.status.isOpen) ...[
                const SizedBox(height: FluentSpacing.lg),
                FluentInfoBar(
                  severity: work.status == ChaoxingWorkStatus.done
                      ? FluentInfoSeverity.success : FluentInfoSeverity.informational,
                  title: work.status == ChaoxingWorkStatus.done
                      ? '这门作业已完成' : '这门作业已提交',
                  message: work.status == ChaoxingWorkStatus.done
                      ? '如果学习通未返回已有作答，这里仍看不到你交了什么。'
                        '学习通允许的情况下，仍可修改答案后再次提交。'
                      : '等老师批阅。题目区显示学习通返回的已有作答；列表状态会在下次更新时同步。',
                ),
              ],
              const SizedBox(height: FluentSpacing.md),
              FluentInfoBar(title: '题目按需读取',
                message: '题目在打开本页时读取并缓存。有些作业需先完成章节任务点；'
                    '不能打开时会显示学习通给出的原话。暂存与正式提交仍需分别确认。'),
              const SizedBox(height: FluentSpacing.sm),
              Text('附件上传暂未接入。',
                style: FluentType.caption.copyWith(color: fluent(context).textTertiary)),
            ]),
        )),
        bottomNavigationBar: _buildActionBar(context, paper),
      ),
    );
  }

  Widget _buildPaperCard(BuildContext context,
      AsyncValue<ChaoxingWorkPaper> paper) => paper.when(
    loading: () => const FluentLoading(message: '正在到学习通取题目…'),
    error: (e, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FluentInfoBar(severity: FluentInfoSeverity.warning, title: '题目没取到',
        message: '${friendlyErrorText(e)}${_editor.dirty ? ' 你的编辑仍保留在本页。' : ''}'),
      const SizedBox(height: FluentSpacing.sm),
      FluentButton(label: '重试', onPressed: _busy ? null : _refreshPaper),
    ]),
    data: (paper) => _paperView(context, paper),
  );

  Widget _paperView(BuildContext context, ChaoxingWorkPaper paper) {
    final p = fluent(context);
    _editor.reconcile(paper);
    if (!paper.gate.open) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FluentInfoBar(severity: FluentInfoSeverity.warning,
          title: '这份作业现在打不开', message: '${paper.gate.blockedMessage}'
            '（学习通按「章节任务点」放行：把该章节的视频 / 阅读任务点做完再来看。）'),
        if (paper.attachments.isNotEmpty) ...[
          const SizedBox(height: FluentSpacing.lg),
          _attachmentSection(context, paper),
        ],
      ]);
    }
    if (!paper.hasQuestions) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const FluentInfoBar(title: '没有可显示的题目',
          message: '这一页里没有可解析的题目（学习通可能换了渲染方式）。'),
        if (paper.attachments.isNotEmpty) ...[
          const SizedBox(height: FluentSpacing.lg),
          _attachmentSection(context, paper),
        ],
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm, children: [
          Text('题目（${paper.questionCount}）',
            style: FluentType.subtitle.copyWith(color: p.textPrimary)),
          IconButton(key: const Key('chaoxingRefreshPaper'),
            tooltip: '重新取题目', icon: const Icon(Icons.refresh),
            onPressed: _busy ? null : _refreshPaper),
        ]),
      if (paper.scoreText.isNotEmpty) ...[
        const SizedBox(height: FluentSpacing.xs),
        Text(paper.scoreText,
          style: FluentType.caption.copyWith(color: p.textTertiary)),
      ],
      const SizedBox(height: FluentSpacing.md),
      for (final question in paper.questions) ...[
        ChaoxingWorkQuestionCard(question: question,
          controller: _editor.field(question.id), enabled: !_busy,
          onChanged: (_) => setState(() { _result = null; _error = null; })),
        const SizedBox(height: FluentSpacing.md),
      ],
      if (paper.attachments.isNotEmpty) _attachmentSection(context, paper),
    ]);
  }

  Widget _attachmentSection(BuildContext context, ChaoxingWorkPaper paper) {
    final p = fluent(context);
    return ChaoxingDetailSection(title: '作业附件（${paper.attachments.length}）',
      description: '下载后可保存；PDF和图片支持页内预览。',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final attachment in paper.attachmentFiles)
          FluentListRow(
            key: ValueKey('chaoxingWorkAttachment:${attachment.name}'),
            title: attachment.name,
            description: '查看或下载附件',
            leading: const Icon(Icons.attach_file),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openChaoxingAttachment(context,
              title: attachment.name,
              load: () async => (await ref.read(chaoxingRepositoryProvider.future))
                .downloadWorkAttachment(attachment, referer: paper.pageUrl)),
          ),
        for (final attachment in paper.attachments)
          if (!paper.attachmentFiles.any((file) => file.name == attachment))
            Padding(padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
              child: Text(attachment,
                style: FluentType.body.copyWith(color: p.textPrimary))),
      ]));
  }

  Widget _buildActionBar(BuildContext context,
      AsyncValue<ChaoxingWorkPaper> paperState) {
    final p = fluent(context);
    final paper = paperState.valueOrNull;
    final classId = ref.watch(chaoxingControllerProvider.select(_workClassId));
    final block = paper == null ? null : _submissionBlock(paper, classId);
    final canWrite = paper != null && block == null &&
        !paperState.isLoading && !paperState.hasError && !_busy;
    final questionCount = paper?.questionCount ?? _lastQuestionCount;
    final answered = paper == null ? 0 : _editor.answeredCount(paper);
    final result = _result;

    return SafeArea(top: false, child: Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 800),
      child: DecoratedBox(
        key: const Key('chaoxingWorkActionBar'),
        decoration: BoxDecoration(
          color: p.cardDefault,
          border: Border(top: BorderSide(color: p.strokeDivider)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            FluentSpacing.lg, FluentSpacing.sm, FluentSpacing.lg, FluentSpacing.sm),
          child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (result != null) ...[
              FluentInfoBar(key: const Key('chaoxingSubmitResultBar'),
                severity: result.ok ? FluentInfoSeverity.success : FluentInfoSeverity.warning,
                title: result.ok
                    ? (result.draft ? '暂存成功' : '正式提交成功')
                    : '平台未确认成功',
                message: result.ok
                    ? '${result.display} 作业列表将在下次同步后更新。'
                    : result.display),
              const SizedBox(height: FluentSpacing.sm),
            ],
            if (_error != null) ...[
              FluentInfoBar(key: const Key('chaoxingSubmitErrorBar'),
                severity: FluentInfoSeverity.warning, title: '尚未确认操作结果',
                message: '${friendlyErrorText(_error!)} 答案仍保留在本页。'
                  '请先重新读取学习通上的状态，再决定是否重试。'),
              const SizedBox(height: FluentSpacing.sm),
            ],
            Wrap(spacing: FluentSpacing.sm, runSpacing: FluentSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (paper != null && paper.gate.open && paper.hasQuestions) ...[
                Text('已答 $answered / $questionCount',
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
                Text('未答 ${questionCount - answered}',
                  style: FluentType.body.copyWith(color: p.textSecondary)),
              ] else
                Text(paperState.isLoading ? '正在读取题目'
                    : paperState.hasError ? '题目未读取，暂不可保存'
                    : '没有可提交的题目',
                  style: FluentType.body.copyWith(color: p.textSecondary)),
              FluentTag(text: _editor.dirty ? '有未暂存的修改' : '修改已保存',
                tone: _editor.dirty ? p.cautionDeep : p.textSecondary,
                background: _editor.dirty ? p.cautionBg : p.controlSecondary),
            ]),
            if (block != null && !paperState.isLoading && !paperState.hasError)
              Text('${block.message}，暂不可保存或提交。',
                style: FluentType.caption.copyWith(color: p.textSecondary)),
            const SizedBox(height: FluentSpacing.sm),
            Wrap(spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm,
              alignment: WrapAlignment.end, children: [
              FluentButton(key: const Key('chaoxingSaveDraftButton'),
                label: '暂存到学习通', icon: Icons.save_outlined,
                onPressed: canWrite ? () => _doSubmit(context, paper, draft: true) : null),
              FluentButton(key: const Key('chaoxingSubmitWorkButton'),
                label: '正式提交', icon: Icons.send, accent: true,
                onPressed: canWrite ? () => _doSubmit(context, paper, draft: false) : null),
            ]),
            const SizedBox(height: FluentSpacing.xs),
            Text('暂存不会正式提交；正式提交后不可撤回。两项操作均需单独确认。',
              style: FluentType.caption.copyWith(color: p.textTertiary)),
          ]),
        ),
      ),
      ),
    ));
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
    final paper = ref.read(chaoxingWorkPaperProvider(_paperKey)).valueOrNull;
    final canDraft = paper != null && _canWriteCurrentPaper(paper);
    final choice = await showDialog<String>(context: context, builder: (ctx) =>
      AlertDialog(scrollable: true, title: const Text('还有未暂存的修改'),
        content: Text(canDraft
          ? '可以先按原流程确认暂存；只有学习通明确回复成功后，才会离开本页。'
          : '当前题目或提交表单不可用，暂不能暂存。可以继续编辑或放弃修改后离开。'),
        actions: [
          TextButton(key: const Key('chaoxingKeepEditing'),
            onPressed: () => Navigator.of(ctx).pop('keep'), child: const Text('继续编辑')),
          TextButton(key: const Key('chaoxingDiscardAndLeave'),
            onPressed: () => Navigator.of(ctx).pop('discard'), child: const Text('放弃修改')),
          TextButton(key: const Key('chaoxingSaveAndLeave'),
            onPressed: canDraft ? () => Navigator.of(ctx).pop('save') : null,
            child: const Text('暂存后退出')),
        ]));
    _leavingPrompt = false;
    if (!mounted || choice == null || choice == 'keep') return;
    if (choice == 'save') {
      final saved = await _doSubmit(context, paper!, draft: true);
      if (!mounted || !saved || _editor.dirty) return;
    } else if (choice == 'discard') {
      _editor.prepareRefresh(keepEdits: false);
    } else {
      return;
    }
    _popAfterApproval();
  }

  void _popAfterApproval() {
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  /// Confirmation precedes request construction and send; busy covers the dialog too.
  Future<bool> _doSubmit(BuildContext context, ChaoxingWorkPaper paper, {
    required bool draft,
  }) async {
    if (_busy || !_canWriteCurrentPaper(paper)) return false;
    setState(() => _busy = true);
    var succeeded = false;
    try {
      final ok = await _confirmSubmit(context, paper: paper, draft: draft);
      if (!mounted || ok != true || !_canWriteCurrentPaper(paper)) return false;
      final request = buildChaoxingWorkSubmitRequest(formFields: paper.formFields,
        answers: _editor.answers(paper), draft: draft);
      final result = await ref.read(chaoxingWorkSubmitProvider.notifier)
          .submit(request: request, referer: paper.pageUrl);
      if (!mounted) return false;
      _result = result;
      _error = result == null
          ? (ref.read(chaoxingWorkSubmitProvider).error ??
              StateError('学习通没有返回明确的操作结果'))
          : null;
      if (result?.ok == true) {
        _editor.markSaved(paper);
        succeeded = true;
        ref.invalidate(chaoxingWorkPaperProvider(_paperKey));
      }
    } catch (e) {
      if (mounted) { _error = e; _result = null; }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return succeeded;
  }

  Future<bool?> _confirmSubmit(BuildContext context, {
    required ChaoxingWorkPaper paper, required bool draft,
  }) {
    final confirmation = ChaoxingWorkConfirmation(
      draft: draft,
      workTitle: widget.work.title,
      courseName: _course,
      questionCount: paper.questionCount,
      answeredCount: _editor.answeredCount(paper),
    );
    return showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(confirmation.title),
      content: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('作业：${confirmation.workLabel}'),
          if (confirmation.courseName.isNotEmpty) ...[
            const SizedBox(height: FluentSpacing.sm),
            Text('课程：${confirmation.courseName}'),
          ],
          const SizedBox(height: FluentSpacing.sm),
          Text(confirmation.progressText),
          const SizedBox(height: FluentSpacing.lg),
          Text(confirmation.consequence),
        ]),
      actions: [
        TextButton(key: const Key('chaoxingSubmitCancel'),
          onPressed: () => Navigator.of(ctx).pop(false), child: Text(confirmation.cancelLabel)),
        FilledButton(key: const Key('chaoxingSubmitConfirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmation.confirmLabel)),
      ],
    ));
  }
}
