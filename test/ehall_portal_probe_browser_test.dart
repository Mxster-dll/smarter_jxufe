import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_portal_entries.dart';

void main() {
  final browser = Platform.environment['SJXUFE_TEST_BROWSER'];
  test(
    'portal probe observes visible same-origin menus, not auth or other frames',
    () async {
      final profile = await Directory.systemTemp.createTemp('sjxufe-portal-test-');
      addTearDown(() => profile.delete(recursive: true));
      final portal = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => portal.close(force: true));
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => other.close(force: true));
      other.listen((request) => _html(request, '<button>Cross origin</button>'));
      portal.listen((request) {
        final body = switch (request.uri.path) {
          '/' => '''
<button>Top menu</button>
<button disabled>Inactive menu</button>
<fieldset disabled><button>Inherited native</button></fieldset>
<button aria-expanded="false" aria-controls="private-target">Collapsed menu</button>
<button aria-expanded="unknown">Unspecified menu</button>
<details><summary>Collapsed details</summary><button>Hidden details action</button></details>
<details open><summary>Expanded details</summary></details>
<iframe src="/business"></iframe>
<iframe src="/hidden" hidden></iframe>
<iframe src="/hidden" style="opacity:0"></iframe>
<iframe src="/login"></iframe>
<iframe src="/password"></iframe>
<iframe src="http://127.0.0.1:${other.port}/"></iframe>
<iframe src="/opaque" sandbox></iframe>
<pre id="probe-output"></pre>
<script>
  window.addEventListener('load', () => {
    const value = $ehallPortalEntriesProbe;
    document.getElementById('probe-output').textContent =
      encodeURIComponent(JSON.stringify(value));
  });
</script>''',
          '/business' => '''
<a href="/service?ticket=synthetic-probe-marker">网上办事大厅</a>
<button aria-expanded="true"><span>Business menu</span><span contenteditable>Private draft</span></button>
<div aria-disabled="true"><a href="/service">Unavailable link</a></div>
<iframe src="/nested"></iframe>''',
          '/nested' => '<div role="menuitem" aria-disabled="true">个人中心</div>',
          '/hidden' => '<button>Hidden menu</button>',
          '/login' => '<button>Auth menu</button>',
          '/password' => '<input type="password"><button>Password form</button>',
          '/opaque' => '<button>Opaque menu</button>',
          _ => '',
        };
        _html(request, body);
      });

      final process = await Process.start(browser!, [
        '--headless=new',
        '--disable-background-networking',
        '--no-first-run',
        '--no-default-browser-check',
        '--dump-dom',
        '--timeout=10000',
        '--user-data-dir=${profile.path}',
        'http://127.0.0.1:${portal.port}/',
      ]);
      addTearDown(process.kill);
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.drain<void>();
      expect(await process.exitCode.timeout(const Duration(seconds: 25)), 0);
      await errors;
      final result = RegExp(r'<pre id="probe-output">([^<]+)</pre>')
          .firstMatch(await output);
      expect(result, isNotNull, reason: 'the browser must execute the exact probe');
      final json = Uri.decodeComponent(result!.group(1)!);
      final data = projectEhallPortalEntries(jsonDecode(json));
      expect(data['navigation'], [
        {'label': 'Top menu', 'kind': 'control', 'disabled': false, 'expanded': null},
        {'label': 'Inactive menu', 'kind': 'control', 'disabled': true, 'expanded': null},
        {'label': 'Inherited native', 'kind': 'control', 'disabled': true, 'expanded': null},
        {'label': 'Collapsed menu', 'kind': 'control', 'disabled': false, 'expanded': false},
        {'label': 'Unspecified menu', 'kind': 'control', 'disabled': false, 'expanded': null},
        {'label': 'Collapsed details', 'kind': 'control', 'disabled': false, 'expanded': false},
        {'label': 'Expanded details', 'kind': 'control', 'disabled': false, 'expanded': true},
      ]);
      final frames = data['frames'] as List<Map<String, Object?>>;
      expect(frames.map((frame) => frame['navigation']), [
        [
          {'label': '网上办事大厅', 'kind': 'portal_link', 'disabled': false, 'expanded': null},
          {'label': 'Business menu', 'kind': 'control', 'disabled': false, 'expanded': true},
          {'label': 'Unavailable link', 'kind': 'portal_link', 'disabled': true, 'expanded': null},
        ],
        [{'label': '个人中心', 'kind': 'control', 'disabled': true, 'expanded': null}],
      ]);
      expect(data['framesTruncated'], isFalse);
      expect(json, isNot(contains('synthetic-probe-marker')));
      expect(json, isNot(contains('Private draft')));
      expect(json, isNot(contains('private-target')));
      expect(json, isNot(contains('Hidden details action')));
    },
    skip: browser == null ? 'Set SJXUFE_TEST_BROWSER to a Chromium executable.' : false,
  );
}

void _html(HttpRequest request, String body) {
  request.response.headers.contentType = ContentType.html;
  request.response.write('<!doctype html><meta charset="utf-8">$body');
  request.response.close();
}
