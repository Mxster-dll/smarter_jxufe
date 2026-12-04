/// Allowlisted display data from the authenticated learning-space landing page.
enum ChaoxingSpaceDestination { inbox, courses }

typedef ChaoxingSpaceMenuEntry = ({String label, ChaoxingSpaceDestination? destination});

class ChaoxingSpace {
  ChaoxingSpace({required this.title, required Iterable<ChaoxingSpaceMenuEntry> entries})
    : entries = List.unmodifiable(entries);

  final String title;
  final List<ChaoxingSpaceMenuEntry> entries;

  List<String> get menu => List.unmodifiable(entries.map((entry) => entry.label));
}
