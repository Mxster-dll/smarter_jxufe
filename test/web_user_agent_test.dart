import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/core/web/web_user_agent.dart';

/// 内嵌网页「浏览器标识」（User-Agent）守卫（2026-10-11 立 · §40.9）。
///
/// 用户原话：「我希望目前现有的内嵌『智慧江财』网页功能，在移动端，这个内嵌网页的
/// 浏览器标识要是移动端」。
///
/// 三层：
/// 1. **两条移动端 UA 必须一眼就是手机**，且必须命中**学校 CAS 自己的移动端判据**
///    （正则原文抄自解包存档 `reverse_engineering/login.html` / `phone_login.html`
///    —— 命中了才拿得到手机版登录页，见 `web_user_agent.dart` 文件头）；
/// 2. **桌面平台恒 null** = 交回平台默认（Windows 的桌面身份一个字节都不动）；
/// 3. **接线**：内嵌页真的把这一位接进了 `InAppWebViewSettings`、智慧江财的请求真的
///    声明了它，且**全仓只有一处**写移动端 UA（唯一出处，免得两份漂）。
void main() {
  /// 学校 CAS 登录页里那段判据（`login.html` / `phone_login.html` 逐字相同，原样是
  /// `navigator.userAgent.match(/(phone|pad|pod|…|Windows Phone)/i)`）。
  ///
  /// 命中它 → 服务端那份 `globalConfig.isMobile` 才是 `true`（手机版登录页）。
  final casMobilePattern = RegExp(
    r'(phone|pad|pod|iPhone|iPod|ios|iPad|Android|Mobile|BlackBerry|IEMobile|'
    r'MQQBrowser|JUC|Fennec|wOSBrowser|BrowserNG|WebOS|Symbian|Windows Phone)',
    caseSensitive: false,
  );

  group('移动端 UA 取值（mobileWebUserAgentFor）', () {
    test('android → 手机 UA：带 Android / Mobile，且不带任何桌面标识', () {
      final ua = mobileWebUserAgentFor('android');
      expect(ua, kAndroidMobileWebUserAgent);
      expect(ua, contains('Android'));
      expect(ua, contains('Mobile'));
      expect(ua, isNot(contains('Windows NT')));
      expect(
        casMobilePattern.hasMatch(ua!),
        isTrue,
        reason: '命中不了学校 CAS 的移动端判据，用户拿到的还是电脑版登录页',
      );
    });

    test('ios → iPhone UA：带 iPhone / Mobile，且没退成电脑形态', () {
      final ua = mobileWebUserAgentFor('ios');
      expect(ua, kIosMobileWebUserAgent);
      expect(ua, contains('iPhone'));
      expect(ua, contains('Mobile'));
      expect(
        ua,
        isNot(contains('Macintosh')),
        reason: 'iPadOS 13+ 的默认 UA 会退成电脑形态 —— 我们这条是写死的，不许跟着退',
      );
      expect(casMobilePattern.hasMatch(ua!), isTrue);
    });

    test('平台名大小写不敏感（`TargetPlatform.name` 是小写，测试常喂字面量）', () {
      expect(mobileWebUserAgentFor('Android'), kAndroidMobileWebUserAgent);
      expect(mobileWebUserAgentFor('ANDROID'), kAndroidMobileWebUserAgent);
      expect(mobileWebUserAgentFor('iOS'), kIosMobileWebUserAgent);
    });

    test('★ 桌面平台一律 null —— 交回平台默认，桌面身份一个字节都不动', () {
      for (final platform in const ['windows', 'macos', 'linux', 'fuchsia']) {
        expect(
          mobileWebUserAgentFor(platform),
          isNull,
          reason: '$platform 要的就是桌面身份；塞手机 UA 只会把手机版布局拖进桌面窗口',
        );
      }
      expect(mobileWebUserAgentFor(''), isNull);
    });

    test('两条 UA 是两条（别拿一条顶两个平台）', () {
      expect(kAndroidMobileWebUserAgent, isNot(kIosMobileWebUserAgent));
    });

    test('两条 UA 都是「一台普通手机浏览器」，不自曝应用内 WebView', () {
      for (final ua in const [
        kAndroidMobileWebUserAgent,
        kIosMobileWebUserAgent,
      ]) {
        expect(
          ua,
          isNot(contains('; wv')),
          reason: '`; wv` / `Version/4.0` 是应用内浏览器的自白（口径见常量注释），刻意不带',
        );
        expect(ua, isNot(contains('Version/4.0')));
      }
    });
  });

  group('请求口径（EmbeddedWebRequest.mobileBrowser）', () {
    test('默认 false —— 不声明就不动浏览器标识（与加这一位之前逐字一致）', () {
      const request = EmbeddedWebRequest(
        title: 'x',
        url: 'https://example.com/',
      );
      expect(request.mobileBrowser, isFalse);
      expect(request.toString(), isNot(contains('+mobileBrowser')));
    });

    test('声明了就带在 toString 上（且仍然不带 Cookie 值）', () {
      const request = EmbeddedWebRequest(
        title: 'x',
        url: 'https://example.com/',
        cookies: [WebSessionCookie(name: 'TGC', value: 'secret-1', domain: 'h')],
        mobileBrowser: true,
      );
      expect(request.mobileBrowser, isTrue);
      expect(request.toString(), contains('+mobileBrowser'));
      expect(request.toString(), isNot(contains('secret-1')));
    });
  });

  group('源码接线守卫', () {
    final screen = File(
      'lib/core/web/in_app_web_screen.dart',
    ).readAsStringSync();

    test('内嵌页把 UA 接进 initialSettings，且桌面走平台默认（空串）', () {
      expect(screen.contains('userAgent:'), isTrue);
      expect(screen.contains('_browserIdentity'), isTrue);
      expect(
        screen.contains('mobileWebUserAgentFor(defaultTargetPlatform.name)'),
        isTrue,
        reason: 'UA 只能来自 `web_user_agent.dart` 的唯一出处，别在页面里现拼字符串',
      );
      expect(
        screen.contains("_browserIdentity ?? ''"),
        isTrue,
        reason: '空串 = 交给平台默认；桌面（Windows）就是靠它保住 WebView2 的桌面身份',
      );
    });

    test('★ 这一位只在请求声明时才生效（桌面平台上 mobileBrowser 是 no-op）', () {
      expect(
        screen.contains('widget.request.mobileBrowser'),
        isTrue,
        reason: '必须由请求声明驱动 —— 无条件套手机 UA 会把桌面也一起改了',
      );
    });

    test('iOS 侧同时要了手机版内容（只改 UA 不够：iPadOS 13+ 默认按桌面要页面）', () {
      expect(screen.contains('preferredContentMode:'), isTrue);
      expect(screen.contains('UserPreferredContentMode.MOBILE'), isTrue);
      expect(
        screen.contains('UserPreferredContentMode.RECOMMENDED'),
        isTrue,
        reason: '没声明移动端的请求要维持平台推荐值（= 改造前的行为）',
      );
    });

    test('智慧江财的请求声明了「按移动端浏览器标识」', () {
      final provider = File(
        'lib/features/ehall/data/providers/ehall_session_provider.dart',
      ).readAsStringSync();
      expect(
        provider.contains('mobileBrowser: true'),
        isTrue,
        reason: '门户与统一认证按 UA 分版：手机上不报手机身份，用户就会拿到电脑版页面',
      );
    });

    test('★ 全仓只有一处写移动端 UA（唯一出处，两份必漂）', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll(r'\', '/');
        if (normalized.endsWith('core/web/web_user_agent.dart')) continue;
        // 判据取移动端 UA 的收尾（`Mobile Safari/…`）：比匹配 `Mozilla/5.0`
        // 精确 —— 后者在 dio 那批**桌面 UA** 里到处都是（它们是另一件事）。
        if (entity.readAsStringSync().contains('Mobile Safari')) {
          offenders.add(normalized);
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '移动端 UA 的唯一出处 = `lib/core/web/web_user_agent.dart`；'
            '要写第二条请先收进那个文件（含注释里的旧串 —— 留着就是第二份口径）',
      );
    });
  });
}
