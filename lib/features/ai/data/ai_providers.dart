/// AI 模块的网络依赖（唯一 Dio 出口）。
///
/// ⚠ **独立性是刻意的**：AI 端点（DeepSeek / 通义 / 本地 Ollama…）与教务系统
/// 毫无关系，绝不能复用 `currentImsDioProvider` —— 那个 Dio 挂着
/// `CookieManager` 与教务会话拦截器，复用它等于把学校账号的 cookie 发给第三方。
/// 这里用**裸 Dio**：无 cookie、无拦截器、无 baseUrl。
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_client.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 裸 Dio（无 cookie / 无拦截器）。
final aiDioProvider = Provider<Dio>((ref) {
  return AppKernel.instance.aiDio;
});

/// OpenAI 兼容客户端。
final aiClientProvider = Provider<AiClient>(
  (ref) => AppKernel.instance.aiClientFor(ref.watch(aiDioProvider)),
);
