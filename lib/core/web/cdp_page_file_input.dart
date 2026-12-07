import 'dart:io';

import 'package:smarter_jxufe/core/web/cdp_page_document.dart';

const _maxUploadFiles = 20;

/// Assigns explicitly selected local files to one unique native file input.
/// The request is tied to the verified main document and never returns paths.
Future<Map<String, Object?>> setCdpPageFileInputFiles({
  required Future<CdpPageDocument> Function() currentDocument,
  required Future<Map<String, Object?>> Function(
    String,
    Map<String, Object?>,
  ) send,
  required String selector,
  required List<String> files,
}) async {
  if (selector.trim().isEmpty || selector.length > 500) {
    throw const FormatException('CSS selector must contain 1..500 characters.');
  }
  if (files.isEmpty || files.length > _maxUploadFiles) {
    throw const FormatException('Specify between 1 and 20 files.');
  }

  final paths = <String>[];
  for (final path in files) {
    if (path.trim().isEmpty || path.length > 4096) {
      throw const FormatException('Invalid file path.');
    }
    final file = File(path);
    if (!await file.exists() || await FileSystemEntity.type(path) != FileSystemEntityType.file) {
      throw const FormatException('A selected path is not a readable file.');
    }
    RandomAccessFile? handle;
    try {
      handle = await file.open(mode: FileMode.read);
    } on FileSystemException {
      throw const FormatException('A selected path is not a readable file.');
    } finally {
      await handle?.close();
    }
    paths.add(file.absolute.path);
  }

  final before = await currentDocument();
  final root = await send('DOM.getDocument', {'depth': 0, 'pierce': false});
  final rootNode = root['root'];
  final rootId = rootNode is Map ? rootNode['nodeId'] : null;
  if (rootId is! int || rootId <= 0) throw StateError('Cannot inspect the current page.');
  final query = await send('DOM.querySelectorAll', {
    'nodeId': rootId,
    'selector': selector,
  });
  final nodeIds = query['nodeIds'];
  if (nodeIds is! List || nodeIds.length != 1 || nodeIds.single is! int || nodeIds.single <= 0) {
    throw const FormatException('Selector must match exactly one file input.');
  }
  final nodeId = nodeIds.single as int;
  final described = await send('DOM.describeNode', {'nodeId': nodeId});
  final node = described['node'];
  if (node is! Map || node['nodeName'] != 'INPUT' || node['nodeType'] != 1) {
    throw const FormatException('Selector must match a native file input.');
  }
  final attrs = node['attributes'];
  if (attrs is! List || attrs.any((value) => value is! String)) {
    throw StateError('Cannot verify the selected input.');
  }
  final attributes = <String, String>{};
  for (var i = 0; i + 1 < attrs.length; i += 2) {
    attributes[(attrs[i] as String).toLowerCase()] = attrs[i + 1] as String;
  }
  final type = attributes['type']?.toLowerCase() ?? 'text';
  if (type != 'file' || attributes.containsKey('disabled')) {
    throw const FormatException('The selected input must be an enabled file input.');
  }
  if (paths.length > 1 && !attributes.containsKey('multiple')) {
    throw const FormatException('The selected input does not accept multiple files.');
  }
  if (before != await currentDocument()) {
    throw StateError('Page changed during file selection.');
  }
  await send('Page.setFileInputFiles', {'files': paths, 'nodeId': nodeId});
  if (before != await currentDocument()) throw StateError('Page changed during file selection.');
  return {'ok': true, 'fileCount': paths.length};
}
