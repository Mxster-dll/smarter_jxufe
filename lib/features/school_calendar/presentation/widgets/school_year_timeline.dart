/// 学年时间线（**一根单轴**）：一条轴 = 一个学年，轴上是学段 / 假期的段 + 大事点。
///
/// 用户 2026-10-09 裁定（否掉两版「一行一段」的卡片后）：「直接用 fluent-design
/// 设计一根单轴时间线」；**2026-10-11 再简化**：「现在的时间线太复杂，我希望一个
/// 就显示 5 段，三个学期和两个假期，然后用时间点的方式在上面显示大事」——
/// 于是这一版**只留两层**：
///
/// 1. **段**（3 学期 + 2 假期）= 轴上的圆角实心条，首尾相接、长度 ∝ 真实天数；
///    未公布的段**不画**（占位值不采信，见 `schoolTimelineSegments` 的占位链），
///    终点未知的段画成**虚线段**（不淡出 —— 淡出那版被用户判为「太复杂」）；
/// 2. **大事点** = 官方安排里的事件，画成轴下的小圆点；**跨天的大事才有文字标签**
///    （单日事件只画点，详情看下面那张「官方安排」卡）。
///
/// 去掉的东西（都是上一版被嫌复杂的部件）：月份刻度带、关键日期刻度带（含折线引线）、
/// 「今天」胶囊（周次改由卡片标题行交代）、待公布段的淡出。
///
/// 为什么整块用一个 [CustomPaint]：标签要**按轴位置居中并夹在卡内**（窄卡上标签
/// 宽度只有画的时候才知道），用 widget 摆位就得先量一遍再摆一遍。字体 / 颜色全部从
/// `fluent(context)` 与 [FluentType] 取（Fluent 的第 3 处采用点，见 §13），
/// 所以本文件里没有任何字面色值。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time_timeline.dart';

/// 学年时间线。数据由 [schoolTimelineSlots] / [schoolTimelineAxis] /
/// [schoolTimelineEvents] 备好（纯函数，可脱离 Flutter 单测）。
class SchoolYearTimeline extends StatelessWidget {
  const SchoolYearTimeline({
    super.key,
    required this.axis,
    required this.slots,
    this.events = const [],
    this.today,
  });

  /// 轴范围（学年窗口）。
  final SchoolTimelineAxis axis;

  /// 学年的 **5 个槽位**（3 学期 + 2 假期，固定顺序）：已公布的写真实起止，
  /// 未公布的画虚线条 + 只标「待公布」（位置是示意的，见 [SchoolTimelineSlot]）。
  final List<SchoolTimelineSlot> slots;

  /// 轴上的大事点（官方安排，已去重 / 已按人群过滤）。
  final List<SchoolTimelineEvent> events;

  /// 今天的日期；不在轴上 / 为 null 时不画标记。
  final DateTime? today;

  /// 四条带：学期标签（上）→ 红线 + 学期加粗段 + 事件圆点（一条轴上）→ 假期标签 → 大事标签。
  ///
  /// 全部按 Fluent 的 4px 栅格排（4 / 8 / 12 / 16），没有 5 / 7 / 10 这类值。
  static const double height = 144;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    // ⚠ 画布里的文字**必须继承页面字体**：`FluentType.*` 只给了字体回退链、没有
    // `fontFamily`，而 CustomPaint 不在 `DefaultTextStyle` 的继承链里 —— 不显式接上，
    // 换字体（测试 / 自定义主题）时画布里的字会退回引擎默认（widget 测试里就是方块）。
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily ??
        Theme.of(context).textTheme.bodyMedium?.fontFamily;
    return Semantics(
      label: _semanticsLabel(),
      // 标签是按像素摆的，窄卡上可能比卡片还宽 → 裁掉，别糊到卡片外面。
      child: ClipRect(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _TimelinePainter(
              axis: axis,
              slots: slots,
              events: events,
              today: today,
              fontFamily: fontFamily,
              // 明度阶梯（数据永远比家具深）：学期 = accent 淡染 > 假期 = 14% 描边色 >
              // 轴轨道 = 8% 描边色。轨道取 `subtleTertiary`（6%）在浅色卡上几乎看不见，
              // 「一根轴」的读法会散掉。
              track: p.strokeControlDefault,
              termFill: p.accent.withValues(alpha: .55),
              breakFill: p.strokeControlSecondary,
              openStroke: p.strokeControlSecondary,
              textPrimary: p.textPrimary,
              textSecondary: p.textSecondary,
              textTertiary: p.textTertiary,
              accent: p.accent,
              onAccent: p.textOnAccentPrimary,
              divider: p.strokeDivider,
            ),
          ),
        ),
      ),
    );
  }

  String _semanticsLabel() {
    final b = StringBuffer('学年时间线');
    for (final s in slots) {
      b.write('；${s.name} ${s.rangeText}');
    }
    final major = events.where((e) => e.major).toList();
    for (final e in major) {
      b.write('；${e.text}');
    }
    final minor = events.length - major.length;
    if (minor > 0) b.write('；另有 $minor 件单日安排');
    return b.toString();
  }
}

