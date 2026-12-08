/// The allowlisted actions for a running desktop window's route history.
enum DesktopHistoryAction { back, forward, go, open }

typedef DesktopWindowHistory = Map<String, Object?>? Function(
  DesktopHistoryAction? action, String? id,
);
