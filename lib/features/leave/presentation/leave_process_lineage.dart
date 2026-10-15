import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';

enum LeaveProcessNodeState { completed, current, upcoming }

class LeaveProcessNode {
  const LeaveProcessNode({
    required this.label,
    required this.state,
    this.actor = '',
    this.time,
  });

  final String label;
  final LeaveProcessNodeState state;
  final String actor;
  final DateTime? time;
}

/// L11 Trend Lineage 的 Flutter 翻译：发丝主线 + 实心完成节点 + 空心当前节点。
///
/// 原模板是一列功能的一生；这里一列对应一张请假单的审批生命史。颜色、圆角与排版
/// 仍使用 App 现有主题，避免把报告图表风格生硬搬进业务页面。
class LeaveProcessLineage extends StatelessWidget {
  const LeaveProcessLineage({super.key, required this.approvals});

  final List<LeaveApprovalStep> approvals;

  static const _stages = <String>['学生申请请假', '班主任审核', '学院分团委审核', '学院党委副书记审核'];

  List<LeaveProcessNode> _nodes() {
    final byStage = <String, LeaveApprovalStep>{};
    for (final approval in approvals) {
      if (approval.actName.isNotEmpty) byStage[approval.actName] = approval;
    }
    String current = '';
    if (approvals.isEmpty) {
      current = _stages.first;
    } else {
      final operation = approvals.last.sequenceName;
      for (final stage in _stages) {
        if (operation.contains(stage)) {
          current = stage;
          break;
        }
      }
    }
    return [
      for (final stage in _stages)
        LeaveProcessNode(
          label: stage,
          state: byStage.containsKey(stage)
              ? LeaveProcessNodeState.completed
              : stage == current
              ? LeaveProcessNodeState.current
              : LeaveProcessNodeState.upcoming,
          actor: byStage[stage]?.assignName ?? '',
          time: byStage[stage]?.operTime,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final nodes = _nodes();
    return Material(
      color: Theme.of(context).cardTheme.color,
      shape: appCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          children: [
            for (var index = 0; index < nodes.length; index++)
              _NodeRow(
                node: nodes[index],
                isFirst: index == 0,
                isLast: index == nodes.length - 1,
              ),
          ],
        ),
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  const _NodeRow({
    required this.node,
    required this.isFirst,
    required this.isLast,
  });

  final LeaveProcessNode node;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final completed = node.state == LeaveProcessNodeState.completed;
    final current = node.state == LeaveProcessNodeState.current;
    final lineColor = scheme.outlineVariant;
    final nodeColor = completed || current ? scheme.primary : scheme.outline;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                if (!isFirst)
                  Expanded(child: Container(width: 1, color: lineColor)),
                Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: completed
                        ? nodeColor
                        : Theme.of(context).cardTheme.color,
                    border: Border.all(
                      color: nodeColor,
                      width: current ? 2 : 1.2,
                    ),
                  ),
                  child: completed
                      ? Icon(Icons.check, size: 8, color: scheme.onPrimary)
                      : null,
                ),
                if (!isLast)
                  Expanded(child: Container(width: 1, color: lineColor)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                top: isFirst ? 0 : 10,
                bottom: isLast ? 4 : 10,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          node.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: current || completed
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: node.state == LeaveProcessNodeState.upcoming
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                          ),
                        ),
                        if (node.actor.isNotEmpty)
                          Text(
                            node.actor,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    completed
                        ? _formatDate(node.time)
                        : current
                        ? '当前'
                        : '待处理',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: current ? FontWeight.w600 : FontWeight.w400,
                      color: current ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime? value) {
    if (value == null) return '已完成';
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(value.month)}-${two(value.day)}';
  }
}
