enum LibspSyncStatus { idle, running, ok, failed }

enum LibspSessionOutcome {
  uploaded,
  uploadFailed,
  restorePreviewFailed,
  restoreAccountChanged,
  restoreBlocked,
  restored,
  restoreFailed,
  clearAccountChanged,
  cleared,
  clearIncomplete,
  clearFailed,
}

/// Allowlisted projection of the live GUI controller for its current account.
class LibspSessionSnapshot {
  const LibspSessionSnapshot({
    required this.hasAccount,
    required this.busy,
    required this.status,
    required this.outcome,
  });

  final bool hasAccount;
  final bool busy;
  final LibspSyncStatus status;
  final LibspSessionOutcome? outcome;

  Map<String, Object?> toJson() => {
    'scope': 'gui_current_account',
    'hasAccount': hasAccount,
    'busy': busy,
    'status': status.name,
    'outcome': outcome?.name,
  };

  static LibspSessionSnapshot? fromJson(Object? value) {
    if (value is! Map ||
        value['scope'] != 'gui_current_account' ||
        value['hasAccount'] is! bool ||
        value['busy'] is! bool) {
      return null;
    }
    final status = LibspSyncStatus.values.asNameMap()[value['status']];
    final code = value['outcome'];
    final outcome = LibspSessionOutcome.values.asNameMap()[code];
    if (status == null || (code != null && outcome == null)) return null;
    return LibspSessionSnapshot(
      hasAccount: value['hasAccount'] as bool,
      busy: value['busy'] as bool,
      status: status,
      outcome: outcome,
    );
  }
}
