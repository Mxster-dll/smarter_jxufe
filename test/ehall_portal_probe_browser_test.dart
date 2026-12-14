import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/web/cdp_page_snapshot.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_portal_entries.dart';

void main() {
  final browser = Platform.environment['SJXUFE_TEST_BROWSER'];
  test(
    'portal probe and page snapshot observe visible same-origin controls',
    () async {
      final profile = await Directory.systemTemp.createTemp('sjxufe-portal-test-');
      addTearDown(() => profile.delete(recursive: true));
      final portal = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => portal.close(force: true));
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => other.close(force: true));
      final url = 'http://127.0.0.1:${portal.port}/';
      final snapshotExpression = Completer<String>();
      final snapshotResult = Completer<Map<String, Object?>>();
      final snapshot = readCdpPageSnapshot(
        currentDocument: () async => (frameId: 'root', loaderId: 'test', url: url),
        send: (method, params) async {
          if (method == 'Page.createIsolatedWorld') return {'executionContextId': 1};
          expect(method, 'Runtime.evaluate');
          snapshotExpression.complete(params['expression'] as String);
          return snapshotResult.future;
        },
      );
      final snapshotProbe = await snapshotExpression.future;
      other.listen((request) => _html(request, '<button>Cross origin</button>'));
      portal.listen((request) {
        final body = switch (request.uri.path) {
          '/' => '''
<button>Top menu</button>
<button title="Icon menu"></button>
<label for="campus">Campus <span hidden>Ignored</span></label>
<select id="campus" required>
  <option value="private-code" selected>Main</option>
  <option value="private-code" label="North campus">Internal name</option>
  <optgroup disabled label="Unavailable"><option>South</option></optgroup>
  <option hidden>Hidden campus</option>
</select>
<button disabled>Inactive menu</button>
<fieldset disabled><button>Inherited native</button></fieldset>
<button aria-expanded="false" aria-controls="private-target">Collapsed menu</button>
<button aria-expanded="unknown">Unspecified menu</button>
<details><summary>Collapsed details</summary><button>Hidden details action</button></details>
<details open><summary>Expanded details</summary></details>
<div class="amp-aside-box-mini-cont">
  <div class="amp-aside-box-mini-item" onclick="window.sidebarClicks++"><span>Available apps</span></div>
  <div class="amp-aside-box-mini-item" hidden>Available apps</div>
  <div class="amp-aside-box-mini-item" aria-disabled="true">Disabled shortcut</div>
</div>
<div class="amp-aside-box-mini-item">Outside sidebar</div>
<div class="amp-desktop-nav"><div class="amp-tab-item">Student desktop</div></div>
<div role="tablist">
  <div role="tab" aria-selected="true" aria-controls="private-tab-panel">Services</div>
  <div role="tab" aria-selected="false">History</div>
  <div role="tab" aria-selected="unknown">Other</div>
  <div role="tab" hidden>Hidden tab</div>
</div>
<iframe src="/business"></iframe>
<iframe src="/hidden" hidden></iframe>
<iframe src="/hidden" style="opacity:0"></iframe>
<iframe src="/login"></iframe>
<iframe src="/password"></iframe>
<iframe src="http://127.0.0.1:${other.port}/"></iframe>
<iframe src="/opaque" sandbox></iframe>
<pre id="probe-output"></pre>
<pre id="snapshot-output"></pre>
<pre id="click-output"></pre>
<script>
  window.addEventListener('load', () => {
    const value = $ehallPortalEntriesProbe;
    const snapshot = $snapshotProbe;
    document.getElementById('probe-output').textContent =
      encodeURIComponent(JSON.stringify(value));
    document.getElementById('snapshot-output').textContent =
      encodeURIComponent(JSON.stringify(snapshot));
    window.sidebarClicks = 0;
    const click = ${ehallPortalTextClickProbe('Available apps')};
    const hit = click.point && document.elementFromPoint(...click.point)?.closest('.amp-aside-box-mini-item')?.textContent.trim();
    const disabled = ${ehallPortalTextClickProbe('Disabled shortcut')};
    const outside = ${ehallPortalTextClickProbe('Outside sidebar')};
    const ordinary = ${ehallPortalTextClickProbe('Top menu')};
    document.getElementById('click-output').textContent =
      encodeURIComponent(JSON.stringify({hit, disabled, outside, ordinary, count: window.sidebarClicks}));
  });
</script>''',
          '/business' => '''
<a href="/service?ticket=synthetic-probe-marker">网上办事大厅</a>
<button aria-expanded="true"><span>Business menu</span><span contenteditable>Private draft</span></button>
<div aria-disabled="true"><a href="/service">Unavailable link</a></div>
<label>Modules<select multiple>${List.generate(51, (i) => '<option>Module $i</option>').join()}</select></label>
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
        url,
      ]);
      addTearDown(process.kill);
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.drain<void>();
      expect(await process.exitCode.timeout(const Duration(seconds: 25)), 0);
      await errors;
      final dom = await output;
      final json = _browserResult(dom, 'probe-output');
      final data = projectEhallPortalEntries(jsonDecode(json));
      snapshotResult.complete({
        'result': {'value': jsonDecode(_browserResult(dom, 'snapshot-output'))},
      });
      final page = await snapshot;
      final controls = page['controls'] as List<Map<String, Object?>>;
      final campus = controls.singleWhere((c) => c['role'] == 'select');
      expect(campus['label'], 'Campus');
      expect(campus['multiple'], false);
      expect(campus['required'], true);
      expect(campus['optionsTruncated'], false);
      expect(campus['options'], [
        {'label': 'Main', 'disabled': false, 'selected': true},
        {'label': 'North campus', 'disabled': false, 'selected': false},
        {'label': 'South', 'disabled': true, 'selected': false},
      ]);
      final frameControls = (page['frames'] as List).first['controls'] as List;
      final modules = frameControls.singleWhere((c) => c['role'] == 'select');
      expect(modules['label'], 'Modules');
      expect(modules['multiple'], true);
      expect(modules['options'], hasLength(50));
      expect(modules['optionsTruncated'], true);
      expect(jsonEncode(page), isNot(contains('private-code')));
      expect(jsonEncode(page), isNot(contains('Hidden campus')));
      expect(jsonEncode(page), isNot(contains('Internal name')));
      expect({
        for (final control in controls.where((control) => control['role'] == 'tab'))
          control['label']: control['selected'],
      }, {'Services': true, 'History': false, 'Other': null});
      expect(controls.firstWhere((control) => control['label'] == 'Top menu'),
          isNot(contains('selected')));
      expect(jsonEncode(page), isNot(contains('private-tab-panel')));
      expect(data['navigation'], [
        {'label': 'Top menu', 'kind': 'control', 'disabled': false, 'expanded': null},
        {'label': 'Icon menu', 'kind': 'control', 'disabled': false, 'expanded': null},
        {'label': 'Inactive menu', 'kind': 'control', 'disabled': true, 'expanded': null},
        {'label': 'Inherited native', 'kind': 'control', 'disabled': true, 'expanded': null},
        {'label': 'Collapsed menu', 'kind': 'control', 'disabled': false, 'expanded': false},
        {'label': 'Unspecified menu', 'kind': 'control', 'disabled': false, 'expanded': null},
        {'label': 'Collapsed details', 'kind': 'control', 'disabled': false, 'expanded': false},
        {'label': 'Expanded details', 'kind': 'control', 'disabled': false, 'expanded': true},
        {'label': 'Available apps', 'kind': 'control', 'disabled': false, 'expanded': null},
        {'label': 'Disabled shortcut', 'kind': 'control', 'disabled': true, 'expanded': null},
        {'label': 'Student desktop', 'kind': 'control', 'disabled': false, 'expanded': null},
        {'label': 'Services', 'kind': 'control', 'disabled': false, 'expanded': null, 'role': 'tab', 'selected': true},
        {'label': 'History', 'kind': 'control', 'disabled': false, 'expanded': null, 'role': 'tab', 'selected': false},
        {'label': 'Other', 'kind': 'control', 'disabled': false, 'expanded': null, 'role': 'tab', 'selected': null},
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
      expect(json, isNot(contains('private-tab-panel')));
      expect(json, isNot(contains('Hidden tab')));
      expect(json, isNot(contains('Hidden details action')));
      expect(jsonDecode(_browserResult(dom, 'click-output')), {
        'hit': 'Available apps',
        'disabled': {'ok': false, 'error': 'not_found'},
        'outside': {'ok': false, 'error': 'not_found'},
        'ordinary': {'ok': true},
        'count': 0,
      });
    },
    skip: browser == null ? 'Set SJXUFE_TEST_BROWSER to a Chromium executable.' : false,
  );
}

String _browserResult(String dom, String id) {
  final result = RegExp('<pre id="$id">([^<]+)</pre>').firstMatch(dom);
  expect(result, isNotNull, reason: 'the browser must execute the exact probe');
  return Uri.decodeComponent(result!.group(1)!);
}

void _html(HttpRequest request, String body) {
  request.response.headers.contentType = ContentType.html;
  request.response.write('<!doctype html><meta charset="utf-8">$body');
  request.response.close();
}
