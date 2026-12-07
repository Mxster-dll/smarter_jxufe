import 'dart:async';

import 'package:smarter_jxufe/core/web/cdp_get_reload.dart';
import 'package:smarter_jxufe/core/web/cdp_page_document.dart';

typedef _SendCommand = Future<Map<String, Object?>> Function(
  String method, Map<String, Object?> params,
);

typedef BrowserHistoryState = ({bool canGoBack, bool canGoForward});

/// Traverses browser history and refreshes known GET documents. A successful
/// CDP command acknowledgement is not enough to report a completed move.
class CdpPageTraversal {
  CdpPageTraversal({
    required Future<Map<String, Object?>> Function(String, Map<String, Object?>)
    send,
    required Future<CdpPageDocument> Function() currentDocument,
    required bool Function(String) isAllowedTarget,
  }) : _send = send,
       _currentDocument = currentDocument,
       _isAllowedTarget = isAllowedTarget,
       _reload = CdpGetReload(isAllowedTarget: isAllowedTarget);

  final _SendCommand _send;
  final Future<CdpPageDocument> Function() _currentDocument;
  final bool Function(String) _isAllowedTarget;
  final CdpGetReload _reload;
  _PageTransition? _transition;

  Future<bool> back() => _moveHistory(-1);
  Future<bool> forward() => _moveHistory(1);

  /// Reports traversable neighbors, without moving or exposing history URLs.
  Future<BrowserHistoryState> historyState() => readFromCdpPageDocument(
    _currentDocument,
    () async {
      final history = await _readHistory();
      return (
        canGoBack: _targetAt(history.entries, history.index - 1) != null,
        canGoForward: _targetAt(history.entries, history.index + 1) != null,
      );
    },
  );

  Future<bool> _moveHistory(int delta) async {
    final from = await _currentDocument();
    final history = await _readHistory();
    final target = _targetAt(history.entries, history.index + delta);
    if (target == null) return false;
    final (id: entryId, :url) = target;
    if (from != await _currentDocument()) {
      throw StateError('导航前页面已经发生跳转。');
    }
    return _settle(
      from,
      historyUrl: url,
      start: () async {
        await _send('Page.navigateToHistoryEntry', {'entryId': entryId});
        return true;
      },
      verify: () async {
        final finalHistory = await _readHistory();
        final current = finalHistory.entries[finalHistory.index];
        if (current is! Map || current['id'] != entryId) {
          throw StateError('无法确认浏览器已进入目标历史条目。');
        }
      },
    );
  }

  ({int id, String url})? _targetAt(List<Object?> entries, int index) {
    if (index < 0 || index >= entries.length) return null;
    final entry = entries[index];
    if (entry case {'id': final int id, 'url': final String url}) {
      // Do not restore browser bootstrap, authentication, or off-site entries.
      return _isAllowedTarget(url) ? (id: id, url: url) : null;
    }
    throw StateError('浏览器历史条目无效。');
  }

  Future<bool> reload() async {
    final from = await _currentDocument();
    return _settle(
      from,
      start: () => _reload.run(_send, expectedLoaderId: from.loaderId),
    );
  }

  Future<({int index, List<Object?> entries})> _readHistory() async {
    final history = await _send('Page.getNavigationHistory', const {});
    final index = history['currentIndex'];
    final entries = history['entries'];
    if (index is! int || entries is! List ||
        index < 0 || index >= entries.length) {
      throw StateError('浏览器未返回有效导航历史。');
    }
    return (index: index, entries: entries);
  }

  Future<bool> _settle(
    CdpPageDocument from, {
    String? historyUrl,
    required Future<bool> Function() start,
    Future<void> Function()? verify,
  }) async {
    if (_transition != null) throw StateError('已有页面导航正在进行。');
    final transition = _PageTransition(from, historyUrl);
    _transition = transition;
    try {
      if (!await start()) return false;
      final loader = await transition.settled.future.timeout(
        const Duration(seconds: 30),
      );
      if (loader == null) throw StateError('浏览器连接已关闭。');
      if (verify != null) await verify();
      final landing = await _currentDocument();
      if (landing.frameId != from.frameId || landing.loaderId != loader ||
          (loader == from.loaderId && landing.url != historyUrl)) {
        throw StateError('无法确认页面导航结果。');
      }
      return true;
    } finally {
      _transition = null;
    }
  }

  void onEvent(String method, Map<Object?, Object?> params) {
    if (method == 'Network.requestWillBeSent') {
      _reload.onRequest(params);
      return;
    }
    final transition = _transition;
    if (transition == null || transition.settled.isCompleted) return;
    final from = transition.from;
    if (method == 'Page.navigatedWithinDocument' &&
        params['frameId'] == from.frameId &&
        transition.historyUrl != null && params['url'] == transition.historyUrl) {
      transition.settled.complete(from.loaderId);
    } else if (method == 'Page.lifecycleEvent' && params['name'] == 'load' &&
        params['frameId'] == from.frameId) {
      final loader = params['loaderId'];
      if (loader is String && loader.isNotEmpty && loader != from.loaderId) {
        transition.settled.complete(loader);
      }
    } else if (method == 'Page.frameNavigated' &&
        transition.historyUrl != null && params['type'] == 'BackForwardCacheRestore') {
      final frame = params['frame'];
      final loader = frame is Map ? frame['loaderId'] : null;
      if (frame is Map && frame['id'] == from.frameId && loader is String &&
          loader.isNotEmpty && loader != from.loaderId) {
        transition.settled.complete(loader);
      }
    }
  }

  void onDisconnect() {
    final settled = _transition?.settled;
    if (settled != null && !settled.isCompleted) settled.complete(null);
  }
}

class _PageTransition {
  _PageTransition(this.from, this.historyUrl);

  final CdpPageDocument from;
  final String? historyUrl;
  final settled = Completer<String?>();
}
