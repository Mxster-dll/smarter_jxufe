/// Pure-Dart headless browser session for the ehall portal (Chrome DevTools Protocol).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_browser_reload.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_endpoints.dart';

const _portalHost = 'ehall.jxufe.edu.cn';
const _casCookieUrl = 'https://ssl.jxufe.edu.cn/';

abstract interface class EhallBrowserDriver {
  Future<String> navigate(String url);
  Future<String> source();
  Future<Map<String, Object?>> dom();
  Future<Uint8List> screenshot();
  Future<bool> back();
  Future<bool> forward();
  Future<bool> reload();
  Future<Object?> evaluate(String expression);
  Future<Object?> click(String selector);
  Future<void> close();
}

class BrowserActionNotAllowed extends AppException {
  const BrowserActionNotAllowed()
      : super('页面脚本和点击操作需使用 --allow-actions 显式启用。');
}

/// Inspection/navigation is read-only by default. JS and click require opt-in.
class EhallBrowserSession implements EhallBrowserDriver {
  EhallBrowserSession({
    required EhallBrowserDriver driver,
    bool allowActions = false,
  }) : _driver = driver,
       _allowActions = allowActions;
  final EhallBrowserDriver _driver;
  final bool _allowActions;
  bool _closed = false;
  static bool isAllowedTarget(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.hasAuthority &&
        const {'http', 'https'}.contains(uri.scheme.toLowerCase()) &&
        uri.host.toLowerCase() == _portalHost &&
        uri.userInfo.isEmpty &&
        uri.port == (uri.scheme.toLowerCase() == 'https' ? 443 : 80);
  }

  static Future<EhallBrowserSession> launch({
    required String tgc,
    bool allowActions = false,
  }) async {
    if (tgc.isEmpty) throw ArgumentError.value(tgc, 'tgc', 'must not be empty');
    final driver = await _CdpEhallBrowserDriver.launch(tgc: tgc);
    return EhallBrowserSession(driver: driver, allowActions: allowActions);
  }

  @override
  Future<String> navigate(String url) {
    _ensureOpen();
    if (!isAllowedTarget(url))
      throw const FormatException('仅允许访问智慧江财门户同源的 HTTP(S) 页面。');
    return _driver.navigate(Uri.parse(url).removeFragment().toString());
  }

  @override
  Future<String> source() {
    _ensureOpen();
    return _driver.source();
  }

  @override
  Future<Map<String, Object?>> dom() {
    _ensureOpen();
    return _driver.dom();
  }

  @override
  Future<Uint8List> screenshot() {
    _ensureOpen();
    return _driver.screenshot();
  }

  @override
  Future<bool> back() {
    _ensureOpen();
    return _driver.back();
  }

  @override
  Future<bool> forward() {
    _ensureOpen();
    return _driver.forward();
  }

  @override
  Future<bool> reload() {
    _ensureOpen();
    return _driver.reload();
  }

  @override
  Future<Object?> evaluate(String expression) {
    _ensureOpen();
    if (!_allowActions) throw const BrowserActionNotAllowed();
    if (expression.trim().isEmpty) throw const FormatException('JS 表达式不能为空。');
    return _driver.evaluate(expression);
  }

  @override
  Future<Object?> click(String selector) {
    _ensureOpen();
    if (!_allowActions) throw const BrowserActionNotAllowed();
    if (selector.trim().isEmpty)
      throw const FormatException('CSS selector 不能为空。');
    return _driver.click(selector);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _driver.close();
  }

  void _ensureOpen() {
    if (_closed) throw StateError('浏览器会话已关闭。');
  }
}

