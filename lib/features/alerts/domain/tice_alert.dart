/// 「体测成绩」更新的纯领域口径（**国家学生体质健康测试**，赛康精益那套）。
///
/// 用户 2026-11-09 拍板（本次追加）：
/// - 这里指的是 `features/tice` 的**体测成绩**（`queryStuResult.php` 的学年总分 /
///   等级），**不是**教务「体育课评分」—— 后者是课程成绩，判据在「成绩」那两条里；
/// - 判据 = **学年总评分数 / 等级**的变化：新出一学年、或已有学年的成绩被改，都推；
/// - **分项单项**变了不单独推（太吵；用户没要）；
/// - 服务端限制查询时段（用户 2026-11-09 更正为 **6:00–21:00**）：时段之外服务端
///   返回一段纯文本提示 → 那种趟**只写状态行、账本一个字节都不动**，
///   绝不把「没查到」当成「没变化」（时段文案由服务端原文给出，**不硬编码**）；
/// - 仍是**首轮只记账、不推历史**（同「出成绩了」口径）。
library;

import 'package:smarter_jxufe/features/alerts/domain/alert_state.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart'
    show xnDisplayName;

/// 一次查询的结果类别（与 `TiceResultKind` 同构，但这里是**预警侧**的模型，
/// 不 import tice 的 data 层 —— 领域口径只认「拿到了什么」）。
enum TiceReadingKind {
  /// 正常拿到（可能一条学年记录都没有）。
  ok,

  /// 服务端回的是提示文本（不在查询时段 / 系统维护），原文在 `message`。
  notice,

  /// 业务上没有记录（如「该生成绩尚未上传(含免测)」）。
  noRecord,
}

/// 单个测试学年的读数（`year` = 学年起始年：2025 → 2025-2026 学年）。
class TiceYearReading {
  const TiceYearReading({
    required this.year,
    this.totalScore,
    this.totalGrade = '',
  });

  final int year;

  /// 学年总分（服务端给的 `totalScore`；null = 只有等级或都没给）。
  final double? totalScore;

  /// 等级（优秀 / 良好 / 及格 / 不及格；可能为空）。
  final String totalGrade;

  /// 这一学年是不是真有可比的成绩（分数与等级都空 = 没测，不入账）。
  bool get hasResult => totalScore != null || totalGrade.trim().isNotEmpty;

  /// 账本里的稳定签名（`78.5|良好`）。
  String get signature => '${ticeScoreText(totalScore)}|${totalGrade.trim()}';

  @override
  String toString() =>
      'TiceYearReading($year, ${ticeScoreText(totalScore)}, $totalGrade)';
}

/// 一次体测取数的结果。
class TiceReading {
  const TiceReading({
    this.kind = TiceReadingKind.ok,
    this.message = '',
    this.years = const [],
  });

  final TiceReadingKind kind;

  /// 服务端原文（`notice` / `noRecord` 时有意义；界面照实转述）。
  final String message;

  final List<TiceYearReading> years;

  bool get isNotice => kind == TiceReadingKind.notice;

  bool get isOk => kind == TiceReadingKind.ok;

  /// 有可入账的学年记录。
  List<TiceYearReading> get scoredYears => [
    for (final y in years)
      if (y.hasResult) y,
  ];
}

/// 一学年的成绩变化。
class TiceChange {
  const TiceChange({
    required this.year,
    required this.fromScore,
    required this.fromGrade,
    required this.toScore,
    required this.toGrade,
  });

  final int year;

  /// 上一次（`''` = 此前没有这一学年的成绩）。
  final String fromScore;
  final String fromGrade;

  /// 这一次。
  final String toScore;
  final String toGrade;

  /// 这一学年此前没成绩（= 新出的成绩，不是被改）。
  bool get isNew => fromScore.isEmpty && fromGrade.isEmpty;
}

/// 这一趟的比对结果。
class TiceAlertPlan {
  const TiceAlertPlan({
    required this.changes,
    required this.firstRun,
    required this.signatures,
  });

  /// 变了 / 新出的学年（**首轮恒为空**）。
  final List<TiceChange> changes;

  final bool firstRun;

  /// 更新后的账本 = 学年（字符串）→ 签名。
  final Map<String, String> signatures;

  int get total => changes.length;
}

