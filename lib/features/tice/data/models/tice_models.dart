import 'package:flutter/painting.dart' show Color;
import 'package:smarter_jxufe/design/status_palette.dart';

/// 国家学生体质健康测试（赛康精益 www.skjycx.com）数据模型。
///
/// 接口为微信小程序「赛康精益」后端：POST /src/StuSpace/queryStuResult.php。
/// 本 App 仅查询当前登录账号本人，学号取自登录账号。

/// 单分项成绩。
class TiceItem {
  /// 项目代码，如 whScore / FHLScore / RUN50Score / LDTScore / ZWTScore /
  /// RUNScore / YTYWScore（男=引体向上，女=仰卧起坐，同一代码按性别解释）。
  final String code;

  /// 服务端返回的项目名称（如「身高体重」「耐力跑」「仰卧起坐」）。
  final String name;

  /// 原始成绩（如 20.5、5879、3'47''、13）。
  final String result;

  /// 分项得分。
  final String score;

  /// 等级：优秀 / 良好 / 及格 / 不及格（可能为空 = 该项未测/缺测）。
  final String grade;

  const TiceItem({
    required this.code,
    required this.name,
    required this.result,
    required this.score,
    required this.grade,
  });

  factory TiceItem.fromJson(String code, Object? json) {
    final map = json is Map
        ? json.map((k, v) => MapEntry(k.toString(), v))
        : const <String, Object?>{};
    return TiceItem(
      code: code,
      name: map['testItem'] as String? ?? '',
      result: _str(map['result']),
      score: _str(map['score']),
      grade: _str(map['testclass']),
    );
  }
}

/// 单个测试学年的结果（一年一条）。
class TiceYearResult {
  final int year;
  final double? totalScore;
  final String totalGrade;
  final List<TiceItem> items;

  const TiceYearResult({
    required this.year,
    required this.totalScore,
    required this.totalGrade,
    required this.items,
  });
}

/// 接口返回的学生档案信息。
class TiceStuInfo {
  final String stuNum;
  final String stuName;
  final String stuSex;
  final String gradeNum;
  final String deptName;

  const TiceStuInfo({
    required this.stuNum,
    required this.stuName,
    required this.stuSex,
    required this.gradeNum,
    required this.deptName,
  });
}

/// 一次查询的结果类别。
enum TiceResultKind {
  /// 正常拿到成绩。
  ok,

  /// 服务端返回的是**提示文本**而非成绩 —— 例：非查询时段返回纯文本
  /// 「允许学校学生成绩查询的时间为:9:00:00~21:00:00。」
  /// [TiceResult.message] 即原文，界面直接照显（时段由服务端给出，**不硬编码**）。
  notice,

  /// 业务失败：这一学段确实没有成绩（如「该生成绩尚未上传(含免测)」）。
  noRecord,
}

/// 一次查询的结果。ok=false 时 message 为原因（如「该生成绩尚未上传(含免测)」）。
class TiceResult {
  final TiceResultKind kind;
  final String message;
  final TiceStuInfo? info;

  /// 命中学年的成绩，按年份升序。
  final List<TiceYearResult> years;

  const TiceResult({
    this.kind = TiceResultKind.ok,
    required this.message,
    this.info,
    this.years = const [],
  });

  /// 是否拿到成绩（兼容既有调用：首页/综测取分只看这个）。
  bool get ok => kind == TiceResultKind.ok;

  /// 服务端给的是提示文本（时段限制等），而非「该学年无成绩」。
  bool get isNotice => kind == TiceResultKind.notice;

  /// 取某一学年的成绩：优先精确命中 [year]；只有一条记录时才按那一条认。
  ///
  /// 为什么留退路：接口按「学年窗口内的某个日期」过滤，实测会把年份归一化
  /// （如传 2025-11-01 命中 `year: 2025`），个别账号的跨年数据形态还没覆盖；
  /// 但**多条记录时绝不乱认** —— 认错年份会把两年的成绩算重。
  TiceYearResult? bestYear(int year) {
    for (final y in years) {
      if (y.year == year) return y;
    }
    return years.length == 1 ? years.first : null;
  }
}

/// 单分项等级 → 语义色。优秀绿 / 良好蓝 / 及格橙 / 不及格红。
class TiceGradeStyle {
  static const excellent = TiceTone.excellent;
  static const good = TiceTone.good;
  static const pass = TiceTone.pass;
  static const fail = TiceTone.fail;

  static Color colorOf(String grade) => switch (grade.trim()) {
        '优秀' => excellent,
        '良好' => good,
        '及格' => pass,
        '不及格' => fail,
        _ => TiceTone.unknown,
      };
}

String _str(Object? v) => v == null ? '' : '$v';
