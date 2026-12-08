import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/core/navigation/desktop_history_request.dart';
import 'package:smarter_jxufe/core/navigation/route_history.dart';
import 'package:smarter_jxufe/core/navigation/service_nav.dart';
import 'package:smarter_jxufe/core/web/browser_nav.dart';
import 'package:uuid/uuid.dart';

final windowNavigationProvider = Provider<WindowNavigation>(
  (ref) => WindowNavigation(ref.read(routeHistoryProvider)),
);

/// The live title-bar navigation, not a second saved route history.
class WindowNavigation {
  WindowNavigation(this.history);

  final RouteHistory history;
  final _session = const Uuid().v4();

  String? _id(int? id) => id == null ? null : '$_session:$id';

  String? get backTarget => browserNavService.state.canGoBack
      ? 'webview'
      : history.canGoBack ? 'app' : null;

  String? get forwardTarget => browserNavService.state.canGoForward
      ? 'webview'
      : history.canGoForward ? 'app' : null;

  String? back() {
    if (browserNavService.goBack()) return 'webview';
    return history.goBack() ? 'app' : null;
  }

  String? forward() {
    if (browserNavService.goForward()) return 'webview';
    return history.goForward() ? 'app' : null;
  }

  String? go(String id) {
    final index = history.entries.indexWhere((entry) => _id(entry.id) == id);
    return history.goTo(index) ? 'app' : null;
  }

  Map<String, Object?> dispatch(DesktopHistoryAction? action, String? id) =>
      switch (action) {
        null => snapshot(),
        DesktopHistoryAction.back => {'source': back()},
        DesktopHistoryAction.forward => {'source': forward()},
        DesktopHistoryAction.go => {'source': id == null ? null : go(id)},
        DesktopHistoryAction.open => {
          'source': id != null && openDesktopServiceScreen(id) ? 'app' : null,
        },
      };

  Map<String, Object?> snapshot() {
    final entries = history.entries;
    final active = history.activePathIndices();
    final forward = history.forwardTargetIndex;
    return {
      'currentId': _id(history.current?.id),
      'appForwardId': forward < 0 ? null : _id(entries[forward].id),
      'backTarget': backTarget,
      'forwardTarget': forwardTarget,
      'pages': [
        for (final page in desktopServiceScreens().entries)
          {'id': page.key, 'label': page.value},
      ],
      'entries': [
        for (final (index, entry) in entries.indexed)
          {
            'id': _id(entry.id),
            'parentId': _id(entry.parentId),
            'label': entry.label,
            'canRestore': entry.canRestore,
            'activePath': active.contains(index),
          },
      ],
    };
  }
}
