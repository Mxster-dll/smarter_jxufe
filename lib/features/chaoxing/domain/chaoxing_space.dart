/// Allowlisted display data from the authenticated learning-space landing page.
class ChaoxingSpace {
  ChaoxingSpace({required this.title, required Iterable<String> menu})
    : menu = List.unmodifiable(menu);

  final String title;
  final List<String> menu;
}