/// 画笔：槽位标签带 → 轴（5 个槽位 + 今天）→ 大事点带。
class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.axis,
    required this.slots,
    required this.events,
    required this.today,
    required this.fontFamily,
    required this.track,
    required this.termFill,
    required this.breakFill,
    required this.openStroke,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.divider,
  });

  final SchoolTimelineAxis axis;
  final List<SchoolTimelineSlot> slots;
  final List<SchoolTimelineEvent> events;
  final DateTime? today;
  final String? fontFamily;

  final Color track, termFill, breakFill, openStroke;
  final Color textPrimary, textSecondary, textTertiary;
  final Color accent, onAccent, divider;

  // ── 带位（4px 栅格）────────────────────────────────────────────
  //
  // 学期标签在轴上方、假期标签在轴下方（v2 的老办法，实测必须分带：5 个标签挤在
  // 一条带上时「第二阶段」和「暑假」只差 5 天，怎么让位都会叠），大事点及其标签
  // 再往下一条带。学期标签**只允许一行**（它有两行文字，第二行会掉到轴下面去），
  // 假期标签与大事标签是一行/两行单行文字。
  //
  // ⚠ 2026-10-11 五轮定形（用户原话）：「我希望是**一根红色细线**，然后**上面加粗的段是
  // 学期**，**圆点是时间**（运动会、国庆假期这样的事件由于时间段太短，我们取中点作为点的
  // 位置）」。于是带位 = 学期标签（上）→ **红线 + 加粗学期段 + 事件圆点**（一条轴上）→
  // 假期标签（下）→ 大事标签（再下）。
  static const double _segTop = 0; // 学期标签（两行）
  static const double _lineTop = 48; // 细线（2px，中心 49 = 学期段中心）
  static const double _lineThickness = 2;
  static const double _termBarTop = 44; // 学期加粗段（10px，中心 49，与细线同心）
  static const double _termBarHeight = 10;
  static const double _breakTop = 60; // 假期标签（单行）
  static const double _eventLabelTop = 100; // 大事标签（两行）—— 假期标签的第二行到 96，别贴上去
  static const double _eventRowGap = 20;

  /// 细线的中心 y（事件圆点与「今天」都画在这条线上）。
  double get _lineCenter => _lineTop + _lineThickness / 2;

  @override
  void paint(Canvas canvas, Size size) {
    double xOf(double f) => f * size.width;

    _paintSlots(canvas, size, xOf);
    _paintSlotLabels(canvas, size, xOf);
    _paintToday(canvas, xOf);
    _paintEvents(canvas, size, xOf);
  }

  // ── 轴：**一根连续的细线**（accent）+ 学期加粗段 ──────────────────
  void _paintSlots(Canvas canvas, Size size, double Function(double) xOf) {
    // 1) 整年的细线：一次画完，所以轴永远是连续的（假期只是「线上没有加粗段」）。
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, _lineTop, size.width, _lineThickness),
        const Radius.circular(_lineThickness / 2),
      ),
      Paint()..color = accent,
    );
    // 2) 学期加粗段（在校 = 粗、假期 = 只剩细线）
    for (final s in slots) {
      if (s.kind != SchoolTimelineKind.term) continue;
      final (a, b) = axis.spanOfSlot(s);
      final left = xOf(a);
      final right = math.max(xOf(b), left + 4);
      final rect = Rect.fromLTWH(
        left,
        _termBarTop,
        right - left,
        _termBarHeight,
      );
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(4));
      if (s.certain) {
        canvas.drawRRect(rrect, Paint()..color = accent);
      } else {
        _strokeDashed(canvas, rrect, accent);
      }
    }
  }

  /// 虚线段（等距，不淡出 —— 淡出那版被用户判为「太复杂」）。
  void _strokeDashed(Canvas canvas, RRect rrect, Color color) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + 3.2, metric.length)),
          paint,
        );
        d += 6.4;
      }
    }
  }

  // ── 槽位标签：学期挂轴上方、假期挂轴下方（分带是必须的，见带位注释）──
  void _paintSlotLabels(
    Canvas canvas,
    Size size,
    double Function(double) xOf,
  ) {
    for (final kind in SchoolTimelineKind.values) {
      final boxes = <_LabelBox>[];
      for (final s in slots) {
        if (s.kind != kind) continue;
        final (a, b) = axis.spanOfSlot(s);
        boxes.add(
          _LabelBox(
            anchor: (xOf(a) + xOf(b)) / 2,
            name: _text(s.name, FluentType.bodyStrong, textPrimary),
            date: _text(
              s.rangeText,
              FluentType.caption,
              s.certain ? textSecondary : accent,
            ),
          ),
        );
      }
      if (boxes.isEmpty) continue;
      final above = kind == SchoolTimelineKind.term;
      _layout(
        canvas,
        size,
        boxes,
        top: above ? _segTop : _breakTop,
        rows: 1, // 槽位标签有两行文字，第二行会掉到轴下面去
      );
    }
  }

  // ── 大事点：**画在红线上的圆点**（取事件区间中点）；跨天的大事才有标签 ──
  void _paintEvents(Canvas canvas, Size size, double Function(double) xOf) {
    if (events.isEmpty) return;
    final dotY = _lineCenter;
    final ring = Paint()
      ..color = onAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final boxes = <_LabelBox>[];
    for (final e in events) {
      // 用户口径：「运动会、国庆假期这样的事件由于时间段太短，我们取中点作为点的位置」
      final x = xOf(axis.fractionOf(e.mid));
      final r = e.major ? 4.0 : 2.5;
      // 白圈把点从红线上「抠」出来，深浅两档都读得清。
      canvas.drawCircle(Offset(x, dotY), r + 0.75, ring);
      canvas.drawCircle(
        Offset(x, dotY),
        r,
        Paint()..color = e.major ? textPrimary : textSecondary,
      );
      if (!e.major) continue;
      // 大事：从点拉一根细线到标签带，再摆标签（放不下就往右让）。
      canvas.drawLine(
        Offset(x, dotY + r + 2),
        Offset(x, _eventLabelTop - 4),
        Paint()
          ..color = divider
          ..strokeWidth = 1,
      );
      boxes.add(
        _LabelBox(
          anchor: x,
          name: _text(e.text, FluentType.caption, textSecondary),
          date: null,
        ),
      );
    }
    if (boxes.isEmpty) return;
    _layout(
      canvas,
      size,
      boxes,
      top: _eventLabelTop,
      rows: 2,
      elbowFrom: dotY + 6,
    );
  }

  /// 把一批标签摆在 [top] 起的 [rows] 行里：逐行**向右让位**（只许往右推、绝不往左
  /// 压回邻居 —— 往左压会叠字，上一版实测踩过），放不下的丢标签（点 / 段还在）。
  ///
  /// ⚠ [rows] 必须与标签内容匹配：**两行文字的段标签只能排一行**（第二行文字会掉到
  /// 轴下面去），单行文字的大事标签才排得下两行（详见带位注释）。
  void _layout(
    Canvas canvas,
    Size size,
    List<_LabelBox> boxes, {
    required double top,
    required int rows,
    double? elbowFrom,
  }) {
    final rowRight = <double>[
      for (var i = 0; i < rows; i++) double.negativeInfinity,
    ];
    final placed = <_LabelBox>[];
    for (final box in boxes) {
      final w = box.width;
      final maxLeft = math.max(0.0, size.width - w);
      var done = false;
      for (var r = 0; r < rowRight.length; r++) {
        final wanted = (box.anchor - w / 2).clamp(0.0, maxLeft).toDouble();
        final left = math.max(
          wanted,
          rowRight[r].isFinite ? rowRight[r] + 8 : 0.0,
        );
        if (left + w <= size.width + 0.5) {
          rowRight[r] = left + w;
          placed.add(box..row = r..left = left);
          done = true;
          break;
        }
      }
      if (!done) {
        // 让不开（窄卡 + 标签太长）：丢掉这个标签，段 / 点照画。
        box.dropped = true;
      }
    }
    // 先画引线（在标签下面），再画文字。
    for (final box in placed) {
      if (box.row == 0) continue; // 第一行贴着点，不用引线
      final labelCenter = box.left + box.width / 2;
      if ((labelCenter - box.anchor).abs() <= 8) continue;
      final elbow = Paint()
        ..color = divider
        ..strokeWidth = 1;
      final y = top + box.row * _eventRowGap;
      final from = elbowFrom ?? top - 4;
      canvas.drawLine(Offset(box.anchor, from), Offset(box.anchor, y - 4), elbow);
      canvas.drawLine(
        Offset(box.anchor, y - 4),
        Offset(labelCenter, y - 4),
        elbow,
      );
    }
    for (final box in placed) {
      final y = top + box.row * _eventRowGap;
      box.name.paint(
        canvas,
        Offset(box.left + (box.width - box.name.width) / 2, y),
      );
      final date = box.date;
      if (date != null) {
        date.paint(
          canvas,
          Offset(box.left + (box.width - date.width) / 2, y + _eventRowGap),
        );
      }
    }
  }

  // ── 今天：红线上一个白心圈（周次由卡片标题行交代）───────────────
  void _paintToday(Canvas canvas, double Function(double) xOf) {
    if (today == null) return;
    final f = axis.fractionOf(today!);
    if (f <= 0 || f >= 1) return;
    final c = Offset(xOf(f), _lineCenter);
    // 线本身就是红 → 「今天」用**白底 + 红环**的圈，与事件点（深色实心）区分开。
    canvas.drawCircle(c, 5.5, Paint()..color = onAccent);
    canvas.drawCircle(
      c,
      5.5,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawCircle(c, 1.5, Paint()..color = accent);
  }

  TextPainter _text(String s, TextStyle style, Color color) => TextPainter(
    text: TextSpan(
      text: s,
      style: style.copyWith(color: color, fontFamily: fontFamily),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  @override
  bool shouldRepaint(covariant _TimelinePainter old) =>
      old.axis.start != axis.start ||
      old.axis.end != axis.end ||
      old.slots != slots ||
      old.events != events ||
      old.today != today ||
      old.accent != accent ||
      old.accent != accent;
}

/// 一个待排布的标签（段标签两行，或大事点的一行）。
class _LabelBox {
  _LabelBox({required this.anchor, required this.name, required this.date});

  /// 它挂在哪根 x 上（段中心 / 事件点的 x）。
  final double anchor;
  final TextPainter name;

  /// 第二行（段的起止）；大事点没有第二行 → null。
  final TextPainter? date;

  double get width =>
      math.max(name.width, date?.width ?? 0);

  int row = 0;
  double left = 0;
  bool dropped = false;
}
