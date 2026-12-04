import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_target.dart';

void main() {
  group('isAllowedChaoxingBrowserTarget', () {
    test('allows HTTPS pages on the Chaoxing site and its subdomains', () {
      expect(
        isAllowedChaoxingBrowserTarget('https://i.chaoxing.com/base'),
        isTrue,
      );
      expect(
        isAllowedChaoxingBrowserTarget(
          'https://mooc1.chaoxing.com/mycourse/studentcourse',
        ),
        isTrue,
      );
      expect(isAllowedChaoxingBrowserTarget('https://chaoxing.com/'), isTrue);
    });

    test('rejects non-HTTPS, lookalike hosts and URLs with credentials', () {
      expect(isAllowedChaoxingBrowserTarget('http://i.chaoxing.com/'), isFalse);
      expect(
        isAllowedChaoxingBrowserTarget('https://i.chaoxing.com.evil.test/'),
        isFalse,
      );
      expect(
        isAllowedChaoxingBrowserTarget('https://evilchaoxing.com/'),
        isFalse,
      );
      expect(
        isAllowedChaoxingBrowserTarget('https://user@i.chaoxing.com/private'),
        isFalse,
      );
      expect(
        isAllowedChaoxingBrowserTarget(
          'javascript:location.href="https://i.chaoxing.com"',
        ),
        isFalse,
      );
    });

    test('rejects non-default ports', () {
      expect(
        isAllowedChaoxingBrowserTarget('https://i.chaoxing.com:8443/'),
        isFalse,
      );
    });
  });
}
