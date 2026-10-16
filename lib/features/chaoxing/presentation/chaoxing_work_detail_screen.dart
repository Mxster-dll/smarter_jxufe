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

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';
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
class ChaoxingWorkDetailScreen extends StatefulWidget {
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
  State<ChaoxingWorkDetailScreen> createState() =>
      _ChaoxingWorkDetailScreenState();
}

class _ChaoxingWorkDetailScreenState extends State<ChaoxingWorkDetailScreen> {
  final TextEditingController _content = TextEditingController();

  /// 「提交作业」按过 —— 只用来弹一条「界面预览」提示。
  bool _submitPressed = false;

  /// 「选择文件」按过 —— 同理，只解释附件上传也没接。
  bool _attachPressed = false;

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
              title: '这里为什么没有题目',
              message:
                  '题目不在作业列表接口里，本页只显示作业的元信息（状态 / 起止时间 / 分数）。'
                  '学习通把题干放在作业页，且部分作业要求「先完成章节任务点」才允许打开 —— '
                  '这两种情况都要到学习通里看。',
            ),
          ],
        ),
      ),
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
