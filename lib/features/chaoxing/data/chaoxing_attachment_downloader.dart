import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:image/image.dart' as image;
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_http_client.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';

/// Applies host allow-listing, the current Chaoxing cookie jar and request pacing
/// to file downloads. Redirects are followed manually so every target is checked
/// before cookies can be sent.
class ChaoxingAttachmentDownloader {
  ChaoxingAttachmentDownloader(this._http);

  static const maxFileBytes = 50 * 1024 * 1024;
  static final _trustedDomains = ['chaoxing.com'];
  static const _trustedExactHosts = ['d0.cldisk.com'];
  final ChaoxingHttpClient _http;

  Future<ChaoxingAttachmentFile> download({
    required ChaoxingSession session,
    required String url,
    required String fileName,
    required String referer,
    bool allowTrustedChaoxingCookie = false,
    bool rasterImageOnly = false,
  }) async {
    Uri validate(String value) {
      final uri = _trustedUri(value);
      if (rasterImageOnly && !isTrustedImageUri(uri)) {
        throw ChaoxingPageException('图片地址不安全或不是学习通受信任域名');
      }
      return uri;
    }

    var uri = validate(url);
    final refererUri = Uri.tryParse(referer);
    final refererHost = refererUri?.host;
    bool sendSession(Uri target) => target.host == refererHost ||
        (allowTrustedChaoxingCookie &&
            refererHost != null &&
            target.host.endsWith('.chaoxing.com') &&
            refererHost.endsWith('.chaoxing.com'));
    Response<dynamic>? response;
    for (var hop = 0; hop <= ChaoxingHttpClient.maxRedirectHops; hop++) {
      response = await _http.get(
        uri.toString(),
        jar: sendSession(uri) ? session.jar : null,
        // Referer is independent of cookie scope: file/CDN hosts may require the
        // originating work page even though Chaoxing cookies must not be sent.
        referer: uri == Uri.parse(url) ? referer : null,
        followRedirects: false,
        throttle: true,
        responseType: ResponseType.stream,
      );
      final status = response.statusCode ?? 0;
      if (ChaoxingHttpClient.isLoginRedirect(response)) {
        throw ChaoxingSessionExpiredException('学习通会话已失效，附件暂不可读');
      }
      final location = response.headers.value('location');
      if (status >= 300 && status < 400 && location != null && location.isNotEmpty) {
        if (hop == ChaoxingHttpClient.maxRedirectHops) {
          throw ChaoxingPageException('附件下载跳转次数过多，已停止');
        }
        uri = validate(uri.resolve(location).toString());
        continue;
      }
      break;
    }

    var result = response;
    if (result == null) throw ChaoxingPageException('附件下载没有响应');
    var bytes = Uint8List.fromList(await _readLimited(result.data));
    var body = utf8.decode(bytes, allowMalformed: true);
    final landingTarget = rasterImageOnly ? null :
        _cloudDiskLandingTarget(body, result.requestOptions.uri);
    if (landingTarget != null) {
      var target = landingTarget;
      Response<dynamic>? cloudResponse;
      for (var hop = 0; hop <= ChaoxingHttpClient.maxRedirectHops; hop++) {
        cloudResponse = await _http.get(
          target.toString(),
          // The cloud-disk host is intentionally outside the Chaoxing cookie
          // scope. Keep the work-page Referer without forwarding any cookies.
          referer: referer,
          followRedirects: false,
          throttle: true,
          responseType: ResponseType.stream,
        );
        final status = cloudResponse.statusCode ?? 0;
        final location = cloudResponse.headers.value('location');
        if (status >= 300 && status < 400 && location != null && location.isNotEmpty) {
          if (hop == ChaoxingHttpClient.maxRedirectHops) {
            throw ChaoxingPageException('附件下载跳转次数过多，已停止');
          }
          target = _trustedUri(target.resolve(location).toString());
          continue;
        }
        break;
      }
      result = cloudResponse;
      if (result == null) throw ChaoxingPageException('附件下载没有响应');
      bytes = Uint8List.fromList(await _readLimited(result.data));
      body = utf8.decode(bytes, allowMalformed: true);
    }
    ChaoxingHttpClient.ensureUsable(result, body);
    if ((result.statusCode ?? 0) < 200 || (result.statusCode ?? 0) >= 300) {
      throw ChaoxingPageException('附件下载失败（HTTP ${result.statusCode ?? 0}）');
    }
    if (ChaoxingHttpClient.looksLikeLoginPage(body)) {
      throw ChaoxingSessionExpiredException('学习通会话已失效，附件暂不可读');
    }
    if (bytes.isEmpty) throw ChaoxingPageException('附件内容为空');
    if (bytes.length > maxFileBytes) throw ChaoxingPageException('附件超过50 MB限制，已停止下载');

    if (rasterImageOnly) {
      final (extension, mime) = switch (image.findFormatForData(bytes).name) {
        'png' => ('png', 'image/png'),
        'jpg' || 'jpeg' => ('jpg', 'image/jpeg'),
        'gif' => ('gif', 'image/gif'),
        'webp' => ('webp', 'image/webp'),
        'bmp' => ('bmp', 'image/bmp'),
        _ => throw ChaoxingPageException('学习通没有返回可识别的通知图片'),
      };
      return ChaoxingAttachmentFile(
        fileName: _safeFileName('$fileName.$extension'), mimeType: mime, bytes: bytes,
      );
    }

    final headerType = result.headers.value('content-type')?.split(';').first.trim();
    final mime = headerType == null || headerType.isEmpty || headerType == 'application/octet-stream'
        ? _mimeFromName(fileName)
        : headerType;
    final disposition = result.headers.value('content-disposition') ?? '';
    final serverName = _fileNameFromDisposition(disposition);
    final safeName = _safeFileName(serverName.isEmpty ? fileName : serverName);
    if (_looksLikeHtmlPage(
      contentType: headerType,
      fileName: safeName,
      body: body,
    )) {
      throw ChaoxingPageException('附件下载返回了网页而不是文件，请检查学习通登录状态或稍后重试');
    }
    return ChaoxingAttachmentFile(
      fileName: safeName,
      mimeType: mime,
      bytes: bytes,
    );
  }

