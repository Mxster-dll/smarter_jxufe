/// The outcome of one check in the running Windows app.
enum DesktopAlertCheckStatus {
  checked,
  busy,
  notDue,
  noAccount,
  disabled,
  accountChanged,
  failed,
}

/// Candidates, platform attempts, and platform acceptance are distinct.
/// Acceptance is not evidence that a notification was shown.
class DesktopAlertCheckReceipt {
  const DesktopAlertCheckReceipt({
    required this.status,
    this.candidateCount = 0,
    this.attemptedCount = 0,
    this.acceptedCount = 0,
    this.ledgerRecorded = false,
  });

  final DesktopAlertCheckStatus status;
  final int candidateCount;
  final int attemptedCount;
  final int acceptedCount;

  /// Whether the completed check result was saved, not whether a skipped
  /// check ever normalized the account field in the ledger.
  final bool ledgerRecorded;

  Map<String, Object> toJson() => {
    'checkStatus': status.name,
    'candidateCount': candidateCount,
    'attemptedCount': attemptedCount,
    'acceptedCount': acceptedCount,
    'ledgerRecorded': ledgerRecorded,
  };
}
