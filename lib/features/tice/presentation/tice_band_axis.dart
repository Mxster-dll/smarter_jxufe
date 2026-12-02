/// 体测分项「细刻度轴」—— 一条轴，不挂文字（用户 2026-11-07 口径：
/// 「不要显示文字，只有分段；完整表是可以的，不过我更希望实现成一条轴」）。
///
/// 一条轴 = 总局表里**每一个得分档一段**（10 / 20 / 30 / … / 100），
/// 段宽 = 该档在**成绩**上覆盖的区间（不是等宽）：跑步类不及格段的
/// 20 秒一格会明显比优秀段宽，一眼能看出「离下一档还差多少」。
///
/// - 普通项目：[TiceItemStandard.segments]（左 = 最差，右 = 最好）；
/// - BMI：**中间满分、两端不是** —— 走 [ticeBmiSegments] 的区间带，
///   低体重 80 / 正常 100 / 超重 80 / 肥胖 60（用户点名的那个 bug）。
library;

import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_grade_style.dart';

/// 某一档的颜色：按等级上色（优秀绿 / 良好蓝 / 及格橙 / 不及格红），
/// 低等级压成淡色 —— 20 段挤在一条轴上也不糊。
Color ticeBandColor(BuildContext context, double score) {
  final tier = ticeGradeText(score);
  final base = AppColors.tone(context, TiceGradeStyle.colorOf(tier));
  final alpha = switch (tier) {
    '优秀' => 1.0,
    '良好' => 0.78,
    '及格' => 0.55,
    _ => 0.38,
  };
  return base.withValues(alpha: alpha);
}

/// 分项细刻度轴。
///
/// [segments] 的 `from` / `to` 是 0~1；[marker] 是当前成绩在轴上的位置
/// （0~1，可为空 = 没成绩、不画标记）。
class TiceBandAxis extends StatelessWidget {
  const TiceBandAxis({
    super.key,
    required this.segments,
    this.marker,
    this.height = 16,
  });

  final List<TiceAxisSegment> segments;
  final double? marker;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) return SizedBox(height: height);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _TiceBandAxisPainter(
          segments: segments,
          colors: [
            for (final segment in segments)
              ticeBandColor(context, segment.score),
          ],
          // 档与档之间那道细缝 = 卡片底色，看起来像把轴切成 20 格。
          gap: appCardColorOf(scheme),
          marker: marker?.clamp(0.0, 1.0),
          markerFill: appCardColorOf(scheme),
          markerBorder: scheme.onSurfaceVariant.withValues(alpha: 0.55),
        ),
      ),
    );
  }
}

class _TiceBandAxisPainter extends CustomPainter {
  _TiceBandAxisPainter({
    required this.segments,
    required this.colors,
    required this.gap,
    required this.marker,
    required this.markerFill,
    required this.markerBorder,
  });

  final List<TiceAxisSegment> segments;
  final List<Color> colors;
  final Color gap;
  final double? marker;
  final Color markerFill;
  final Color markerBorder;

  @override
  void paint(Canvas canvas, Size size) {
    const trackHeight = 8.0;
    final trackTop = (size.height - trackHeight) / 2;
    final rect = Rect.fromLTWH(0, trackTop, size.width, trackHeight);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(4));

    canvas.save();
    canvas.clipRRect(rrect);
    for (var i = 0; i < segments.length; i++) {
      final s = segments[i];
      final x0 = s.from * size.width;
      final x1 = s.to * size.width;
      if (x1 - x0 <= 0) continue;
      canvas.drawRect(
        Rect.fromLTRB(x0, trackTop, x1, trackTop + trackHeight),
        Paint()..color = colors[i],
      );
    }
    final divider = Paint()
      ..color = gap
      ..strokeWidth = 1;
    for (final s in segments) {
      final x = s.from * size.width;
      if (x <= 0.5 || x >= size.width - 0.5) continue;
      canvas.drawLine(
        Offset(x, trackTop),
        Offset(x, trackTop + trackHeight),
        divider,
      );
    }
    canvas.restore();

    final m = marker;
    if (m == null || size.width <= 4) return;
    final x = (m * size.width).clamp(1.5, size.width - 1.5);
    final bar = RRect.fromRectAndRadius(
      Rect.fromLTWH(x - 1.5, 0, 3, size.height),
      const Radius.circular(1.5),
    );
    canvas.drawRRect(bar, Paint()..color = markerFill);
    canvas.drawRRect(
      bar,
      Paint()
        ..color = markerBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_TiceBandAxisPainter old) =>
      old.marker != marker ||
      !identical(old.segments, segments) ||
      old.gap != gap ||
      old.markerFill != markerFill;
}
