import 'package:flutter/painting.dart' show Color;
import 'package:smarter_jxufe/design/status_palette.dart';

/// 单分项等级 → GUI 语义色。
class TiceGradeStyle {
  static Color colorOf(String grade) => switch (grade.trim()) {
    '优秀' => TiceTone.excellent,
    '良好' => TiceTone.good,
    '及格' => TiceTone.pass,
    '不及格' => TiceTone.fail,
    _ => TiceTone.unknown,
  };
}
