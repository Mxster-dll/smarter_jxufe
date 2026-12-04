/// Avoids native reload when the current document could replay a submission.
class CdpGetReload {
  CdpGetReload({required bool Function(String) isAllowedTarget})
    : _isAllowedTarget = isAllowedTarget;

  final bool Function(String) _isAllowedTarget;
  final _lastRequests = <String, ({String frameId, String method})>{};

  void onRequest(Map<Object?, Object?> params) {
    if (params['type'] != 'Document' ||
        params['loaderId'] is! String ||
        params['frameId'] is! String) {
      return;
    }
    final loaderId = params['loaderId'] as String;
    final frameId = params['frameId'] as String;
    final request = params['request'];
    final method = request is Map ? request['method'] : null;
    // Redirects reuse the loader ID; the final request determines replay risk.
    _lastRequests.remove(loaderId);
    if (method is! String || loaderId.isEmpty) return;
    _lastRequests[loaderId] = (frameId: frameId, method: method);
    if (_lastRequests.length > 64) _lastRequests.remove(_lastRequests.keys.first);
  }

  Future<bool> run(
    Future<Map<String, Object?>> Function(String, Map<String, Object?>) send, {
    String? expectedLoaderId,
  }) async {
    final root = await send('Page.getFrameTree', const {});
    final tree = root['frameTree'];
    final frame = tree is Map ? tree['frame'] : null;
    if (frame is! Map) return false;
    final url = frame['url'];
    final loaderId = frame['loaderId'];
    if (url is! String || !_isAllowedTarget(url) || loaderId is! String ||
        (expectedLoaderId != null && loaderId != expectedLoaderId)) {
      return false;
    }
    if (frame['unreachableUrl'] case final String failedUrl
        when failedUrl.isNotEmpty) {
      return false;
    }
    final request = _lastRequests[loaderId];
    if (request == null ||
        request.frameId != frame['id'] ||
        request.method != 'GET') {
      return false;
    }
    // Chromium rejects a reload if a different document committed meanwhile.
    await send('Page.reload', {'loaderId': loaderId});
    return true;
  }
}