/// 比对「当前各学年读数」与账本。
TiceAlertPlan ticeAlertPlan({
  required List<TiceYearReading> years,
  required AlertState state,
}) {
  final current = <String, TiceYearReading>{};
  for (final y in years) {
    if (!y.hasResult) continue; // 没测的学年不入账（也不会被当成「成绩被撤」）
    current['${y.year}'] = y;
  }
  final signatures = <String, String>{
    for (final entry in current.entries) entry.key: entry.value.signature,
  };

  if (!state.ticeSeeded) {
    return TiceAlertPlan(
      changes: const [],
      firstRun: true,
      signatures: signatures,
    );
  }

  final changes = <TiceChange>[];
  for (final entry in current.entries) {
    // 账本里的签名是**上次写进去的原文**（可能来自旧版本 / 服务端的 `78.50`）→
    // 先按同一套格式归一，再比 —— 否则同值不同写法会被误判成「成绩变了」。
    final parts = (state.ticeSignatures[entry.key] ?? '').split('|');
    final prevScore = _normalizeScore(parts.isNotEmpty ? parts[0] : '');
    final prevGrade = parts.length > 1 ? parts[1].trim() : '';
    final curScore = ticeScoreText(entry.value.totalScore);
    final curGrade = entry.value.totalGrade.trim();
    if (prevScore == curScore && prevGrade == curGrade) continue;
    changes.add(
      TiceChange(
        year: entry.value.year,
        fromScore: prevScore,
        fromGrade: prevGrade,
        toScore: curScore,
        toGrade: curGrade,
      ),
    );
  }
  changes.sort((a, b) => a.year.compareTo(b.year));
  return TiceAlertPlan(
    changes: changes,
    firstRun: false,
    signatures: signatures,
  );
}

/// 单学年的变化文案。
String ticeChangeText(TiceChange change) {
  final label = xnDisplayName(change.year);
  final to = _withGrade(change.toScore, change.toGrade);
  if (change.isNew) return '$label 体测成绩出来了：$to';
  if (change.fromScore != change.toScore && change.toScore.isNotEmpty) {
    final from = _withGrade(change.fromScore, '');
    return '$label $from → $to';
  }
  // 只有等级变了（或分数被撤下）。
  final from = _withGrade(change.fromScore, change.fromGrade);
  return '$label 体测成绩更新：$from → $to';
}

String _withGrade(String score, String grade) {
  final s = score.trim();
  final g = grade.trim();
  if (s.isEmpty) return g.isEmpty ? '—' : g;
  return g.isEmpty ? '$s 分' : '$s 分（$g）';
}

/// 通知标题 / 正文（多个学年并进一条）。
({String title, String body}) ticeAlertText(TiceAlertPlan plan) => (
  title: '体测成绩更新',
  body: plan.changes.map(ticeChangeText).join('；'),
);

/// 把比对结果写回账本。
AlertState ticeAlertApplyPlan(AlertState state, TiceAlertPlan plan) =>
    state.copyWith(ticeSignatures: plan.signatures, ticeSeeded: true);

/// 分数显示：整数不带小数点（78 而不是 78.0），一位小数照旧（78.5）。
///
/// 同时用作**变更判据**：服务端 `78.50 → 78.5` 这种同数值不同写法不该响。
String ticeScoreText(double? score) {
  if (score == null || !score.isFinite) return '';
  final rounded = double.parse(score.toStringAsFixed(1));
  return rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toStringAsFixed(1);
}

/// 账本里那串分数（字符串形态）→ 同一套显示口径；认不出就返回空串。
String _normalizeScore(String raw) => ticeScoreText(double.tryParse(raw.trim()));

/// 体测要查哪几个学年（入学年起、最多四个学年，且**只查已经发生的学年**）。
///
/// 口径对齐体测页（`tice_screen.dart` 的 `_runYears`：入学年 + 1 + 2 + 第四学年），
/// 但**裁掉未来学年**：四年制新生第二年时，后两个学年还不存在，白查两趟。
///
/// [enrollYear] 取不到（null / ≤ 0）→ 只查今年（与体测页的兜底一致）。
List<int> ticeQueryYears({required int? enrollYear, required int now}) {
  final start = enrollYear ?? 0;
  if (start <= 0 || start > now) return [now];
  final end = now < start + 3 ? now : start + 3;
  return [for (var y = start; y <= end; y++) y];
}
