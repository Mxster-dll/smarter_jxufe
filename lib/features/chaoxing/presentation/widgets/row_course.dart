import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';

/// 一门课程的摘要；有 [onTap] 时整行直接进入课程详情。
class ChaoxingCourseRow extends StatelessWidget {
  const ChaoxingCourseRow({
    super.key,
    required this.course,
    required this.workCount,
    required this.todoCount,
    this.note = '',
    this.onTap,
  });

  final ChaoxingCourse course;
  final int workCount;
  final int todoCount;

  /// 空串表示已正常扫描；其他覆盖情况保留原说明，不能误报成没有作业。
  final String note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final summary = workCount == 0
        ? (note.isEmpty ? '无作业记录' : '暂无已获取的作业记录')
        : '作业 $workCount 条${todoCount > 0 ? ' · 待做 $todoCount 条' : ''}';
    return FluentTappableRow(
      onTap: onTap,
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
                Text(summary, style: FluentType.caption.copyWith(
                  color: p.textTertiary,
                )),
                if (note.isNotEmpty) ...[
                  const SizedBox(height: FluentSpacing.xs),
                  Text(note, style: FluentType.caption.copyWith(
                    color: p.textTertiary,
                  )),
                ],
              ],
            ),
          ),
          if (course.termLabel.isNotEmpty) ...[
            const SizedBox(width: FluentSpacing.sm),
            Text(course.termLabel, style: FluentType.caption.copyWith(
              color: p.textTertiary,
            )),
          ],
          if (onTap != null) ...[
            const SizedBox(width: FluentSpacing.xs),
            Icon(Icons.chevron_right, size: 18, color: p.textTertiary),
          ],
        ],
      ),
    );
  }
}
