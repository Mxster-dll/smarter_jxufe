/// 智慧江财供电服务（电费）Dio 的**唯一构造入口**（2026-11-04 · CLI 第一批）。
///
/// 供内核统一装配；GUI provider 与 CLI 共用内核实例上的数据源。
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
