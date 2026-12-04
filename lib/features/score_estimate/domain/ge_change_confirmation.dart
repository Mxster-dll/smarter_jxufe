/// User-visible review of a proposed ledger change. Building this is read-only.
class GeChangeConfirmation {
  const GeChangeConfirmation({
    required this.title,
    required this.summary,
    required this.impact,
    required this.confirmLabel,
    this.unmatchedLabel,
  });

  final String title;
  final String summary;
  final String impact;
  final String confirmLabel;
  final String? unmatchedLabel;

  Map<String, Object?> toJson() => {
    'title': title,
    'summary': summary,
    'impact': impact,
    'confirmLabel': confirmLabel,
    if (unmatchedLabel != null) 'unmatchedLabel': unmatchedLabel,
  };
}
