/// 学习通模块的共用小件（状态标签 / 作业行 / 通知行 / 课程行 / 区块卡）。
///
/// 口径（2026-10-11 起 = **Fluent**，用户 `/fluent-design` 立项「重构学习通页」）：
/// - 卡片一律 `FluentCard`（填充 + 1px 描边 + 8 圆角，静止态不投影）；
/// - 区块标题行 = 14/600（BodyStrong，`FluentType.bodyStrong`）+ 右侧计数/动作
///   —— **不用** `FluentSectionHeader`（那是 20/600 的**页面级**分节标题，卡片里太重）；
/// - 行件 = `FluentTappableRow`（hover `controlSecondary` / pressed `controlTertiary`、
///   4px 圆角、触摸可用）；点开详情的提示仍是 `Icons.chevron_right`（守卫钉着）；
/// - 状态标签 = `FluentTag`（4px 圆角 + 语义色淡底）—— **不再是 999 药丸**：
///   Fluent 只有两档圆角（控件 4 / 浮层 8，见 `docs/agents/13` 硬约束）；
/// - 状态色是**语义色**（待做 = accent「要你动手」、待批阅 = 中性「等老师」、
///   已完成 = success、已过期 = critical），不是装饰性强调色；
/// - 间距一律 4 的倍数（`FluentSpacing`），字重只用 400 / 600。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

/// 区块卡：Fluent 标题行 + 内容，外面套 `FluentCard`。
class ChaoxingSectionCard extends StatelessWidget {
  const ChaoxingSectionCard({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.onSeeAll,
    this.seeAllLabel = '查看全部',
  });

  final String title;
  final List<Widget> children;

  /// 标题行右侧的小字/标签（如「12 条」）。
  final Widget? trailing;

