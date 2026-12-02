import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// One paint surface behind the independently laid out and interactive chips.
class ClassroomPeriodLiquid extends StatefulWidget {
  const ClassroomPeriodLiquid({
    super.key,
    required this.periods,
    required this.cellKeys,
    required this.spacing,
    required this.color,
    required this.outlineColor,
    required this.cellBuilder,
  });

  final Set<int> periods;
  final Map<int, GlobalKey> cellKeys;
  final double spacing;
  final Color color;
  final Color outlineColor;
  final Widget Function(BuildContext, int, double) cellBuilder;

  @override
  State<ClassroomPeriodLiquid> createState() => _ClassroomPeriodLiquidState();
}

class _ClassroomPeriodLiquidState extends State<ClassroomPeriodLiquid>
    with SingleTickerProviderStateMixin {
  final _layerKey = GlobalKey();
  late final _cells = [for (final p in widget.cellKeys.keys) _Motion(_cell(p))];
  late final _joints = [
    for (final p in widget.cellKeys.keys.skip(1)) _Motion(_joint(p)),
  ];
  late final Ticker _ticker;
  double _epoch = 0;
  double _time = 0;
  bool _reduceMotion = false;

  double _cell(int p) => widget.periods.contains(p) ? 1 : 0;

  double _joint(int p) =>
      widget.periods.contains(p - 1) && widget.periods.contains(p) ? 1 : 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce == _reduceMotion) return;
    _reduceMotion = reduce;
    if (reduce) {
      _ticker.stop();
      _retarget();
    }
  }

  @override
  void didUpdateWidget(covariant ClassroomPeriodLiquid oldWidget) {
    super.didUpdateWidget(oldWidget);
    _retarget();
  }

  void _retarget() {
    var active = false;
    for (final p in widget.cellKeys.keys) {
      final cell = _cells[p - 1];
      cell.retarget(_cell(p), _time, immediate: _reduceMotion);
      active |= cell.activeAt(_time);
      if (p == 1) continue;
      final joint = _joints[p - 2];
      joint.retarget(_joint(p), _time, immediate: _reduceMotion, joint: true);
      active |= joint.activeAt(_time);
    }
    if (active && !_ticker.isActive) {
      _epoch = _time;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    setState(() => _time = _epoch + elapsed.inMicroseconds / 1000);
    if (!_cells.any((motion) => motion.activeAt(_time)) &&
        !_joints.any((motion) => motion.activeAt(_time))) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amounts = [for (final motion in _cells) motion.at(_time)];
    return CustomPaint(
      key: _layerKey,
      painter: _LiquidPainter(
        layerKey: _layerKey,
        cellKeys: widget.cellKeys,
        cells: amounts,
        joints: [for (final motion in _joints) motion.at(_time)],
        color: widget.color,
        outlineColor: widget.outlineColor,
      ),
      child: Wrap(
        spacing: widget.spacing,
        runSpacing: 4,
        children: [
          for (final p in widget.cellKeys.keys)
            widget.cellBuilder(context, p, amounts[p - 1]),
        ],
      ),
    );
  }
}

/// Cell and seam tracks have independent clocks. Retargeting samples the exact
/// visible value and keeps unrelated tracks moving at their original speed.
class _Motion {
  _Motion(this._to) : _from = _to;

  double _from;
  double _to;
  double _start = 0;
  double _duration = 0;
  bool _joint = false;

  bool activeAt(double time) => time < _start + _duration;

  void retarget(
    double to,
    double time, {
    required bool immediate,
    bool joint = false,
  }) {
    if (immediate) {
      _from = _to = to;
      _start = time;
      _duration = 0;
      return;
    }
    if (_to == to) return;
    _from = at(time);
    _to = to;
    _joint = joint;
    _start = time + (!joint && to == 0 && _from == 1 ? 68 : 0);
    // A partial reversal travels less distance, without replaying the full beat.
    final distance = (_to - _from).abs();
    _duration = distance == 0
        ? 0
        : (joint ? 330 : (to == 1 ? 245 : 250)) * (0.38 + 0.62 * distance);
  }

  double at(double time) {
    if (!activeAt(time)) return _to;
    if (time <= _start) return _from;
    final t = (time - _start) / _duration;
    var progress = Curves.easeOutCubic.transform(t);
    if (_to == 0) {
      // A stretched seam resists, then snaps; the two free tips recoil.
      // Delay most of the cell's collapse so the seam pinches while both
      // shoulders are still visible.
      progress = (_joint ? Curves.easeInOutSine : Curves.easeInOutCubic)
          .transform(t);
    } else if (_joint) {
      // Give the new body time to emerge before the advancing tips touch.
      progress = const Cubic(0.28, 0.17, 0.35, 1).transform(t);
      // A little shoulder recoil after contact, before the surface flattens.
      progress -= 0.075 * math.pow(math.sin(math.pi * t), 2) *
          math.sin(2 * math.pi * (t - 0.22)).abs();
    }
    return ui.lerpDouble(_from, _to, progress.clamp(0.0, 1.0))!;
  }
}

class _LiquidPainter extends CustomPainter {
  _LiquidPainter({
    required this.layerKey,
    required this.cellKeys,
    required this.cells,
    required this.joints,
    required this.color,
    required this.outlineColor,
  });

