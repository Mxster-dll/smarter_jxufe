/// Labels below this priority never enter the map's text layout.
const campusMapLabelMinPriority = 2;

/// The same queue feeds screen layout and CLI discovery. Preserve source order
/// among equal priorities, since it decides which overlapping label wins.
List<T> campusMapLabelCandidates<T>(
  Iterable<T> labels,
  int Function(T) priorityOf,
) {
  final ordered = <({int index, T label, int priority})>[];
  for (final (index, label) in labels.indexed) {
    final priority = priorityOf(label);
    if (priority >= campusMapLabelMinPriority) {
      ordered.add((index: index, label: label, priority: priority));
    }
  }
  ordered.sort((a, b) {
    final priority = b.priority.compareTo(a.priority);
    return priority == 0 ? a.index.compareTo(b.index) : priority;
  });
  return [for (final entry in ordered) entry.label];
}