class _CdpEhallBrowserDriver implements EhallBrowserDriver {
  _CdpEhallBrowserDriver(this._process, this._profile, this._socket);
  final Process _process;
  final Directory _profile;
  final WebSocket _socket;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  final _reload = EhallBrowserReload(
    isAllowedTarget: EhallBrowserSession.isAllowedTarget,
  );
  Completer<void>? _pageLoadWaiter;
  int _nextId = 0;
  bool _closed = false;
  static Future<_CdpEhallBrowserDriver> launch({required String tgc}) async {
    final executable = _findBrowser();
    final profile = await Directory.systemTemp.createTemp('sjxufe-ehall-');
    Process? process;
    try {
      process = await Process.start(executable, [
        '--headless=new',
        '--disable-gpu',
        '--no-first-run',
        '--no-default-browser-check',
        '--disable-background-networking',
        '--remote-debugging-port=0',
        '--remote-allow-origins=*',
        '--user-data-dir=' + profile.path,
        'about:blank',
      ]);
      process.stdout.transform(utf8.decoder).listen((_) {});
      process.stderr.transform(utf8.decoder).listen((_) {});
      final wsUrl = await _createPage(await _readPort(profile));
      final socket = await WebSocket.connect(wsUrl);
      final driver = _CdpEhallBrowserDriver(process, profile, socket);
      socket.listen(
        driver._onMessage,
        onDone: driver._onSocketDone,
        onError: driver._onSocketError,
      );
      await driver._command('Page.enable');
      await driver._command('Runtime.enable');
      await driver._command('Network.enable');
      final cookie = await driver._command('Network.setCookie', {
        'url': _casCookieUrl,
        'name': 'TGC',
        'value': tgc,
        'path': '/',
        'secure': true,
        'httpOnly': true,
      });
      if (cookie['success'] != true) throw StateError('无法向隔离浏览器写入 CAS 会话。');
      await driver.navigate(ehallLoginEntryUrl);
      return driver;
    } catch (_) {
      process?.kill(ProcessSignal.sigkill);
      if (process != null) {
        try {
          await process.exitCode.timeout(const Duration(seconds: 5));
        } on TimeoutException {
          // Keep startup failure bounded if the browser refuses to exit.
        }
      }
      try {
        await profile.delete(recursive: true);
      } on FileSystemException {}
      rethrow;
    }
  }