  final GlobalKey layerKey;
  final Map<int, GlobalKey> cellKeys;
  final List<double> cells;
  final List<double> joints;
  final Color color;
  final Color outlineColor;

  static const _radius = 8.0;
  static const _pinch = 0.47;

  Rect? _cellRect(int p, RenderBox layer) {
    final box = cellKeys[p]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: layer) & box.size;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final layer = layerKey.currentContext?.findRenderObject();
    if (layer is! RenderBox) return;
    final path = Path();
    final outline = Paint()..style = PaintingStyle.stroke;
    Rect? previousSlot;
    Rect? previousBody;
    for (var i = 0; i < cells.length; i++) {
      final slot = _cellRect(i + 1, layer);
      final amount = cells[i];
      if (slot != null && amount < 1) {
        // The liquid must cover the idle outline, including where a neck
        // crosses it. A chip border painted above would cut that neck in two.
        canvas.drawRRect(
          RRect.fromRectAndRadius(slot, const Radius.circular(_radius))
              .deflate(0.5),
          outline..color = outlineColor.withValues(alpha: outlineColor.a * (1 - amount)),
        );
      }
      final body = slot == null || amount <= 0
          ? null
          : Rect.fromCenter(
              center: slot.center,
              width: slot.width * amount,
              height: slot.height * math.sqrt(amount),
            );
      if (body != null) {
        path.addRRect(
          RRect.fromRectAndRadius(body, const Radius.circular(_radius)),
        );
        if (previousBody != null && (slot!.top - previousSlot!.top).abs() < 0.5) {
          final joint = joints[i - 1];
          if (joint > 0) {
            if (previousBody.center.dx < body.center.dx) {
              _addJoint(path, previousBody, body, joint);
            } else {
              _addJoint(path, body, previousBody, joint);
            }
          }
        }
      }
      previousSlot = slot;
      previousBody = body;
    }
    // Nonzero winding makes the shoulders, necks and chips one opaque silhouette.
    canvas.drawPath(path, Paint()..color = color);
  }

  void _addJoint(Path path, Rect left, Rect right, double amount) {
    final center = (left.right + right.left) / 2;
    final cy = left.center.dy;
    final leftInset = math.min(_radius, left.width / 2);
    final rightInset = math.min(_radius, right.width / 2);
    final lx = left.right - leftInset;
    final rx = right.left + rightInset;
    final s = (amount / _pinch).clamp(0.0, 1.0);
    final spread = (0.25 + 0.75 * s) * s;
    final open = ((amount - _pinch) / (1 - _pinch)).clamp(0.0, 1.0);
    final shoulder = 0.46 + 0.54 * Curves.easeOut.transform(open);
    final lh = left.height / 2 * shoulder;
    final rh = right.height / 2 * shoulder;
    final neck = math.min(left.height, right.height) / 2 *
        math.pow(open, 1.25).toDouble();

    if (amount < _pinch) {
      // Before contact, both lobes share their base with an existing body.
      // At contact their tips meet at exactly the same point as the zero-width neck.
      final ltip = ui.lerpDouble(left.right - leftInset * 0.46, center, spread)!;
      final rtip = ui.lerpDouble(right.left + rightInset * 0.46, center, spread)!;
      final ldx = ltip - lx;
      final rdx = rx - rtip;
      path
        ..moveTo(lx, cy - lh)
        ..cubicTo(lx + ldx * 0.55, cy - lh, ltip, cy - lh * 0.48, ltip, cy)
        ..cubicTo(ltip, cy + lh * 0.48, lx + ldx * 0.55, cy + lh, lx, cy + lh)
        ..close()
        ..moveTo(rx, cy - rh)
        ..lineTo(rx, cy + rh)
        ..cubicTo(rx - rdx * 0.55, cy + rh, rtip, cy + rh * 0.48, rtip, cy)
        ..cubicTo(rtip, cy - rh * 0.48, rx - rdx * 0.55, cy - rh, rx, cy - rh)
        ..close();
      return;
    }

    // The vanishing vertical tangent of each lobe relaxes into a horizontal
    // tangent across the neck. At rest the neck is as tall as both bodies.
    final dl = center - lx;
    final dr = rx - center;
    final tangent = math.sqrt(open) * 0.42;
    final dip = (1 - math.sqrt(open)) * 0.48;
    path
      ..moveTo(lx, cy - lh)
      ..cubicTo(lx + dl * 0.55, cy - lh, center - dl * tangent,
          cy - neck - (lh - neck) * dip, center, cy - neck)
      ..cubicTo(center + dr * tangent, cy - neck - (rh - neck) * dip,
          rx - dr * 0.55, cy - rh, rx, cy - rh)
      ..lineTo(rx, cy + rh)
      ..cubicTo(rx - dr * 0.55, cy + rh, center + dr * tangent,
          cy + neck + (rh - neck) * dip, center, cy + neck)
      ..cubicTo(center - dl * tangent, cy + neck + (lh - neck) * dip,
          lx + dl * 0.55, cy + lh, lx, cy + lh)
      ..close();
  }

  @override
  bool shouldRepaint(covariant _LiquidPainter oldDelegate) => true;
}