  /// 非空时在卡片底部出一行「查看全部（N）」。
  final VoidCallback? onSeeAll;
  final String seeAllLabel;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return FluentCard(
      padding: const EdgeInsets.fromLTRB(
        FluentSpacing.md,
        FluentSpacing.lg,
        FluentSpacing.md,
        FluentSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // 3px 校红竖条（与全应用节标题同一语法，但字号按卡片档收小）。
              Container(width: 3, height: 14, color: p.accent),
              const SizedBox(width: FluentSpacing.sm),
              Expanded(
                child: Text(
                  title,
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: FluentSpacing.sm),
          ...children,
          if (onSeeAll != null)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: FluentSpacing.xs),
                child: FluentButton(
                  label: seeAllLabel,
                  dense: true,
                  onPressed: onSeeAll,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 作业状态标签（待做 / 已过期 / 待批阅 / 已完成 N 分）。
///
/// 语义（Fluent 语义色，不是装饰色）：
/// 已过期 → critical；**待做 → accent（要你动手）**；待批阅 → 中性（等老师，不用你管）；
/// 已完成 / 未知 → 中性。
class ChaoxingWorkStatusChip extends StatelessWidget {
  const ChaoxingWorkStatusChip({super.key, required this.work, required this.now});

  final ChaoxingWork work;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final overdue = work.isOverdueAt(now);
    final Color fg;
    final Color bg;
    if (overdue) {
      fg = p.critical;
      bg = p.criticalBg;
    } else {
      switch (work.status) {
        case ChaoxingWorkStatus.todo:
          fg = p.accent;
          bg = p.accentSubtle;
        case ChaoxingWorkStatus.pendingReview:
          fg = p.textSecondary;
          bg = p.neutralBg;
        case ChaoxingWorkStatus.done:
        case ChaoxingWorkStatus.unknown:
          fg = p.textTertiary;
          bg = p.neutralBg;
      }
    }
    final label = overdue ? '已过期' : chaoxingWorkStatusText(work);
    return FluentTag(text: label, tone: fg, background: bg);
  }
}

/// 一条作业（主页面与「全部作业」页共用）。
///
/// [onTap] 非空时整行可点（并出一枚右箭头提示），点开 = 作业详情弹窗
/// （`showChaoxingWorkDetail`）。
class ChaoxingWorkRow extends StatelessWidget {
  const ChaoxingWorkRow({
    super.key,
    required this.work,
    required this.now,
    this.showCourse = true,
    this.showStatusChip = true,
    this.onTap,
  });

  final ChaoxingWork work;
  final DateTime now;

  /// 是否在第二行显示课程名（按课分组时关掉，避免每行重复）。
  final bool showCourse;

  /// 已完成/待批阅在「待做」列表里也会出现时，用不到胶囊就关掉。
  final bool showStatusChip;

  /// 点击看详情（主页两个区块 / 全部作业页 / 课程页展开的作业行都传）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final overdue = work.isOverdueAt(now);
    final meta = <String>[
      if (showCourse) work.courseName,
      '截止 ${chaoxingDueText(work.dueAt)}',
    ].join(' · ');
    return FluentTappableRow(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _body(context, overdue, meta)),
          if (onTap != null) ...[
            const SizedBox(width: FluentSpacing.xs),
            Padding(
              padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: fluent(context).textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _body(BuildContext context, bool overdue, String meta) {
    final p = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                work.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
            ),
            if (showStatusChip) ...[
              const SizedBox(width: FluentSpacing.sm),
              ChaoxingWorkStatusChip(work: work, now: now),
            ],
          ],
        ),
        const SizedBox(height: FluentSpacing.xs),
        Row(
          children: [
            Expanded(
              child: Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FluentType.caption.copyWith(color: p.textTertiary),
              ),
            ),
            const SizedBox(width: FluentSpacing.sm),
            Text(
              chaoxingCountdownText(work.dueAt, now),
              style: FluentType.caption.copyWith(
                fontWeight: FontWeight.w600,
                color: overdue ? p.critical : p.accent,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 作业详情弹窗（**唯一实现**：主页「待做作业 / 最近完成」两个区块、「全部作业」页、
/// 课程页展开的作业行共用）。
///
/// 口径：
/// - 时间一律给**绝对时刻**（`chaoxingMomentText`）—— 详情里「今天 08:05」没信息量；
/// - 「剩余」只对**待做**画（已完成/待批阅谈「已过期」是误导，与 `ChaoxingWork.isOverdueAt`
///   同一口径），过期时标红；
/// - 分数不单列 —— `chaoxingWorkStatusText` 已经给成 `已完成 90 分`；
/// - [courseName] 非空时优先用它（按课分组时调用方手上有更准的课程名）。
Future<void> showChaoxingWorkDetail(
  BuildContext context,
  ChaoxingWork work, {
  required DateTime now,
  String? courseName,
}) {
  final course = (courseName ?? work.courseName).trim();
  final overdue = work.isOverdueAt(now);
  final muted = TextStyle(fontSize: 12, color: AppColors.textMuted(context));
  final rows = <(String, String, TextStyle?)>[
    ('状态', chaoxingWorkStatusText(work), null),
    if (course.isNotEmpty) ('课程', course, null),
    ('开始时间', chaoxingMomentText(work.startAt), null),
    ('截止时间', chaoxingMomentText(work.dueAt), null),
    if (work.status.isOpen)
      (
        '剩余',
        chaoxingCountdownText(work.dueAt, now),
        TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: overdue
              ? AppColors.critical(context)
              : Theme.of(context).colorScheme.primary,
        ),
      ),
  ];
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.assignment_outlined),
      title: Text(work.title.isEmpty ? '（无标题）' : work.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, value, style) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 66, child: Text(label, style: muted)),
                      Expanded(
                        child: Text(
                          value,
                          style: style ?? const TextStyle(fontSize: 13.5),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}

/// 通知详情弹窗（**唯一实现**：主页「通知消息」区块与「全部通知」页共用）。
///
/// 正文是接口给的原始纯文本（含大量 `\r` 与空行），**保留段落、只 `trim()`** ——
/// 用 `chaoxingCleanText` 收拢空白会把整篇压成一行，读不了。
///
/// [courseName] 非空时多印一行「所属课程」；调用方用 `chaoxingCourseNameOf` 从快照查。
///
/// ⚠ 不提供「在学习通里打开」：`ChaoxingNotice.detailPath` 依赖学习通会话 Cookie，
/// 外链打开只会落到登录页（见 domain/chaoxing_notice.dart 的口径）。
Future<void> showChaoxingNoticeDetail(
  BuildContext context,
  ChaoxingNotice notice, {
  String? courseName,
}) {
  final sender = notice.sender.trim().isEmpty ? '学习通' : notice.sender;
  final time = chaoxingTimeText(notice.sentAt, DateTime.now());
  final body = notice.content.trim();
  final course = courseName?.trim() ?? '';
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.campaign_outlined),
      title: Text(notice.title.isEmpty ? '（无标题）' : notice.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${notice.top ? '置顶 · ' : ''}$sender · $time',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted(context),
                ),
              ),
              if (course.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '所属课程：$course',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted(context),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SelectableText(
                body.isEmpty ? '（这条通知没有正文，可能要在学习通里打开）' : body,
                style: const TextStyle(fontSize: 13.5, height: 1.5),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}

/// 一条通知。[onTap] 非空时整行可点（并出一枚右箭头提示），点开 = 详情弹窗。
class ChaoxingNoticeRow extends StatelessWidget {
  const ChaoxingNoticeRow({
    super.key,
    required this.notice,
    required this.now,
    this.snippetLength = 80,
    this.onTap,
  });

  final ChaoxingNotice notice;
  final DateTime now;
  final int snippetLength;

  /// 点击看详情（主页区块与「全部通知」页都传）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final sender = notice.sender.trim().isEmpty ? '学习通' : notice.sender;
    final snippet = chaoxingNoticeSnippet(notice.content, max: snippetLength);
    return FluentTappableRow(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 未读圆点：Fluent 的 attention dot（读过的画成透明占位，保持左对齐不跳）。
          Padding(
            padding: const EdgeInsets.only(top: 6, right: FluentSpacing.sm),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: notice.read ? Colors.transparent : p.critical,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (notice.top) ...[
                      FluentTag(text: '置顶', tone: p.accent),
                      const SizedBox(width: FluentSpacing.sm),
                    ],
                    Expanded(
                      child: Text(
                        notice.title.isEmpty ? '（无标题）' : notice.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: (notice.read
                                ? FluentType.body
                                : FluentType.bodyStrong)
                            .copyWith(color: p.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FluentSpacing.xs),
                Text(
                  '$sender · ${chaoxingTimeText(notice.sentAt, now)}',
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
                if (snippet.isNotEmpty) ...[
                  const SizedBox(height: FluentSpacing.xs),
                  Text(
                    snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FluentType.caption.copyWith(
                      height: 1.35,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: FluentSpacing.xs),
            Padding(
              padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: p.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 一门课程（课程列表与「全部课程」页共用）。
class ChaoxingCourseRow extends StatelessWidget {
  const ChaoxingCourseRow({
    super.key,
    required this.course,
    required this.workCount,
    required this.todoCount,
    this.note = '',
  });

  final ChaoxingCourse course;
  final int workCount;
  final int todoCount;

  /// 本轮取数状态说明（`chaoxingCourseScanNote`）；**空串 = 本轮正常扫过**。
  ///
  /// 有它才分得清「这门课真的没作业」与「这一轮还没扫到它」—— 后者不能说成
  /// 「无作业记录」（用户 2026-09-20：「我明明有一项线性代数的作业，为什么提示没有作业」）。
  final String note;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final term = course.termLabel;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: FluentSpacing.md,
        vertical: FluentSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  course.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: FluentSpacing.xs),
                Text(
                  workCount == 0
                      ? '无作业记录'
                      : '作业 $workCount 条${todoCount > 0 ? ' · 待做 $todoCount 条' : ''}',
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
                if (note.isNotEmpty) ...[
                  const SizedBox(height: FluentSpacing.xs),
                  Text(
                    note,
                    style: FluentType.caption.copyWith(color: p.textTertiary),
                  ),
                ],
              ],
            ),
          ),
          if (term.isNotEmpty) ...[
            const SizedBox(width: FluentSpacing.sm),
            Text(
              term,
              style: FluentType.caption.copyWith(color: p.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

/// 空态提示（居中一行灰字 + 图标）。
class ChaoxingEmptyHint extends StatelessWidget {
  const ChaoxingEmptyHint({super.key, required this.text, this.icon = Icons.inbox_outlined});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FluentSpacing.xl),
      child: Column(
        children: [
          Icon(icon, size: 28, color: p.textTertiary),
          const SizedBox(height: FluentSpacing.sm),
          Text(
            text,
            textAlign: TextAlign.center,
            style: FluentType.caption.copyWith(
              height: 1.4,
              color: p.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 签到「我的状态」标签。
///
/// ⚠ 三档不能混：
/// - `statusLoaded == false` → **灰标签「状态未知」**（清单接口不给状态，还没查而已，
///   说成「未签」就是骗人 —— 见 `domain/chaoxing_sign.dart`）；
/// - 签上了（已签 / 代签）→ 绿（Fluent `success`）；
/// - 没签上（未签 / 缺勤 / 已过期）→ 红（Fluent `critical`）；
/// - 其余（请假 / 病假 / 事假 / 迟到 / 早退）→ 警示黄（Fluent `cautionDeep`），都是「有情况」。
class ChaoxingSignStatusChip extends StatelessWidget {
  const ChaoxingSignStatusChip({super.key, required this.sign});

  final ChaoxingSign sign;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final Color fg;
    final Color bg;
    if (!sign.statusLoaded) {
      fg = p.textTertiary;
      bg = p.neutralBg;
    } else if (sign.status.isSigned) {
      fg = p.success;
      bg = p.successBg;
    } else if (sign.status.isAbsent) {
      fg = p.critical;
      bg = p.criticalBg;
    } else {
      // 请假 / 迟到 / 早退…都是「有情况」→ 警示黄（WinUI caution 的深色档）。
      fg = p.cautionDeep;
      bg = p.cautionBg;
    }
    return FluentTag(text: chaoxingSignStatusText(sign), tone: fg, background: bg);
  }
}

/// 一条签到（主页「签到记录」区块、「全部签到」页、按课分组共用）。
///
/// [onTap] 非空时整行可点（并出一枚右箭头提示），点开 = 签到详情弹窗
/// （`showChaoxingSignDetail`）。[showCourse] 按课分组时关掉，避免每行重复课程名。
class ChaoxingSignRow extends StatelessWidget {
  const ChaoxingSignRow({
    super.key,
    required this.sign,
    required this.now,
    this.showCourse = true,
    this.onTap,
  });

  final ChaoxingSign sign;
  final DateTime now;
  final bool showCourse;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final open = sign.isOpenAt(now);
    final meta = <String>[
      if (showCourse) sign.courseName,
      chaoxingSignTimeText(sign.startAt, sign.endAt),
      if (sign.attendCount > 0) '签到 ${sign.attendCount} 人',
    ].where((s) => s.trim().isNotEmpty).join(' · ');
    return FluentTappableRow(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        sign.typeName.isEmpty ? '签到' : sign.typeName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: FluentType.bodyStrong.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: FluentSpacing.sm),
                    ChaoxingSignStatusChip(sign: sign),
                  ],
                ),
                const SizedBox(height: FluentSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FluentType.caption.copyWith(color: p.textTertiary),
                      ),
                    ),
                    const SizedBox(width: FluentSpacing.sm),
                    if (open)
                      Text(
                        '进行中',
                        style: FluentType.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: p.accent,
                        ),
                      )
                    else if (sign.signedAt != null)
                      Text(
                        chaoxingSignSignedAtText(sign),
                        style: FluentType.caption.copyWith(color: p.textTertiary),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: FluentSpacing.xs),
            Padding(
              padding: const EdgeInsets.only(top: FluentSpacing.xs),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: p.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 签到详情弹窗（**唯一实现**：主页区块 /「全部签到」页 / 课程页共用）。
///
/// ⚠ 我的状态**不是清单接口给的**：清单只有活动本身，状态要再打一次详情页
/// （1 个请求 / 活动）。所以这里：
/// - [statusLoaded] 为假时给一颗「查询我的状态」按钮，由调用方（
///   `ChaoxingController.loadSignDetail`）按需取，取完刷新页面即可；
/// - 已经查过的直接显示状态 + 签到时刻，不再发请求。
Future<void> showChaoxingSignDetail(
  BuildContext context,
  ChaoxingSign sign, {
  required DateTime now,
  String? courseName,
  Future<void> Function()? onRefresh,
}) {
  final course = (courseName ?? sign.courseName).trim();
  final muted = TextStyle(fontSize: 12, color: AppColors.textMuted(context));
  final rows = <(String, String, TextStyle?)>[
    ('我的状态', chaoxingSignStatusText(sign), null),
    if (sign.signedAt != null) ('签到时间', chaoxingMomentText(sign.signedAt), null),
    if (course.isNotEmpty) ('课程', course, null),
    ('方式', sign.typeName.isEmpty ? '签到' : sign.typeName, null),
    ('开始时间', chaoxingMomentText(sign.startAt), null),
    ('结束时间', chaoxingMomentText(sign.endAt), null),
    if (sign.durationText != null) ('时长', sign.durationText!, null),
    (
      '当前',
      chaoxingSignOpenText(sign, now),
      TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: sign.isOpenAt(now)
            ? Theme.of(context).colorScheme.primary
            : AppColors.textMuted(context),
      ),
    ),
    if (sign.attendCount > 0) ('签到人数', '${sign.attendCount} 人', null),
  ];
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.how_to_reg_outlined),
      title: Text(sign.typeName.isEmpty ? '签到' : sign.typeName),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, value, style) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 66, child: Text(label, style: muted)),
                      Expanded(
                        child: Text(
                          value,
                          style: style ?? const TextStyle(fontSize: 13.5),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!sign.statusLoaded) ...[
                const SizedBox(height: 2),
                Text(
                  '学习通只在每个活动的详情页给出「我的状态」，所以这条还没查过 ——'
                  '点下面这颗按钮查一次（1 个请求）。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.textMuted(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (!sign.statusLoaded && onRefresh != null)
          TextButton(
            key: const Key('chaoxingSignLoadStatus'),
            onPressed: () async {
              final navigator = Navigator.of(context);
              await onRefresh();
              if (navigator.mounted) navigator.pop();
            },
            child: const Text('查询我的状态'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}
