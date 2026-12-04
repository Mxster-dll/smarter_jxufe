import 'package:smarter_jxufe/core/web/cdp_page_document.dart';

/// Runs a fixed read-only probe in an isolated JavaScript world on the
/// verified portal document, and rejects results if the page changes.
Future<Object?> readEhallPageProbe({
  required Future<CdpPageDocument> Function() currentDocument,
  required Future<Map<String, Object?>> Function(
    String,
    Map<String, Object?>,
  )
  send,
  required String expression,
}) async {
  final before = await currentDocument();
  final world = await send('Page.createIsolatedWorld', {
    'frameId': before.frameId,
    'worldName': 'sjxufe-portal-inspection',
  });
  final context = world['executionContextId'];
  if (context is! int || context <= 0) {
    throw StateError('无法建立门户只读检查环境。');
  }
  if (before != await currentDocument()) {
    throw StateError('读取期间页面发生跳转。');
  }
  final response = await send('Runtime.evaluate', {
    'expression': expression,
    'contextId': context,
    'returnByValue': true,
    'userGesture': false,
    'timeout': 3000,
  });
  if (before != await currentDocument()) {
    throw StateError('读取期间页面发生跳转。');
  }
  final result = response['result'];
  if (response['exceptionDetails'] != null || result is! Map) {
    throw StateError('门户只读检查失败。');
  }
  return result['value'];
}
