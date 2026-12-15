import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';

String schoolCalendarGridKey(String account, int xn, int xq) =>
    sha256.convert(utf8.encode(jsonEncode([account, xn, xq]))).toString();

final schoolCalendarGridStore = CardSnapshotStore<SchoolCalendar>(
  boxName: 'schoolCalendarGridCache',
  version: 1,
  maxAge: const Duration(days: 7),
  encode: (calendar) {
    if (!_validGrid(calendar)) {
      throw FormatException('Invalid school calendar grid');
    }
    return encodeSchoolCalendarGrid(calendar);
  },
  decode: _decodeSchoolCalendarGrid,
);

SchoolCalendar? _decodeSchoolCalendarGrid(Map<String, dynamic> json) {
  final xn = json['xn'] as int;
  final months = <CalendarMonth>[];
  for (final rawMonth in json['months'] as List) {
    final month = rawMonth as Map<String, dynamic>;
    final year = month['year'] as int;
    final number = month['month'] as int;
    final rows = <CalendarWeekRow>[];
    for (final rawWeek in month['weeks'] as List) {
      final week = rawWeek as Map<String, dynamic>;
      final days = List<int?>.from(week['days'] as List);
      final kinds = List<String?>.from(week['kinds'] as List);
      rows.add(
        CalendarWeekRow(
          weekNo: week['weekNo'] as String?,
          days: days,
          kinds: [
            for (final kind in kinds)
              kind == null ? null : CalendarDayKind.values.byName(kind),
          ],
        ),
      );
    }
    months.add(CalendarMonth(year: year, month: number, rows: rows));
  }
  final calendar = SchoolCalendar(
    title: json['title'] as String,
    xn: xn,
    xq: json['xq'] as int,
    months: months,
    notes: List<String>.from(json['notes'] as List),
  );
  return _validGrid(calendar) ? calendar : null;
}

bool _validGrid(SchoolCalendar calendar) {
  if (calendar.months.isEmpty) return false;
  for (final month in calendar.months) {
    if (month.year < calendar.xn ||
        month.year > calendar.xn + 1 ||
        month.month < 1 ||
        month.month > 12) {
      return false;
    }
    final daysInMonth = month.daysInMonth;
    if (month.rows.any(
      (row) =>
          row.days.length != 7 ||
          row.kinds.length != 7 ||
          row.days.any((day) => day != null && (day < 1 || day > daysInMonth)),
    )) {
      return false;
    }
  }
  return true;
}
