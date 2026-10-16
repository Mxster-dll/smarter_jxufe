/// 学习通 · 作业详情页（2026-10-11 立 · 由弹窗改成独立页 + Fluent 重做）。
///
/// **为什么改页**：用户原话「我希望点击作业/通知后不要显示浮窗，而是显示一个独立页面」
/// —— 详情里现在要放「提交作业」那一整块，420 宽的 `AlertDialog` 根本放不下；
/// 而且弹窗也是路由，关掉会让调用页收到 `didPopNext` 白刷一次（一次取数 ~70 个请求，
/// 见 §3「能 `await push` 就 `await push`」）。
///
/// **提交作业只做界面**（用户 2026-10-11：「我希望要允许提交作业（先只做UI）」）：
/// 本页不碰网络、不调仓库、不写学习通 —— 输入框与「选择文件」「提交作业」都只改本地
/// `setState`，并在界面上**如实说**（`FluentInfoBar`），**绝不装作提交成功**。
/// 守卫 = `test/chaoxing_screen_test.dart`「提交作业只做界面」。
///
/// 版面（Fluent · 口径见 `docs/agents/13` §13.10）：`FluentPageBackground(800)` +
/// ListView —— ① 头部（状态标签 + 28/600 标题 + 课程/截止）② 关键信息卡（行式 label/value，
/// 时间一律**绝对时刻** `chaoxingMomentText`）③ 提交作业卡（待做才有；已完成/待批阅给状态条）
/// ④ 只读脚注。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work_paper.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';

/// 打开作业详情页（**全模块唯一入口**：主页两个区块 /「全部作业」页 / 课程页 / 通知页
/// 都用它，别再自己 `Navigator.push` 或在页面里拼一个）。
///
/// [courseName] 非空时优先用它（按课分组时调用方手上有更准的课程名）。
Future<void> openChaoxingWorkDetail(
  BuildContext context,
  ChaoxingWork work, {
  required DateTime now,
  String? courseName,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChaoxingWorkDetailScreen(
        work: work,
        now: now,
        courseName: courseName,
      ),
    ),
  );
}

/// 作业详情页。
class ChaoxingWorkDetailScreen extends ConsumerStatefulWidget {
  const ChaoxingWorkDetailScreen({
    super.key,
    required this.work,
    required this.now,
    this.courseName,
  });

  final ChaoxingWork work;

  /// 倒计时 / 过期判定基准（调用方传进来，便于守卫喂固定时刻）。
  final DateTime now;

  final String? courseName;

  @override
  ConsumerState<ChaoxingWorkDetailScreen> createState() =>
      _ChaoxingWorkDetailScreenState();
}

