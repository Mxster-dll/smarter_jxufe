import 'dart:math' as math;

import 'package:flutter/material.dart';

class LeaveFlowchartScreen extends StatelessWidget {
  const LeaveFlowchartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('请假流程图'),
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
                _LegendDiamond(color: scheme.tertiary, label: '条件分流'),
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
        const _StartEndNode(left: 30, top: 185, label: '开始', end: false),
        const _TaskNode(left: 85, top: 170, label: '学生申请请假'),
        const _TaskNode(left: 215, top: 170, label: '班主任审核'),
        const _TaskNode(
          left: 215,
          top: 350,
          label: '申请人修改',
          tone: _NodeTone.returned,
        ),
        const _TaskNode(left: 445, top: 170, label: '学院分团委审核'),
        const _GatewayNode(left: 575, top: 187),
        const _TaskNode(left: 655, top: 55, label: '学院副书记审核'),
        const _TaskNode(left: 620, top: 320, label: '学院党委书记审核'),
        const _GatewayNode(left: 790, top: 187),
        const _GatewayNode(left: 820, top: 342),
        const _TaskNode(left: 895, top: 405, label: '学工部（处）审核'),
        const _StartEndNode(left: 960, top: 190, label: '结束', end: true),
        const _EdgeLabel(left: 220, top: 276, text: '退回修改'),
        const _EdgeLabel(left: 612, top: 130, text: '条件分流'),
        const _EdgeLabel(left: 630, top: 275, text: '条件分流'),
      ],
    );
  }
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
    final edges = <List<Offset>>[
      [const Offset(58, 199), const Offset(85, 208)],
      [const Offset(195, 208), const Offset(215, 208)],
      [const Offset(325, 208), const Offset(445, 208)],
      [const Offset(555, 208), const Offset(575, 206)],
      [const Offset(613, 206), const Offset(790, 206)],
      [const Offset(828, 206), const Offset(960, 204)],
      [const Offset(594, 187), const Offset(594, 95), const Offset(655, 95)],
      [const Offset(765, 95), const Offset(982, 95), const Offset(982, 190)],
      [const Offset(594, 225), const Offset(594, 358), const Offset(620, 358)],
      [const Offset(730, 358), const Offset(820, 361)],
      [const Offset(858, 361), const Offset(982, 361), const Offset(982, 218)],
      [const Offset(839, 380), const Offset(839, 443), const Offset(895, 443)],
      [
        const Offset(1005, 443),
        const Offset(1020, 443),
        const Offset(1020, 204),
        const Offset(1006, 204),
      ],
      [const Offset(270, 246), const Offset(270, 350)],
      [
        const Offset(215, 388),
        const Offset(180, 388),
        const Offset(180, 208),
        const Offset(215, 208),
      ],
    ];
    for (final points in edges) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, paint);
      _arrow(canvas, points[points.length - 2], points.last, paint);
    }
  }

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
