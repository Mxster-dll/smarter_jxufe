import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/core/web/visible_text_click.dart';

void main() {
  final browser = Platform.environment['SJXUFE_TEST_BROWSER'];
  test(
    'text actions target unique, available menus and labelled form controls',
    () async {
      final profile = await Directory.systemTemp.createTemp('sjxufe-click-test-');
      addTearDown(() => profile.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write('''<!doctype html><meta charset="utf-8">
<details id="target"><summary>Course   menu</summary>
  <button onclick="hits++">Open course</button>
</details>
<div style="opacity:0"><details><summary>Course menu</summary></details></div>
<details><summary>Different menu</summary><summary onclick="hits++">Not a disclosure</summary></details>
<details><summary>Duplicate menu</summary></details>
<details><summary>Duplicate menu</summary></details>
<div aria-disabled="true"><details><summary>Disabled menu</summary></details></div>
<div inert><button onclick="hits++">Inert action</button></div>
<div role="menu">
  <div role="menuitem" aria-label="Open report" style="height:24px" onclick="hits++"></div>
  <div role="menuitem" aria-disabled="true" onclick="hits++">Unavailable report</div>
  <div role="menuitem" onclick="hits++">Shared report</div>
  <button onclick="hits++">Shared report</button>
  <button onclick="hits++">Shared tab label</button>
  <button onclick="hits++"><span>Review report</span> <span contenteditable>Unsaved draft</span> <span aria-hidden="true">Decoration</span></button>
</div>
<div role="tablist">
  <div role="tab" id="report-tab" aria-selected="false" onclick="this.setAttribute('aria-selected', 'true')">Open report tab</div>
  <div role="tab" aria-disabled="true" onclick="hits++">Unavailable tab</div>
  <div role="tab" onclick="hits++">Shared tab label</div>
</div>
<pre id="result"></pre>
<label>Campus<select id="campus">
  <option value="same">Main</option>
  <option value="same" label="North campus">Internal name</option>
  <optgroup disabled label="Closed"><option>South</option></optgroup>
  <option hidden>Hidden campus</option>
</select></label>
<fieldset disabled><select title="Closed"><option>First</option><option>Second</option></select></fieldset>
<select title="Modules" multiple>
  <option label="Course A">A</option><option label="Course B">B</option>
  <optgroup disabled label="Closed"><option>Blocked</option></optgroup>
</select>
<fieldset disabled>
  <input title="Locked check" type="checkbox">
  <input title="Locked radio" type="radio">
</fieldset>
<div style="opacity:0"><input title="Query"></div>
<div aria-disabled="true"><input title="Locked query"></div>
<label>Query<textarea id="query">Draft</textarea></label>
<label>Notify<input id="notify" type="checkbox"></label>
<label>Evening<input id="evening" type="radio"></label>
<script>
  let hits = 0;
  const target = document.getElementById('target');
  const results = [
    ${visibleTextClickScript('Open course')},
    ${visibleTextClickScript('Course menu')}, target.open,
    ${visibleTextClickScript('Open course')},
    ${visibleTextClickScript('Course menu')}, target.open,
    ${visibleTextClickScript('Not a disclosure')},
    ${visibleTextClickScript('Duplicate menu')},
    ${visibleTextClickScript('Disabled menu')},
    ${visibleTextClickScript('Inert action')},
    ${visibleTextClickScript('Open report')},
    ${visibleTextClickScript('Unavailable report')},
    ${visibleTextClickScript('Shared report')},
    ${visibleTextClickScript('Review report Unsaved draft Decoration')},
    ${visibleTextClickScript('Review report')},
    ${visibleTextClickScript('Open report tab')}, document.getElementById('report-tab').getAttribute('aria-selected'),
    ${visibleTextClickScript('Unavailable tab')},
    ${visibleTextClickScript('Shared tab label')},
    hits, document.querySelectorAll('details[open]').length,
    ${visibleTextSelectOptionScript('Campus', 'North campus')},
    document.getElementById('campus').selectedIndex,
    ${visibleTextSelectOptionScript('Campus', 'South')},
    ${visibleTextSelectOptionScript('Campus', 'Hidden campus')},
    ${visibleTextSelectOptionScript('Closed', 'Second')},
    ${visibleTextSelectOptionsScript('Modules', ['Course B'])},
    ${visibleTextSelectOptionsScript('Modules', ['Course A', 'Blocked'])},
    document.querySelector('select[multiple]').selectedIndex,
    ${visibleTextFillScript('Query', 'New')}, document.getElementById('query').value === 'New',
    ${visibleTextSetCheckboxScript('Notify', true)}, document.getElementById('notify').checked,
    ${visibleTextSelectRadioScript('Evening')}, document.getElementById('evening').checked,
    ${visibleTextFillScript('Locked query', 'Never')},
    ${visibleTextSetCheckboxScript('Locked check', true)},
    ${visibleTextSelectRadioScript('Locked radio')},
  ];
  document.getElementById('result').textContent = encodeURIComponent(JSON.stringify(results));
</script>''');
        await request.response.close();
      });

      final process = await Process.start(browser!, [
        '--headless=new',
        '--disable-background-networking',
        '--no-first-run',
        '--no-default-browser-check',
        '--dump-dom',
        '--timeout=10000',
        '--user-data-dir=${profile.path}',
        'http://127.0.0.1:${server.port}/',
      ]);
      addTearDown(process.kill);
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.drain<void>();
      expect(await process.exitCode.timeout(const Duration(seconds: 25)), 0);
      await errors;
      final result = RegExp(r'<pre id="result">([^<]+)</pre>').firstMatch(await output);
      expect(result, isNotNull, reason: 'Chromium must run the click expressions');
      expect(jsonDecode(Uri.decodeComponent(result!.group(1)!)), [
        {'ok': false, 'error': 'not_found'},
        {'ok': true}, true,
        {'ok': true},
        {'ok': true}, false,
        {'ok': false, 'error': 'not_found'},
        {'ok': false, 'error': 'ambiguous'},
        {'ok': false, 'error': 'not_found'},
        {'ok': false, 'error': 'not_found'},
        {'ok': true},
        {'ok': false, 'error': 'not_found'},
        {'ok': false, 'error': 'ambiguous'},
        {'ok': false, 'error': 'not_found'},
        {'ok': true},
        {'ok': true}, 'true',
        {'ok': false, 'error': 'not_found'},
        {'ok': false, 'error': 'ambiguous'},
        3, 0,
        {'ok': true}, 1,
        {'ok': false, 'error': 'option_not_found'},
        {'ok': false, 'error': 'option_not_found'},
        {'ok': false, 'error': 'not_found'},
        {'ok': true},
        {'ok': false, 'error': 'option_not_found'}, 1,
        {'ok': true}, true,
        {'ok': true}, true,
        {'ok': true}, true,
        {'ok': false, 'error': 'not_found'},
        {'ok': false, 'error': 'not_found'},
        {'ok': false, 'error': 'not_found'},
      ]);
    },
    skip: browser == null ? 'Set SJXUFE_TEST_BROWSER to a Chromium executable.' : false,
  );
}
