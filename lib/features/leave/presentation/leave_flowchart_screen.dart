import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_flowchart.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

const _graph = AppKernel.leaveFlowchart;

class LeaveFlowchartScreen extends StatelessWidget {
  const LeaveFlowchartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_graph.title),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Row(
              children: [
                _LegendDot(color: scheme.primary, label: '审批节点'),
                const SizedBox(width: 16),
                _LegendDiamond(color: scheme.tertiary, label: _graph.gatewayLabel),
                const Spacer(),
                Text(
                  '可拖动、缩放',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: InteractiveViewer(
              minScale: 0.55,
              maxScale: 2.5,
              boundaryMargin: const EdgeInsets.all(120),
              constrained: false,
              child: const SizedBox(
                width: 1040,
                height: 560,
                child: _FlowCanvas(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FlowCanvas extends StatelessWidget {
  const _FlowCanvas();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _FlowEdgePainter(Theme.of(context).colorScheme),
          ),
        ),
        for (final node in _graph.nodes) _drawNode(node),
        for (final edge in _graph.edges)
          if (_edgeLabelPosition(edge) case final position?)
            _EdgeLabel(left: position.dx, top: position.dy, text: edge.label!),
      ],
    );
  }

  Widget _drawNode(LeaveFlowNode node) {
    final position = switch (node) {
      LeaveFlowNode.start => const Offset(30, 185),
      LeaveFlowNode.apply => const Offset(85, 170),
      LeaveFlowNode.classTeacher => const Offset(215, 170),
      LeaveFlowNode.revise => const Offset(215, 350),
      LeaveFlowNode.youthLeague => const Offset(445, 170),
      LeaveFlowNode.facultyRoute => const Offset(575, 187),
      LeaveFlowNode.deputySecretary => const Offset(655, 55),
      LeaveFlowNode.partySecretary => const Offset(620, 320),
      LeaveFlowNode.directRoute => const Offset(790, 187),
      LeaveFlowNode.studentAffairsRoute => const Offset(820, 342),
      LeaveFlowNode.studentAffairs => const Offset(895, 405),
      LeaveFlowNode.end => const Offset(960, 190),
    };
    final Offset(:dx, :dy) = position;
    return switch (node.kind) {
      LeaveFlowNodeKind.start || LeaveFlowNodeKind.end => _StartEndNode(
        left: dx, top: dy, label: node.label!, end: node.kind == LeaveFlowNodeKind.end,
      ),
      LeaveFlowNodeKind.task || LeaveFlowNodeKind.revision => _TaskNode(
        left: dx, top: dy, label: node.label!,
        tone: node.kind == LeaveFlowNodeKind.revision ? _NodeTone.returned : _NodeTone.normal,
      ),
      LeaveFlowNodeKind.gateway => _GatewayNode(left: dx, top: dy),
    };
  }

  Offset? _edgeLabelPosition(LeaveFlowEdge edge) => switch (edge) {
    LeaveFlowEdge.returnForRevision => const Offset(220, 276),
    LeaveFlowEdge.sendToDeputySecretary => const Offset(612, 130),
    LeaveFlowEdge.sendToPartySecretary => const Offset(630, 275),
    _ => null,
  };
}

enum _NodeTone { normal, returned }

class _TaskNode extends StatelessWidget {
  const _TaskNode({
    required this.left,
    required this.top,
    required this.label,
    this.tone = _NodeTone.normal,
  });

  final double left;
  final double top;
  final String label;
  final _NodeTone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final returned = tone == _NodeTone.returned;
    return Positioned(
      left: left,
      top: top,
      width: 110,
      height: 76,
      child: Material(
        color: returned ? scheme.errorContainer : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: returned ? scheme.error : scheme.primary,
            width: 1.4,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: returned ? scheme.onErrorContainer : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GatewayNode extends StatelessWidget {
  const _GatewayNode({required this.left, required this.top});

  final double left;
  final double top;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: left,
      top: top,
      width: 38,
      height: 38,
      child: Transform.rotate(
        angle: math.pi / 4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.tertiaryContainer,
            border: Border.all(color: scheme.tertiary, width: 1.5),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Transform.rotate(
            angle: -math.pi / 4,
            child: Icon(
              Icons.close,
              size: 15,
              color: scheme.onTertiaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

class _StartEndNode extends StatelessWidget {
  const _StartEndNode({
    required this.left,
    required this.top,
    required this.label,
    required this.end,
  });

  final double left;
  final double top;
  final String label;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: left,
      top: top,
      width: 46,
      child: Column(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: end ? scheme.primary : scheme.surface,
              border: Border.all(color: scheme.primary, width: end ? 3 : 2),
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}

class _EdgeLabel extends StatelessWidget {
  const _EdgeLabel({required this.left, required this.top, required this.text});

  final double left;
  final double top;
  final String text;

  @override
  Widget build(BuildContext context) => Positioned(
    left: left,
    top: top,
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10.5,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _FlowEdgePainter extends CustomPainter {
  _FlowEdgePainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = scheme.outline
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final edge in _graph.edges) {
      final points = _edgePoints(edge);
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, paint);
      _arrow(canvas, points[points.length - 2], points.last, paint);
    }
  }

  List<Offset> _edgePoints(LeaveFlowEdge edge) => switch (edge) {
    LeaveFlowEdge.startApplication => const [Offset(58, 199), Offset(85, 208)],
    LeaveFlowEdge.sendToClassTeacher => const [Offset(195, 208), Offset(215, 208)],
    LeaveFlowEdge.sendToYouthLeague => const [Offset(325, 208), Offset(445, 208)],
    LeaveFlowEdge.afterYouthLeague => const [Offset(555, 208), Offset(575, 206)],
    LeaveFlowEdge.takeDirectRoute => const [Offset(613, 206), Offset(790, 206)],
    LeaveFlowEdge.finishDirect => const [Offset(828, 206), Offset(960, 204)],
    LeaveFlowEdge.sendToDeputySecretary => const [
      Offset(594, 187), Offset(594, 95), Offset(655, 95),
    ],
    LeaveFlowEdge.finishAfterDeputySecretary => const [
      Offset(765, 95), Offset(982, 95), Offset(982, 190),
    ],
    LeaveFlowEdge.sendToPartySecretary => const [
      Offset(594, 225), Offset(594, 358), Offset(620, 358),
    ],
    LeaveFlowEdge.afterPartySecretary => const [Offset(730, 358), Offset(820, 361)],
    LeaveFlowEdge.finishAfterFaculty => const [
      Offset(858, 361), Offset(982, 361), Offset(982, 218),
    ],
    LeaveFlowEdge.sendToStudentAffairs => const [
      Offset(839, 380), Offset(839, 443), Offset(895, 443),
    ],
    LeaveFlowEdge.finishAfterStudentAffairs => const [
      Offset(1005, 443), Offset(1020, 443), Offset(1020, 204), Offset(1006, 204),
    ],
    LeaveFlowEdge.returnForRevision => const [Offset(270, 246), Offset(270, 350)],
    LeaveFlowEdge.resubmit => const [
      Offset(215, 388), Offset(180, 388), Offset(180, 208), Offset(215, 208),
    ],
  };

  void _arrow(Canvas canvas, Offset from, Offset to, Paint paint) {
    final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
    const length = 7.0;
    final path = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(
        to.dx - length * math.cos(angle - 0.55),
        to.dy - length * math.sin(angle - 0.55),
      )
      ..moveTo(to.dx, to.dy)
      ..lineTo(
        to.dx - length * math.cos(angle + 0.55),
        to.dy - length * math.sin(angle + 0.55),
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _FlowEdgePainter oldDelegate) =>
      oldDelegate.scheme != scheme;
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}

class _LegendDiamond extends StatelessWidget {
  const _LegendDiamond({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Transform.rotate(
        angle: math.pi / 4,
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(border: Border.all(color: color)),
        ),
      ),
      const SizedBox(width: 8),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}