class _ChaoxingWorkDetailScreenState
    extends ConsumerState<ChaoxingWorkDetailScreen> {
  final TextEditingController _content = TextEditingController();

  /// 「提交作业」按过 —— 只用来弹一条「界面预览」提示。
  bool _submitPressed = false;

  /// 「选择文件」按过 —— 同理，只解释附件上传也没接。
  bool _attachPressed = false;

  /// 「查看题目」按过 —— **点了才请求**（1~2 个请求，按需，不进刷新链）。
  bool _paperRequested = false;

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final work = widget.work;
    final now = widget.now;
    final overdue = work.isOverdueAt(now);
    final course = (widget.courseName ?? work.courseName).trim();

    return Scaffold(
      appBar: AppBar(title: const Text('作业详情'), centerTitle: false),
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
            // ── ① 头部 ──
            Row(
              children: [
                ChaoxingWorkStatusChip(work: work, now: now),
                if (overdue) ...[
                  const SizedBox(width: FluentSpacing.sm),
                  FluentTag(text: '已过期', tone: p.critical, background: p.criticalBg),
                ],
              ],
            ),
            const SizedBox(height: FluentSpacing.md),
            Text(
              work.title.isEmpty ? '（无标题）' : work.title,
              style: FluentType.title.copyWith(color: p.textPrimary),
            ),
            const SizedBox(height: FluentSpacing.sm),
            Text(
              [
                if (course.isNotEmpty) course,
                if (work.dueAt != null) '截止 ${chaoxingMomentText(work.dueAt)}',
              ].join(' · '),
              style: FluentType.caption.copyWith(color: p.textTertiary),
            ),
            const SizedBox(height: FluentSpacing.xl),

            // ── ② 关键信息 ──
            FluentCard(
              padding: const EdgeInsets.all(FluentSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '关键信息',
                    style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                  ),
                  const SizedBox(height: FluentSpacing.md),
                  _infoRow(context, '状态', chaoxingWorkStatusText(work)),
                  if (course.isNotEmpty) _infoRow(context, '课程', course),
                  _infoRow(context, '开始时间', chaoxingMomentText(work.startAt)),
                  _infoRow(context, '截止时间', chaoxingMomentText(work.dueAt)),
                  if (work.status.isOpen)
                    _infoRow(
                      context,
                      '剩余',
                      chaoxingCountdownText(work.dueAt, now),
                      tone: overdue ? p.critical : p.accent,
                    ),
                ],
              ),
            ),
            const SizedBox(height: FluentSpacing.md),

            // ── ②b 题目（**按需**：点「查看题目」才请求 1~2 次）──
            _buildPaperCard(context),
            const SizedBox(height: FluentSpacing.md),

            // ── ③ 提交区：**待做**才给表单（已完成 / 待批阅给状态条）──
            // ⚠ 过期**不**撤表单：学习通的「已过期」只表示过了截止，很多老师仍开着补交，
            // 摆一张用不了的表单更糟；改为在表单里挂一条「可能已关闭」的提示。
            if (work.status.isOpen)
              _buildSubmitCard(context, overdue: overdue)
            else
              _buildSubmittedCard(context),

            const SizedBox(height: FluentSpacing.md),

            // ── ④ 脚注 ──
            Text(
              '只读接入：作业信息来自学习通网页端（逐课扫描），本页不会修改学习通上的任何内容。',
              style: FluentType.caption.copyWith(
                height: 1.4,
                color: p.textTertiary,
              ),
            ),
            const SizedBox(height: FluentSpacing.sm),
            // 用户 2026-10-17 问「为什么作业界面看不到具体的题目」——把原因写在页面上，
            // 别让人以为是我们漏画了（实测口径见 `reverse_engineering/学习通接口.md` §12）：
            // 列表接口（`getAllWork`）**只有**行内那几个字段，题干在另一个页面
            // （`/mooc-ans/work/doHomeWorkNew`）；而且学习通对不少作业挂着
            // 「章节任务点未达标」的门控 —— 任务点没做完，连它自己都不给开。
            FluentInfoBar(
              severity: FluentInfoSeverity.informational,
              title: '题目要点「查看题目」才取',
              message:
                  '题干不在作业列表接口里（列表只有状态 / 起止 / 分数），要单独到学习通取一次'
                  '（约 1~2 个请求，只读）。另外有些作业学习通按「章节任务点」放行 —— '
                  '任务点没做完，它自己也不给开，那种会如实说明原因。',
            ),
          ],
        ),
      ),
    );
  }

  /// 题目卡：**点一下才请求**（`/work/isExpire` → 做题页，1~2 个请求）。
  ///
  /// 三种态都要如实区分（学习通原话优先）：
  /// - 还没点 → 说明 + 「查看题目」按钮（不偷偷请求：这个模块的配额纪律是每次取数都要看得见）；
  /// - `gate.open == false` → 学习通按章节任务点放行，照原话显示「章节任务点未完成 N%，不能做作业。」；
  /// - 拿到了 → 题目清单（题干 / 选项 / 我的作答）+ 附件。
  Widget _buildPaperCard(BuildContext context) {
    final p = fluent(context);
    final work = widget.work;
    if (!_paperRequested) {
      return FluentCard(
        padding: const EdgeInsets.all(FluentSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('题目', style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
            const SizedBox(height: FluentSpacing.sm),
            Text(
              '题干不在作业列表接口里。点下面按钮到学习通取一次（约 1~2 个请求，只读、绝不提交）。',
              style: FluentType.caption.copyWith(height: 1.4, color: p.textTertiary),
            ),
            const SizedBox(height: FluentSpacing.md),
            FluentButton(
              key: const Key('chaoxingLoadPaper'),
              label: '查看题目',
              icon: Icons.article_outlined,
              onPressed: () => setState(() => _paperRequested = true),
            ),
          ],
        ),
      );
    }

    final paper = ref.watch(
      chaoxingWorkPaperProvider((
        courseId: work.courseId,
        workId: work.workId,
        answerId: work.answerId,
        redit: work.redit,
      )),
    );
    return paper.when(
      loading: () => FluentCard(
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
                '正在到学习通取题目…（1~2 个请求）',
                style: FluentType.body.copyWith(color: p.textSecondary),
              ),
            ),
          ],
        ),
      ),
      error: (e, _) => FluentCard(
        padding: const EdgeInsets.all(FluentSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FluentInfoBar(
              severity: FluentInfoSeverity.warning,
              title: '题目没取到',
              message: friendlyErrorText(e),
            ),
            const SizedBox(height: FluentSpacing.md),
            FluentButton(
              label: '重试',
              dense: true,
              onPressed: () => ref.invalidate(
                chaoxingWorkPaperProvider((
                  courseId: work.courseId,
                  workId: work.workId,
                  answerId: work.answerId,
                  redit: work.redit,
                )),
              ),
            ),
          ],
        ),
      ),
      data: (paper) => _paperView(context, paper),
    );
  }

  /// 拿到（或门控）之后的题目视图。
  Widget _paperView(BuildContext context, ChaoxingWorkPaper paper) {
    final p = fluent(context);
    if (!paper.gate.open) {
      return FluentCard(
        padding: const EdgeInsets.all(FluentSpacing.lg),
        child: FluentInfoBar(
          severity: FluentInfoSeverity.warning,
          title: '这份作业现在打不开',
          // 照学习通原话 + 我们的话：这是学习通的业务门控，不是我们没实现。
          message:
              '${paper.gate.blockedMessage}'
              '（学习通按「章节任务点」放行：把该章节的视频 / 阅读任务点做完再来看。）',
        ),
      );
    }
    if (!paper.hasQuestions) {
      return FluentCard(
        padding: const EdgeInsets.all(FluentSpacing.lg),
        child: Text(
          '这一页里没有可解析的题目（学习通可能换了渲染方式）。',
          style: FluentType.body.copyWith(color: p.textTertiary),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentCard(
          padding: const EdgeInsets.all(FluentSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '题目',
                    style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                  ),
                  const SizedBox(width: FluentSpacing.sm),
                  FluentTag(
                    text: '共 ${paper.questionCount} 题 · 已答 ${paper.answeredCount}',
                    tone: p.textSecondary,
                    background: p.controlSecondary,
                  ),
                ],
              ),
              if (paper.scoreText.isNotEmpty) ...[
                const SizedBox(height: FluentSpacing.sm),
                Text(
                  paper.scoreText,
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
              ],
              const SizedBox(height: FluentSpacing.lg),
              for (var i = 0; i < paper.questions.length; i++) ...[
                if (i > 0) const SizedBox(height: FluentSpacing.xl),
                _questionTile(context, paper.questions[i]),
              ],
            ],
          ),
        ),
        if (paper.attachments.isNotEmpty) ...[
          const SizedBox(height: FluentSpacing.md),
          FluentCard(
            padding: const EdgeInsets.all(FluentSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '作业附件（${paper.attachments.length}）',
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: FluentSpacing.sm),
                for (final a in paper.attachments)
                  Padding(
                    padding: const EdgeInsets.only(bottom: FluentSpacing.xs),
                    child: Row(
                      children: [
                        Icon(Icons.attach_file, size: 16, color: p.textTertiary),
                        const SizedBox(width: FluentSpacing.sm),
                        Expanded(
                          child: Text(
                            a,
                            style: FluentType.body.copyWith(color: p.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: FluentSpacing.md),
        Text(
          '题目来自学习通做题页（只读展示）；「我的作答」是学习通回填的内容，'
          '本页不会提交、保存或修改任何答案。',
          style: FluentType.caption.copyWith(height: 1.4, color: p.textTertiary),
        ),
      ],
    );
  }

  /// 一道题：题号 + 题型 + 题干段落 + 选项 + 我的作答。
  Widget _questionTile(BuildContext context, ChaoxingWorkQuestion q) {
    final p = fluent(context);
    final kind = q.typeName.isNotEmpty ? q.typeName : q.label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            FluentTag(
              text: '第 ${q.index} 题',
              tone: p.accent,
              background: p.accentSubtle,
            ),
            if (kind.isNotEmpty) ...[
              const SizedBox(width: FluentSpacing.sm),
              Text(
                kind,
                style: FluentType.caption.copyWith(color: p.textTertiary),
              ),
            ],
          ],
        ),
        const SizedBox(height: FluentSpacing.sm),
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final s in q.stems)
                Padding(
                  padding: const EdgeInsets.only(bottom: FluentSpacing.xs),
                  child: Text(
                    s,
                    style: FluentType.body.copyWith(
                      height: 1.6,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              for (final o in q.options)
                Padding(
                  padding: const EdgeInsets.only(bottom: FluentSpacing.xs),
                  child: Text(
                    '· $o',
                    style: FluentType.body.copyWith(
                      height: 1.6,
                      color: p.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.sm),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(FluentSpacing.md),
          decoration: BoxDecoration(
            color: p.controlSecondary,
            borderRadius: FluentRadius.controlAll,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '我的作答',
                style: FluentType.caption.copyWith(color: p.textTertiary),
              ),
              const SizedBox(height: FluentSpacing.xs),
              SelectionArea(
                child: Text(
                  q.answered ? q.myAnswer : '（未作答 / 学习通没有回填）',
                  style: FluentType.body.copyWith(
                    height: 1.5,
                    color: q.answered ? p.textPrimary : p.textTertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoRow(BuildContext context, String label, String value, {Color? tone}) {
    final p = fluent(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: FluentType.caption.copyWith(color: p.textTertiary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: FluentType.body.copyWith(
                fontWeight: tone != null ? FontWeight.w600 : null,
                color: tone ?? p.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 提交区（**只有界面**）。
  Widget _buildSubmitCard(BuildContext context, {required bool overdue}) {
    final p = fluent(context);
    return FluentCard(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '提交作业',
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
              const SizedBox(width: FluentSpacing.sm),
              FluentTag(
                text: '仅界面预览',
                tone: p.cautionDeep,
                background: p.cautionBg,
              ),
            ],
          ),
          const SizedBox(height: FluentSpacing.sm),
          Text(
            '学习通的提交接口还没接上：下面这些控件**只做了界面** —— '
            '输入的内容与附件都不会上传，点「提交作业」也不会发送任何内容。',
            style: FluentType.caption.copyWith(
              height: 1.45,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: FluentSpacing.md),
          if (overdue) ...[
            const FluentInfoBar(
              severity: FluentInfoSeverity.warning,
              message: '已过截止时间：学习通那边可能已经关闭提交入口，'
                  '要不要补交以学习通页面为准。',
            ),
            const SizedBox(height: FluentSpacing.md),
          ],
          TextField(
            controller: _content,
            minLines: 4,
            maxLines: 8,
            style: FluentType.body.copyWith(color: p.textPrimary),
            decoration: InputDecoration(
              hintText: '输入作业内容…',
              hintStyle: FluentType.body.copyWith(color: p.textTertiary),
              filled: true,
              fillColor: p.controlDefault,
              contentPadding: const EdgeInsets.all(FluentSpacing.md),
              enabledBorder: OutlineInputBorder(
                borderRadius: FluentRadius.controlAll,
                borderSide: BorderSide(color: p.strokeControlDefault),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: FluentRadius.controlAll,
                borderSide: BorderSide(color: p.accent),
              ),
            ),
          ),
          const SizedBox(height: FluentSpacing.md),
          Row(
            children: [
              FluentButton(
                key: const Key('chaoxingSubmitPickFile'),
                label: '选择文件',
                icon: Icons.attach_file,
                dense: true,
                onPressed: () => setState(() => _attachPressed = true),
              ),
              const SizedBox(width: FluentSpacing.md),
              Expanded(
                child: Text(
                  '未选择任何文件',
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
              ),
            ],
          ),
          if (_attachPressed) ...[
            const SizedBox(height: FluentSpacing.md),
            const FluentInfoBar(
              key: Key('chaoxingSubmitAttachNotice'),
              severity: FluentInfoSeverity.warning,
              message: '附件上传同样还没接上 —— 这里不会打开文件选择器，也没有文件被选中。',
            ),
          ],
          const SizedBox(height: FluentSpacing.lg),
          Align(
            alignment: Alignment.centerRight,
            child: FluentButton(
              key: const Key('chaoxingSubmitButton'),
              label: '提交作业',
              icon: Icons.send,
              accent: true,
              onPressed: () => setState(() => _submitPressed = true),
            ),
          ),
          if (_submitPressed) ...[
            const SizedBox(height: FluentSpacing.md),
            const FluentInfoBar(
              key: Key('chaoxingSubmitPreviewNotice'),
              severity: FluentInfoSeverity.warning,
              message: '界面预览：提交功能尚未接入学习通，本次没有发送任何内容。',
            ),
          ],
        ],
      ),
    );
  }

  /// 已完成 / 待批阅 / 已过期：给状态条，不摆一张用不了的提交表单。
  Widget _buildSubmittedCard(BuildContext context) {
    final p = fluent(context);
    final work = widget.work;
    final done = work.status == ChaoxingWorkStatus.done;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentInfoBar(
          severity: done
              ? FluentInfoSeverity.success
              : FluentInfoSeverity.informational,
          title: done ? '这门作业已完成' : '这门作业已提交',
          message: done
              ? '${chaoxingWorkStatusText(work)}。'
                    '提交内容不在学习通的只读接口里，所以这里看不到你交了什么。'
              : '等老师批阅 —— 批阅结果要等下一轮扫描才会出现在作业列表里。',
        ),
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '这一档不提供重新提交界面：学习通网页端对已提交作业也只在原页面上改，'
          '本模块是只读接入，不会去动它。',
          style: FluentType.caption.copyWith(height: 1.4, color: p.textTertiary),
        ),
      ],
    );
  }
}
