/// Inclusive range of local calendar dates offered for scheduled reopening.
class NetworkReopenDateWindow {
  NetworkReopenDateWindow(DateTime now)
    : earliest = DateTime(now.year, now.month, now.day + 1),
      latest = DateTime(now.year, now.month, now.day + 90);

  final DateTime earliest;
  final DateTime latest;

  bool contains(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return !day.isBefore(earliest) && !day.isAfter(latest);
  }
}