  static String _findBrowser() {
    final override = Platform.environment['SJXUFE_BROWSER_PATH'];
    if (override != null &&
        override.trim().isNotEmpty &&
        File(override).existsSync())
      return override;
    final candidates = <String>[
      if (Platform.isWindows) ...[
        if (Platform.environment['PROGRAMFILES(X86)'] case final root?)
          root + '/Microsoft/Edge/Application/msedge.exe',
        if (Platform.environment['PROGRAMFILES'] case final root?)
          root + '/Microsoft/Edge/Application/msedge.exe',
        if (Platform.environment['LOCALAPPDATA'] case final root?)
          root + '/Microsoft/Edge/Application/msedge.exe',
        if (Platform.environment['PROGRAMFILES(X86)'] case final root?)
          root + '/Google/Chrome/Application/chrome.exe',
        if (Platform.environment['PROGRAMFILES'] case final root?)
          root + '/Google/Chrome/Application/chrome.exe',
      ],
      if (Platform.isMacOS) ...[
        '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      ],
      if (Platform.isLinux) ...[
        '/usr/bin/microsoft-edge',
        '/usr/bin/microsoft-edge-stable',
        '/usr/bin/google-chrome',
        '/usr/bin/chromium',
        '/usr/bin/chromium-browser',
      ],
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    throw StateError('找不到 Edge/Chrome。请用 SJXUFE_BROWSER_PATH 指定可执行文件。');
  }

  static Future<int> _readPort(Directory profile) async {
    final active = File(profile.path + '/DevToolsActivePort');
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 20)) {
      if (await active.exists()) {
        final lines = await active.readAsLines();
        if (lines.isNotEmpty) {
          final p = int.tryParse(lines.first);
          if (p != null) return p;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('等待浏览器 DevTools 端口超时。');
  }

  static Future<String> _createPage(int port) async {
    final client = HttpClient();
    try {
      final req = await client.putUrl(
        Uri.parse(
          'http://127.0.0.1:' + port.toString() + '/json/new?about%3Ablank',
        ),
      );
      final res = await req.close();
      final value = jsonDecode(await utf8.decoder.bind(res).join());
      if (value is Map && value['webSocketDebuggerUrl'] is String)
        return value['webSocketDebuggerUrl'] as String;
      throw StateError('浏览器未返回页面 DevTools 地址。');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<String> navigate(String url) async {
    _ensureOpen();
    final loadWaiter = Completer<void>();
    _pageLoadWaiter = loadWaiter;
    try {
      final result = await _command('Page.navigate', {'url': url});
      if (result['errorText'] case final String errorText
          when errorText.isNotEmpty) {
        throw StateError('页面导航失败。');
      }
      if (result['loaderId'] is String) {
        await loadWaiter.future.timeout(const Duration(seconds: 30));
      }
    } finally {
      if (identical(_pageLoadWaiter, loadWaiter)) _pageLoadWaiter = null;
    }
    return url;
  }

  @override
  Future<String> source() async =>
      (await _evaluate('document.documentElement?.outerHTML ?? ""'))
          as String? ??
      '';
  @override
  Future<Map<String, Object?>> dom() async {
    const script =
        '''(() => {const max=5000,depth=32;let count=0;const walk=(n,d)=>{if(++count>max)return {truncated:true};if(n.nodeType===Node.TEXT_NODE){const t=n.textContent.trim();return t?{text:t.slice(0,1000)}:null;}if(n.nodeType!==Node.ELEMENT_NODE)return null;const r={tag:n.tagName.toLowerCase(),id:n.id||null,classes:[...n.classList].slice(0,20),attributes:Object.fromEntries([...n.attributes].slice(0,30).map(a=>[a.name,a.value.slice(0,500)])),children:[]};if(d>=depth){r.truncated=true;return r;}for(const c of n.childNodes){const x=walk(c,d+1);if(x)r.children.push(x);if(count>max){r.truncated=true;break;}}return r;};return {url:location.href,title:document.title,tree:walk(document.documentElement,0),truncated:count>max};})()''';
    final value = await _evaluate(script);
    if (value is Map) return value.cast<String, Object?>();
    throw StateError('浏览器未返回有效 DOM 树。');
  }

  @override
  Future<Uint8List> screenshot() async {
    final result = await _command('Page.captureScreenshot', {
      'format': 'png',
      'fromSurface': true,
      'captureBeyondViewport': false,
    });
    final data = result['data'];
    if (data is! String || data.isEmpty) {
      throw StateError('浏览器未返回有效截图。');
    }
    return Uint8List.fromList(base64Decode(data));
  }

  @override
  Future<bool> back() => _moveInHistory(-1);

  @override
  Future<bool> forward() => _moveInHistory(1);

  @override
  Future<bool> reload() => _reload.run(_command);

  Future<bool> _moveInHistory(int delta) async {
    final history = await _command('Page.getNavigationHistory');
    final currentIndex = history['currentIndex'];
    final entries = history['entries'];
    if (currentIndex is! int || entries is! List) {
      throw StateError('浏览器未返回有效导航历史。');
    }
    final targetIndex = currentIndex + delta;
    if (targetIndex < 0 || targetIndex >= entries.length) return false;
    final target = entries[targetIndex];
    if (target is! Map || target['id'] is! int) {
      throw StateError('浏览器未返回有效导航历史条目。');
    }
    await _command('Page.navigateToHistoryEntry', {'entryId': target['id']});
    return true;
  }

  @override
  Future<Object?> evaluate(String expression) => _evaluate(expression);
  Future<Object?> _evaluate(String expression) async {
    final r = await _command('Runtime.evaluate', {
      'expression': expression,
      'awaitPromise': true,
      'returnByValue': true,
      'userGesture': true,
    });
    if (r['exceptionDetails'] != null) throw StateError('页面脚本执行失败。');
    final v = r['result'];
    return v is Map ? v['value'] : null;
  }

  @override
  Future<Object?> click(String selector) => _evaluate(
    '(() => {const e=document.querySelector(' +
        jsonEncode(selector) +
        ');if(!e)return {ok:false,error:"not_found"};e.click();return {ok:true,tag:e.tagName.toLowerCase(),id:e.id||null};})()',
  );
  Future<Map<String, Object?>> _command(
    String method, [
    Map<String, Object?> params = const {},
  ]) {
    _ensureOpen();
    final id = ++_nextId;
    final c = Completer<Map<String, Object?>>();
    _pending[id] = c;
    _socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
    return c.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('浏览器操作超时：' + method);
      },
    );
  }

  void _onMessage(dynamic raw) {
    final m = jsonDecode(raw as String);
    if (m is! Map) return;
    if (m['method'] == 'Network.requestWillBeSent') {
      if (m['params'] case final Map params) _reload.onRequest(params);
      return;
    }
    if (m['method'] == 'Page.loadEventFired') {
      final waiter = _pageLoadWaiter;
      if (waiter != null && !waiter.isCompleted) waiter.complete();
      return;
    }
    if (m['id'] is! int) return;
    final c = _pending.remove(m['id']);
    if (c == null || c.isCompleted) return;
    if (m['error'] != null) {
      c.completeError(StateError('CDP 操作失败。'));
    } else {
      final r = m['result'];
      c.complete(r is Map ? r.cast<String, Object?>() : <String, Object?>{});
    }
  }

  void _onSocketDone() => _failPending(StateError('浏览器连接已关闭。'));
  void _onSocketError(Object error) => _failPending(error);
  void _failPending(Object e) {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(e);
    }
    _pending.clear();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _socket.close();
    } catch (_) {}
    _process.kill(ProcessSignal.sigkill);
    try {
      await _process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // Keep CLI shutdown bounded if the browser process refuses to exit.
    }
    try {
      await _profile.delete(recursive: true);
    } on FileSystemException {}
  }

  void _ensureOpen() {
    if (_closed) throw StateError('浏览器会话已关闭。');
  }
}
