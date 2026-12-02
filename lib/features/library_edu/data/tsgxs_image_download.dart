import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:image/image.dart' as image;
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';

/// Static uploads do not need the session or the progress-recording page.
Future<({Uint8List bytes, String mimeType})> downloadTsgxsImage(
  Dio dio,
  String source,
) async {
  final uri = tsgxsImageUriFromSource(source);
  if (uri == null) throw ArgumentError('不是入馆教育公开图片地址');

  const maxBytes = 16 * 1024 * 1024;
  final response = await dio.getUri<ResponseBody>(uri, options: Options(
    followRedirects: false,
    responseType: ResponseType.stream,
  ));
  final body = response.data;
  if (body == null) throw const TsgxsApiException('入馆教育没有返回图片。');
  final length = int.tryParse(response.headers.value(Headers.contentLengthHeader) ?? '');
  if (response.statusCode != 200 || (length != null && length > maxBytes)) {
    await body.stream.listen(null).cancel();
    if (response.statusCode != 200) {
      throw const TsgxsApiException('入馆教育未返回图片（不跟随跳转）。');
    }
    throw const TsgxsApiException('入馆教育图片超过 16 MiB，已停止下载。');
  }

  final bytes = BytesBuilder(copy: false);
  await for (final chunk in body.stream) {
    if (chunk.length > maxBytes - bytes.length) {
      throw const TsgxsApiException('入馆教育图片超过 16 MiB，已停止下载。');
    }
    bytes.add(chunk);
  }
  final data = bytes.takeBytes();
  final mimeType = switch (image.findFormatForData(data).name) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'bmp' => 'image/bmp',
    _ => throw const TsgxsApiException('入馆教育未返回可识别的位图。'),
  };
  return (bytes: data, mimeType: mimeType);
}
