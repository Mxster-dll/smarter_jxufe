import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';

/// L11 Trend Lineage 的 Flutter 翻译：用一条发丝生命线承载真实审批记录。
///
/// 每个实心节点是一条已发生的审批记录；末条记录的“操作”通常描述下一步，故再追加
/// 一个空心当前节点。这样审批流程与审批记录是一份信息，不再重复展示两套 UI。
class LeaveProcessLineage extends StatelessWidget {
  const LeaveProcessLineage({super.key, required this.approvals});

  final List<LeaveApprovalStep> approvals;

  @override
  Widget build(BuildContext context) {
    final nextOperation = approvals.isEmpty
        ? ''
        : approvals.last.sequenceName.trim();
    final hasNext = nextOperation.isNotEmpty;
    return Material(
      color: Theme.of(context).cardTheme.color,
      borderOnForeground: false,
      shape: appCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          children: [
            if (approvals.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('暂未返回审批记录'),
              )
            else ...[
              for (var index = 0; index < approvals.length; index++)
                _ApprovalNode(
                  step: approvals[index],
                  isFirst: index == 0,
                  isLast: !hasNext && index == approvals.length - 1,
                ),
              if (hasNext)
                _NextNode(operation: nextOperation, isFirst: approvals.isEmpty),
            ],
          ],
        ),
      ),
    );
  }
}

class _ApprovalNode extends StatelessWidget {
  const _ApprovalNode({
    required this.step,
    required this.isFirst,
    required this.isLast,
  });

  final LeaveApprovalStep step;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return _LineageRow(
      isFirst: isFirst,
      isLast: isLast,
      completed: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  step.actName.isEmpty ? '审批节点' : step.actName,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (step.operTime != null)
                Text(
                  _formatDate(step.operTime!),
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (step.sequenceName.isNotEmpty) ...[
            const SizedBox(height: 3),
            _muted(context, '操作：${step.sequenceName}'),
          ],
          if (step.assignName.isNotEmpty) ...[
            const SizedBox(height: 3),
            _muted(
              context,
              '处理人：${step.assignName}${step.assignDept.isEmpty ? '' : '（${step.assignDept}）'}',
            ),
          ],
          if (step.comment.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('意见：${step.comment}', style: const TextStyle(fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _muted(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 11.5,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  String _formatDate(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} ${two(value.hour)}:${two(value.minute)}';
  }
}

class _NextNode extends StatelessWidget {
  const _NextNode({required this.operation, required this.isFirst});

  final String operation;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final ended = operation.contains('结束');
    return _LineageRow(
      isFirst: isFirst,
      isLast: true,
      completed: ended,
      current: !ended,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ended ? '流程已结束' : '下一步',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          Text(
            operation,
            style: TextStyle(
              fontSize: 12,
              color: ended
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(context).colorScheme.primary,
              fontWeight: ended ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _LineageRow extends StatelessWidget {
  const _LineageRow({
    required this.isFirst,
    required this.isLast,
    required this.completed,
    required this.child,
    this.current = false,
  });

  final bool isFirst;
  final bool isLast;
  final bool completed;
  final bool current;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                if (!isFirst)
                  Expanded(
                    child: Container(width: 1, color: scheme.outlineVariant),
                  ),
                Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: completed
                        ? scheme.primary
                        : Theme.of(context).cardTheme.color,
                    border: Border.all(
                      color: current ? scheme.primary : scheme.outline,
                      width: current ? 2 : 1.2,
                    ),
                  ),
                  child: completed
                      ? Icon(Icons.check, size: 8, color: scheme.onPrimary)
                      : null,
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 1, color: scheme.outlineVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                top: isFirst ? 0 : 12,
                bottom: isLast ? 4 : 12,
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
