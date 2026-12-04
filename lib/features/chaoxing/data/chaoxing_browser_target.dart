import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';

/// Whether [value] is a secure page on the Chaoxing site.
///
/// The authenticated learning-space browser may follow links between Chaoxing
/// products, but must not navigate its browser session to unrelated sites.
bool isAllowedChaoxingBrowserTarget(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443) {
    return false;
  }

  final host = uri.host.toLowerCase();
  return host == 'chaoxing.com' || host.endsWith('.chaoxing.com');
}
bool isChaoxingBrowserAuthTarget(String value) {
  final host = Uri.tryParse(value)?.host.toLowerCase();
  return host == ChaoxingEndpoints.passportHost ||
      host == ChaoxingEndpoints.gatewayHost;
}
