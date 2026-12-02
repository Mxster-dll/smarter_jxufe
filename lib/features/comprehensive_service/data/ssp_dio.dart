import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/network/dio_factory.dart';

/// Foreground and background SSP requests share transport settings. The
/// repository supplies the account-specific cookie for each request.
Dio createSspDio({required String userAgent}) => createAppDio(
  baseUrl: 'http://ssp.jxufe.edu.cn',
  connectTimeout: const Duration(seconds: 15),
  receiveTimeout: const Duration(seconds: 30),
  followRedirects: false,
  userAgent: userAgent,
  headers: {
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,'
        'image/avif,image/webp,image/apng,*/*;q=0.8,'
        'application/signed-exchange;v=b3;q=0.7',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8,en-GB;q=0.7,en-US;q=0.6',
  },
);
