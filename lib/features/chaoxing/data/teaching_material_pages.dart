/// Validates the complete page sequence extracted from a Chaoxing slide reader.
library;

import 'dart:convert';

class TeachingMaterialPage {
  const TeachingMaterialPage({required this.number, required this.url});

  final int number;
  final Uri url;
}

/// Decodes the JSON object returned by the in-app slide-reader probe.
/// The browser must report the reader's own complete slide count and one URL
/// per slide; a visible-page-only result is deliberately rejected.
List<TeachingMaterialPage> parseTeachingMaterialProbe(Object? value) {
  Object? decoded = value;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on FormatException {
      throw const FormatException('课件阅读器信息无法识别，已取消导出');
    }
  }
  if (decoded is! Map) {
    throw const FormatException('没有找到已完整加载的课件阅读器，已取消导出');
  }
  final count = decoded['pageCount'];
  if (count is! int) throw const FormatException('课件页数无法确认，已取消导出');
  return parseTeachingMaterialPages(decoded['pages'], expectedPageCount: count);
}

/// Parse the reader's page count and numbered image URLs.
///
/// The reader probe must return exactly one entry per advertised page. This
/// parser intentionally rejects partial, duplicate, reordered, or off-domain
/// results so callers never produce a deceptively incomplete PDF.
List<TeachingMaterialPage> parseTeachingMaterialPages(
  Object? value, {
  required int expectedPageCount,
}) {
  if (expectedPageCount <= 0 || expectedPageCount > 1000) {
    throw const FormatException('课件页数无效');
  }
  if (value is! List || value.length != expectedPageCount) {
    throw const FormatException('课件页没有完整读取，已取消导出');
  }

  final byNumber = <int, Uri>{};
  final seenUrls = <String>{};
  for (final entry in value) {
    if (entry is! Map) throw const FormatException('课件页信息无法识别');
    final number = entry['number'];
    final rawUrl = entry['url'];
    if (number is! int || rawUrl is! String ||
        number < 1 || number > expectedPageCount || byNumber.containsKey(number)) {
      throw const FormatException('课件页序不完整，已取消导出');
    }
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
        !_trustedHost(uri.host) || uri.path.isEmpty ||
        uri.path.toLowerCase().endsWith('.html')) {
      throw const FormatException('课件图片地址不受信任，已取消导出');
    }
    if (!seenUrls.add(uri.toString())) {
      throw const FormatException('课件页图片重复，已取消导出');
    }
    byNumber[number] = uri;
  }

  if (byNumber.length != expectedPageCount) {
    throw const FormatException('课件页序不完整，已取消导出');
  }
  return List<TeachingMaterialPage>.unmodifiable([
    for (var number = 1; number <= expectedPageCount; number++)
      if (byNumber[number] case final uri?)
        TeachingMaterialPage(number: number, url: uri)
      else
        throw const FormatException('课件页序不完整，已取消导出'),
  ]);
}

bool _trustedHost(String host) {
  final normalized = host.toLowerCase();
  return normalized == 'chaoxing.com' ||
      normalized.endsWith('.chaoxing.com');
}
