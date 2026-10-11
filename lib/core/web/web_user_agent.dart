/// 内嵌网页「浏览器标识」（User-Agent）的**唯一出处**（2026-10-11 立 · AGENTS.md §40）。
///
/// **为什么需要它**：学校那套页面（ehall 门户 + 统一身份认证 CAS）**按 UA 分版**。
/// 证据就在本仓的解包存档里：同一台 CAS 服务端按 UA 下发两份登录页 ——
/// `reverse_engineering/login.html` 的 `globalConfig.isMobile = false`（电脑版）与
/// `reverse_engineering/phone_login.html` 的 `isMobile = true`（手机版），两份文件里的
/// `navigator.userAgent.match(/(phone|pad|pod|iPhone|iPod|ios|iPad|Android|Mobile|…)/i)`
/// 还是一模一样的。也就是说：**内嵌页报什么 UA，用户就拿到哪一版页面**。
///
/// **为什么不靠平台默认串**：Android WebView / iOS WKWebView 的默认 UA **不保证**带移动端
/// 标识 —— 大屏设备（平板、折叠屏展开、iPadOS 13+ 的「请求桌面网站」默认开）上默认就退成
/// 桌面形态。把这件事交给设备判断，就会出现「同一份代码，换台手机就变电脑版」。
/// 所以移动端这里**显式写死**两条 UA。
///
/// ⚠ **桌面平台不在这一套里**（[mobileWebUserAgentFor] 对它们返回 null）：Windows 要的
/// 就是桌面身份，硬塞一条手机 UA 只会让门户把手机版布局下发到桌面窗口里。
library;

/// Android 手机（Chrome / 系统 WebView）的 UA。
///
/// 刻意**不带 `; wv` 与 `Version/4.0`** 这两段「应用内浏览器」的自白：这里要的就是
/// 「一台普通手机浏览器」，越少可被嗅探的特征越好。
/// 版本号取与 `DeviceProfileRepository` 那条桌面 UA 相近的一代（Chrome 150），
/// 免得同一个 App 的两张面孔看起来差好几个大版本。
const String kAndroidMobileWebUserAgent =
    'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/150.0.0.0 Mobile Safari/537.36';

/// iPhone（Safari）的 UA。
///
/// ⚠ iOS 上**只改 UA 还不够**：iPadOS 13+ 的 WKWebView 默认按桌面要页面
/// （UA 都可能报成 macOS），还得把 `preferredContentMode` 设成 MOBILE ——
/// 那一手在 `in_app_web_screen.dart` 里（与这条常量同进同出）。
const String kIosMobileWebUserAgent =
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
    'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 '
    'Safari/604.1';

/// 本平台该报的移动端 UA；**桌面平台 / 不认识的平台一律 null**。
///
/// `null` 的语义是「交回平台默认」：Windows 上那是 WebView2 的桌面 Edge UA
/// （内嵌页 `userAgent: … ?? ''` 里空串就是这个意思）。
///
/// 入参是 `TargetPlatform.name`（小写），大小写不敏感以便测试直接喂字面量。
String? mobileWebUserAgentFor(String platformName) =>
    switch (platformName.toLowerCase()) {
      'android' => kAndroidMobileWebUserAgent,
      'ios' => kIosMobileWebUserAgent,
      _ => null,
    };
