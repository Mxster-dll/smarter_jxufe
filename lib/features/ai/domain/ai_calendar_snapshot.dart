/// Public, offline context used in both AI frontends' system prompts.
library;

import 'package:smarter_jxufe/features/school_calendar/domain/school_term.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/teaching_week.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';

String aiCalendarSnapshot(
  DateTime now, {
  required List<WxSemesterArrangement> terms,
}) {
  const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  String two(int value) => value.toString().padLeft(2, '0');
  final lines = <String>[
    '现在：${now.year}-${two(now.month)}-${two(now.day)} 周${weekdays[now.weekday - 1]} '
    '${two(now.hour)}:${two(now.minute)}',
  ];
  final term = currentSchoolTerm(now, terms: terms);
  final day = DateTime(now.year, now.month, now.day);
  // Do not attach a previous term's week to the next term during a break,
  // or extrapolate a week from a term whose bundled calendar has ended.
  final week = resolveTeachingWeek(day, forTerm: term, terms: [
    for (final candidate in terms)
      if (!candidate.end.isBefore(day)) candidate,
  ]);
  final termName = myTermLabel(term);
  final weekLabel = week == null ? '' : (week.isBeforeTerm
      ? '，尚未开学（第 0 周）' : '，${week.label}');
  lines.add('学期：$termName（xn=${term.xn}，xq=${term.xq}）$weekLabel');
  final choices = availableSchoolTermsFrom(terms, current: term, limit: 4);
  if (choices.length > 1) {
    lines.add(
      '可选学期：${availableTermsHintFrom(choices, current: term)}'
      '（问别的学期时把这组 xn/xq 传给课表类工具）',
    );
  }
  return lines.join('\n');
}

/// 可选学期清单（离线校历快照 + 当下学期），从新到旧最多 [limit] 个。
List<({int xn, int xq})> availableSchoolTermsFrom(
  List<WxSemesterArrangement> terms, {
  required ({int xn, int xq}) current,
  int limit = 6,
}) {
  final candidates = {for (final t in terms) (xn: t.xn, xq: t.xq), current};
  final valid = [
    for (final t in candidates)
      if (t.xn >= 2000 && t.xn <= 2100 && t.xq >= 0 && t.xq <= 2) t,
  ]..sort((a, b) => a.xn != b.xn ? b.xn.compareTo(a.xn) : b.xq.compareTo(a.xq));
  return valid.take(limit).toList();
}

/// 提示词与「那个学期查不到」的工具错误文案共用。
String availableTermsHintFrom(
  List<({int xn, int xq})> terms, {
  required ({int xn, int xq}) current,
}) => terms
    .map(
      (t) => '${myTermLabel(t)}（xn=${t.xn}，xq=${t.xq}'
          '${t == current ? '，本学期' : ''}）',
    )
    .join(' / ');

/// AI 提示词与课表工具共用的紧凑学期显示名。
String myTermLabel(({int xn, int xq}) term) {
  if (term.xn == 0) return '未知学期';
  final name = term.xq == 0 ? '第一学期' : (term.xq == 1 ? '第二学期' : '第 ${term.xq} 学段');
  return '${term.xn}-${term.xn + 1}学年$name';
}
