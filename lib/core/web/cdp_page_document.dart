typedef CdpPageDocument = ({String frameId, String loaderId, String url});

/// Reads the root frame only; a child frame cannot establish page identity.
Future<CdpPageDocument?> currentCdpPageDocument(
  Future<Map<String, Object?>> Function(String, Map<String, Object?>) send,
) async {
  final root = await send('Page.getFrameTree', const {});
  final tree = root['frameTree'];
  final frame = tree is Map ? tree['frame'] : null;
  if (frame case {
    'id': final String frameId,
    'loaderId': final String loaderId,
    'url': final String url,
  }) {
    final failed = frame['unreachableUrl'];
    if (frameId.isEmpty || loaderId.isEmpty || url.isEmpty ||
        (failed is String && failed.isNotEmpty)) {
      return null;
    }
    final fragment = frame['urlFragment'];
    return (
      frameId: frameId,
      loaderId: loaderId,
      url: fragment is String && !url.contains('#') ? url + fragment : url,
    );
  }
  return null;
}

/// Discards content when the main document or its URL changed during reading.
Future<T> readFromCdpPageDocument<T>(
  Future<CdpPageDocument> Function() currentDocument,
  Future<T> Function() read,
) async {
  final before = await currentDocument();
  final result = await read();
  if (before != await currentDocument()) {
    throw StateError('读取期间页面发生跳转。');
  }
  return result;
}
