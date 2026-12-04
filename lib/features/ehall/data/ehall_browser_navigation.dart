import 'package:smarter_jxufe/core/web/cdp_page_navigation.dart';

/// Retains the portal's landing policy on top of shared CDP navigation.
class EhallBrowserNavigation {
  EhallBrowserNavigation({required bool Function(String) isAllowedTarget})
    : _isAllowedTarget = isAllowedTarget;

  final bool Function(String) _isAllowedTarget;
  final _navigation = CdpPageNavigation();

  void onLifecycleEvent(Map<Object?, Object?> params) =>
      _navigation.onLifecycleEvent(params);

  void onDisconnect() => _navigation.onDisconnect();

  Future<String> run(
    String url,
    Future<Map<String, Object?>> Function(String, Map<String, Object?>) send,
  ) async {
    final landing = await _navigation.run(url, send);
    final uri = requirePortalDocument(landing);
    // Redirect parameters or fragments may contain session or service tickets.
    return uri.origin + uri.path;
  }

  Uri requirePortalDocument(String landing) {
    if (!_isAllowedTarget(landing)) {
      throw StateError('页面未落在智慧江财门户。');
    }
    final uri = Uri.parse(landing).normalizePath();
    if (_isAuthCallback(uri)) {
      throw StateError('页面尚未离开门户认证流程。');
    }
    return uri;
  }

  bool isPortalDocument(String url) => _isAllowedTarget(url) &&
      !_isAuthCallback(Uri.parse(url).normalizePath());

  static bool _isAuthCallback(Uri uri) => uri.pathSegments.isNotEmpty &&
      uri.pathSegments.first.toLowerCase() == 'amp-auth-adapter';
}