  static Future<List<int>> _readLimited(Object? body) async {
    if (body is Uint8List) {
      if (body.length > maxFileBytes) {
        throw ChaoxingPageException('附件超过50 MB限制，已停止下载');
      }
      return body;
    }
    if (body is List<int>) {
      if (body.length > maxFileBytes) {
        throw ChaoxingPageException('附件超过50 MB限制，已停止下载');
      }
      return body;
    }
    if (body is ResponseBody) return _readLimited(body.stream);
    if (body is Stream<List<int>>) {
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in body) {
        total += chunk.length;
        if (total > maxFileBytes) {
          throw ChaoxingPageException('附件超过50 MB限制，已停止下载');
        }
        builder.add(chunk);
      }
      return builder.takeBytes();
    }
    return const <int>[];
  }

  static Uri _trustedUri(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
        uri.host.isEmpty || !_isTrustedHost(uri.host)) {
      throw ChaoxingPageException('附件地址不安全或不是学习通受信任域名');
    }
    return uri;
  }

  static bool _isTrustedHost(String host) =>
      _trustedExactHosts.contains(host) ||
      _trustedDomains.any((domain) => host == domain || host.endsWith('.$domain'));

  static bool isTrustedImageUri(Uri uri) => uri.scheme == 'https' && uri.port == 443 &&
      !uri.authority.contains('@') && _isTrustedHost(uri.host) && uri.path.isNotEmpty;

  /// Some work attachments first return a single-link cloud-disk landing page.
  /// Follow only the exact trusted CDN host and an explicit download/file path.
  static Uri? _cloudDiskLandingTarget(String body, Uri baseUri) {
    if (body.isEmpty) return null;
    final links = RegExp(
      r'<a\b[^>]*\bhref\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\s>]+))',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(body).toList(growable: false);
    if (links.length != 1) return null;
    final match = links.single;
    final href = (match.group(1) ?? match.group(2) ?? match.group(3) ?? '').trim();
    final parsed = Uri.tryParse(href);
    if (parsed == null) return null;
    final target = baseUri.resolveUri(parsed);
    if (target.scheme != 'https' ||
        target.host != 'd0.cldisk.com' ||
        !RegExp(r'download|file', caseSensitive: false).hasMatch(target.path)) {
      return null;
    }
    return target;
  }

  static String _fileNameFromDisposition(String value) {
    final encoded = RegExp(r"filename\*\s*=\s*UTF-8''([^;]+)", caseSensitive: false)
        .firstMatch(value)?.group(1);
    if (encoded != null) {
      try { return Uri.decodeComponent(encoded.replaceAll('"', '').trim()); } catch (_) {}
    }
    return RegExp(r'filename\s*=\s*"?([^";]+)', caseSensitive: false)
            .firstMatch(value)?.group(1)?.trim() ?? '';
  }

  static String _safeFileName(String input) {
    var name = input.trim().replaceAll('\\', '/').split('/').last;
    name = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').trim();
    if (name.isEmpty || name == '.' || name == '..') return '学习通附件';
    if (name.length > 120) name = name.substring(0, 120);
    return name;
  }

  static bool _looksLikeHtmlPage({
    required String? contentType,
    required String fileName,
    required String body,
  }) {
    final extension = fileName.toLowerCase().split('.').last;
    const textExtensions = {
      'txt', 'md', 'markdown', 'html', 'htm', 'xhtml', 'xml', 'json', 'csv',
    };
    if (textExtensions.contains(extension)) return false;

    final type = contentType?.trim().toLowerCase();
    final declaresHtml = type == 'text/html' || type == 'application/xhtml+xml';
    final prefix = body.trimLeft().toLowerCase();
    final startsAsHtml = prefix.startsWith('<!doctype html') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<head') ||
        prefix.startsWith('<body');
    return declaresHtml || startsAsHtml;
  }

  static String _mimeFromName(String name) {
    final ext = name.toLowerCase().split('.').last;
    return switch (ext) {
      'pdf' => 'application/pdf',
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'bmp' => 'image/bmp',
      'txt' => 'text/plain',
      'doc' => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'ppt' => 'application/vnd.ms-powerpoint',
      'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'xls' => 'application/vnd.ms-excel',
      'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'zip' => 'application/zip',
      _ => 'application/octet-stream',
    };
  }
}
