/// 「智慧江财」内嵌页的登录态解析（2026-10-08 立 · AGENTS.md §40）。
///
/// 一件事：**把 App 的统一认证 TGC 交给内嵌浏览器**。
///
/// 为什么必须由 App 先做一步：内嵌浏览器的 Cookie 罐与 app 的 `dio` 是两套东西，
/// 浏览器自己不认得这个账号。而 CAS 的 SSO 只看 `ssl.jxufe.edu.cn` 上的 `TGC`
/// Cookie —— 于是「把 TGC 写进浏览器」就等于「已登录」（原理与实测链见
/// `core/network/cas_browser_session.dart`）。
///
/// 第二步（换票）刻意**交给浏览器自己走**，而不在 Dart 里换好票再把回调地址塞给
/// WebView：`service` 上那个 `sessionToken` 是 ehall **每次现生成**的，只有浏览器
/// 从头走那条 302 链才拿得到；Dart 侧硬拼一个 `loginSuccess?ticket=…` 没有 token，
/// 属于没验证过的路径。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/kernel/app_kernel.dart';

/// 「智慧江财」的内嵌请求：**先写 TGC，再开登录入口**。
final ehallWebSessionProvider = FutureProvider<EmbeddedWebRequest>((ref) {
  return AppKernel.instance.prepareEhallWebRequest(
    account: ref.watch(currentAccountProvider),
  );
});
