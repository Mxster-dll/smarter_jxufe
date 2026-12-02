import 'dart:async';

/// Settles explicit CDP navigation against the main document that it started.
class EhallBrowserNavigation {
  EhallBrowserNavigation({required bool Function(String) isAllowedTarget})
    : _isAllowedTarget = isAllowedTarget;

  final bool Function(String) _isAllowedTarget;
  _NavigationAttempt? _attempt;

  void onLifecycleEvent(Map<Object?, Object?> params) {
    final attempt = _attempt;
    final frame = params['frameId'];
    final loader = params['loaderId'];
    if (attempt == null || params['name'] != 'load' ||
        frame is! String || loader is! String) {
      return;
    }
    final document = (frame, loader);
    if (attempt.expected == document) {
      if (!attempt.settled.isCompleted) attempt.settled.complete(true);
    } else if (attempt.expected == null) {
      // A small document can finish before CDP replies to Page.navigate.
      attempt.earlyLoads.add(document);
      if (attempt.earlyLoads.length > 64) {
        attempt.earlyLoads.remove(attempt.earlyLoads.first);
      }
    }
  }

  void onDisconnect() {
    final attempt = _attempt;
    if (attempt != null && !attempt.settled.isCompleted) {
      attempt.settled.complete(false);
    }
  }

  Future<String> run(
    String url,
    Future<Map<String, Object?>> Function(String, Map<String, Object?>) send,
  ) async {
    if (_attempt != null) throw StateError('已有页面导航正在进行。');
    final attempt = _NavigationAttempt();
    _attempt = attempt;
    try {
      final result = await send('Page.navigate', {'url': url});
      final frameId = result['frameId'];
      final loaderId = result['loaderId'];
      final error = result['errorText'];
      if (frameId is! String || result['isDownload'] == true ||
          (error is String && error.isNotEmpty)) {
        throw StateError('页面导航失败。');
      }
      if (loaderId is String) {
        final expected = (frameId, loaderId);
        attempt.expected = expected;
        if (attempt.earlyLoads.contains(expected) && !attempt.settled.isCompleted) {
          attempt.settled.complete(true);
        }
        if (!await attempt.settled.future.timeout(const Duration(seconds: 30))) {
          throw StateError('浏览器连接已关闭。');
        }
      }
      final root = await send('Page.getFrameTree', const {});
      final tree = root['frameTree'];
      final frame = tree is Map ? tree['frame'] : null;
      final failed = frame is Map ? frame['unreachableUrl'] : null;
      if (frame is! Map || frame['id'] != frameId ||
          (loaderId is String && frame['loaderId'] != loaderId) ||
          (failed is String && failed.isNotEmpty)) {
        throw StateError('无法确认页面导航结果。');
      }
      final landing = frame['url'];
      if (landing is! String || !_isAllowedTarget(landing)) {
        throw StateError('页面未落在智慧江财门户。');
      }
      final uri = Uri.parse(landing).normalizePath();
      if (uri.pathSegments.isNotEmpty &&
          uri.pathSegments.first.toLowerCase() == 'amp-auth-adapter') {
        throw StateError('页面尚未离开门户认证流程。');
      }
      // Navigation is not an authentication trace: do not serialize redirect
      // parameters or fragments, which can hold session or service tickets.
      return uri.origin + uri.path;
    } finally {
      _attempt = null;
    }
  }
}

class _NavigationAttempt {
  final earlyLoads = <(String, String)>{};
  final settled = Completer<bool>();
  (String, String)? expected;
}
