import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/comprehensive_service/domain/volunteer_hours_stats.dart';

/// Year-specific aggregates only. Activity details and sessions are not persisted.
final _store = CardSnapshotStore<VolunteerHoursStats>(
  boxName: 'dashboardVolunteerHours',
  version: 1,
  maxAge: const Duration(hours: 24),
  encode: (stats) => {
    'xn': stats.xn,
    'total': stats.total,
    'currentYear': stats.currentYear,
    'previousYear': stats.previousYear,
    'yearKnown': stats.yearKnown,
  },
  decode: (json) {
    final xn = json['xn'];
    final total = _hours(json['total']);
    final current = _hours(json['currentYear']);
    final previous = _hours(json['previousYear']);
    final yearKnown = json['yearKnown'];
    if (xn is! int || total == null || current == null || previous == null ||
        yearKnown is! bool || (!yearKnown && (current != 0 || previous != 0))) {
      return null;
    }
    return VolunteerHoursStats(
      total: total,
      currentYear: current,
      previousYear: previous,
      xn: xn,
      yearKnown: yearKnown,
    );
  },
);

String _yearKey(String account, int xn) => '$account/$xn';

Future<void> writeVolunteerHoursSnapshot(
  String account,
  VolunteerHoursStats stats,
  DateTime savedAt,
) => _store.write(_yearKey(account, stats.xn), stats, savedAt);

Future<({VolunteerHoursStats value, DateTime savedAt})?>
readVolunteerHoursSnapshot(String account, int xn) async {
  final snapshot = await _store.read(_yearKey(account, xn));
  if (snapshot != null) return snapshot.value.xn == xn ? snapshot : null;

  // A legacy dashboard record can serve its primary year, never its comparison
  // year: the comparison may have used a fallback calendar window.
  final legacy = await _store.read(account);
  return legacy?.value.xn == xn ? legacy : null;
}

double? _hours(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value.toDouble() : null;
