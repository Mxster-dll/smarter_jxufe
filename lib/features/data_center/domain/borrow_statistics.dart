/// A null count means the source returned no record for this period.
typedef BorrowStatisticRow = ({String label, int? count, int displayCount});

/// Project a successful borrow-count response in the card's display order.
List<BorrowStatisticRow> projectBorrowStatistics(Map<String, int> counts) => [
  for (final label in const ['本周', '本月', '本年'])
    (label: label, count: counts[label], displayCount: counts[label] ?? 0),
];
