/// 智慧江财供电服务（电费）Dio 的**唯一构造入口**（2026-11-04 · CLI 第一批）。
///
/// 为什么单独成文件：这段配置原先内联在 `electricity_providers.dart` 里，而 CLI
/// 入口（`bin/sjxufe.dart`）不能 import `flutter_riverpod` —— 于是内核会再抄一份，
/// 两份就会漂移（`Referer` 少一位都可能被 403）。现在 provider 与内核都调这里。
///
/// 口径（来自真实抓包，别凭直觉改）：
/// - 服务器按 `Referer` 放行：无 `servicewechat.com` 来源的裸请求会 403；
/// - base = `https://wxcourse.jxufe.cn`（与校历、网费同一个小程序后端）；
/// - 默认 JSON 头：这是 `/api/` 一族接口，不是 HTML 抓取。
library;

import 'package:dio/dio.dart';

import 'package:smarter_jxufe/core/network/device_profile_repository.dart';
import 'package:smarter_jxufe/core/network/dio_factory.dart';

/// 建一个「电费 / 网费」那一族小程序接口用的 Dio。
Dio createWxCourseDio(DeviceProfileRepository deviceProfile) {
  return createAppDio(
    baseUrl: 'https://wxcourse.jxufe.cn',
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    userAgent: deviceProfile.userAgent,
    headers: {
      'Referer':
          'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html',
      'Accept': 'application/json, text/plain, */*',
    },
  );
}
