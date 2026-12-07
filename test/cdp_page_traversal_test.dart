import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/web/cdp_page_traversal.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_navigation.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_session.dart';

void main() {
  const document = (frameId: 'main', loaderId: 'loader', url: _home);
  final navigation = EhallBrowserNavigation(
    isAllowedTarget: EhallBrowserSession.isAllowedTarget,
  );

  group('read-only history state', () {
    const here = {'id': 2, 'url': _home};
    const samePage = {'id': 3, 'url': _home};
    const portalPage = {'id': 4, 'url': 'https://ehall.jxufe.edu.cn/new/other'};
    const auth = {'id': 1, 'url': 'https://ehall.jxufe.edu.cn/amp-auth-adapter/login'};
    const offSite = {'id': 5, 'url': 'https://example.invalid/'};

    for (final (label, index, entries, expected) in const [
      ('no neighbors', 0, [here], (canGoBack: false, canGoForward: false)),
      ('allows neighboring entries, even at the same URL', 1,
        [samePage, here, portalPage], (canGoBack: true, canGoForward: true)),
      ('does not count authentication or off-site entries', 1,
        [auth, here, offSite], (canGoBack: false, canGoForward: false)),
      ('does not skip over a disallowed neighbor', 2, [portalPage, auth, here, samePage],
        (canGoBack: false, canGoForward: true)),
    ]) {
      test(label, () async {
        final calls = <String>[];
        final traversal = CdpPageTraversal(
          currentDocument: () async {
            calls.add('document');
            return document;
          },
          isAllowedTarget: navigation.isPortalDocument,
          send: (method, params) async {
            calls.add(method);
            expect(params, isEmpty);
            return {'currentIndex': index, 'entries': entries};
          },
        );

        expect(await traversal.historyState(), expected);
        expect(calls, ['document', 'Page.getNavigationHistory', 'document']);
      });
    }

    for (final (label, index, entries) in const [
      ('invalid current index', 1, [here]),
      ('malformed neighbor', 0, [here, {'id': 'wrong', 'url': _home}]),
    ]) {
      test('rejects $label', () async {
        final traversal = CdpPageTraversal(
          currentDocument: () async => document,
          isAllowedTarget: navigation.isPortalDocument,
          send: (method, _) async {
            expect(method, 'Page.getNavigationHistory');
            return {'currentIndex': index, 'entries': entries};
          },
        );

        await expectLater(traversal.historyState(), throwsStateError);
      });
    }

    test('discards the snapshot when the main document reloads at the same URL', () async {
      var current = document;
      final traversal = CdpPageTraversal(
        currentDocument: () async => current,
        isAllowedTarget: navigation.isPortalDocument,
        send: (method, _) async {
          expect(method, 'Page.getNavigationHistory');
          current = (frameId: 'main', loaderId: 'new-loader', url: _home);
          return {'currentIndex': 1, 'entries': [portalPage, here]};
        },
      );

      await expectLater(traversal.historyState(), throwsStateError);
    });
  });
}

const _home = 'https://ehall.jxufe.edu.cn/new/index.html';
