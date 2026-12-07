/// Outcome of one pass through the Windows learning-platform notice runtime.
enum DesktopChaoxingCheckStatus {
  checked,
  seeded,
  busy,
  notDue,
  noAccount,
  disabled,
  accountChanged,
  fetchFailed,
  failed,
}

/// Counts notices separately from tray calls: overflow is one summary call
/// and platform acceptance does not mean the user saw the notification.
class DesktopChaoxingCheckReceipt {
  const DesktopChaoxingCheckReceipt({
    required this.status,
    this.candidateCount = 0,
    this.attemptedCount = 0,
    this.acceptedCount = 0,
    this.ledgerRecorded = false,
  });

  final DesktopChaoxingCheckStatus status;
  final int candidateCount;
  final int attemptedCount;
  final int acceptedCount;
  final bool ledgerRecorded;

  Map<String, Object> toJson() => {
    'checkStatus': status.name,
    'candidateCount': candidateCount,
    'attemptedCount': attemptedCount,
    'acceptedCount': acceptedCount,
    'ledgerRecorded': ledgerRecorded,
  };
}
