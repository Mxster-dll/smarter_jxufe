/// Isolated Chromium driver for the authenticated learning-space CLI.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:smarter_jxufe/core/web/cdp_page_document.dart';
import 'package:smarter_jxufe/core/web/cdp_page_file_input.dart';
import 'package:smarter_jxufe/core/web/cdp_page_keyboard.dart';
import 'package:smarter_jxufe/core/web/cdp_page_navigation.dart';
import 'package:smarter_jxufe/core/web/cdp_page_snapshot.dart';
import 'package:smarter_jxufe/core/web/cdp_page_traversal.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_session.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_target.dart';

/// Uses a temporary browser profile; supplied cookies are never persisted by
/// the application or included in output.
class ChaoxingCdpBrowserDriver implements ChaoxingBrowserDriver {
  ChaoxingCdpBrowserDriver._(this._process, this._profile, this._socket);

  final Process _process;
  final Directory _profile;
  final WebSocket _socket;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  final _navigation = CdpPageNavigation();
  late final _traversal = CdpPageTraversal(
    send: _command,
    currentDocument: _currentDocument,
    isAllowedTarget: _isLearningPage,
  );
  late final _keyboard = CdpPageKeyboard(send: _command);
  int _nextId = 0;
  bool _closed = false;

  static Future<ChaoxingCdpBrowserDriver> launch({
    required List<WebSessionCookie> cookies,
  }) async {
    if (cookies.isEmpty) throw ArgumentError('学习通浏览器需要有效会话 Cookie。');
    final executable = _findBrowser();
    final profile = await Directory.systemTemp.createTemp('sjxufe-chaoxing-browser-');
    Process? process;
    try {
      process = await Process.start(executable, [
        '--headless=new', '--disable-gpu', '--no-first-run',
        '--no-default-browser-check', '--disable-background-networking',
        '--remote-debugging-port=0', '--remote-allow-origins=*',
        '--user-data-dir=' + profile.path, 'about:blank',
      ]);
      process.stdout.listen((_) {});
      process.stderr.listen((_) {});
      final port = await _readPort(profile);
      final socket = await WebSocket.connect(await _createPage(port));
      final driver = ChaoxingCdpBrowserDriver._(process, profile, socket);
      socket.listen(driver._onMessage,
          onDone: driver._failPending, onError: (_) => driver._failPending());
      await driver._command('Page.enable');
      await driver._command('Page.setLifecycleEventsEnabled', {'enabled': true});
      await driver._command('Runtime.enable');
      await driver._command('Network.enable');
      for (final cookie in cookies) {
        final domain = cookie.browserDomain.toLowerCase();
        final host = domain.startsWith('.') ? domain.substring(1) : domain;
        if (host != 'chaoxing.com' && !host.endsWith('.chaoxing.com')) {
          throw const FormatException('拒绝向学习通浏览器注入站外 Cookie。');
        }
        final result = await driver._command('Network.setCookie', {
          'url': 'https://' + host + cookie.path,
          'name': cookie.name,
          'value': cookie.value,
          // Omitting domain is what preserves a host-only cookie in Chromium.
          // Supplying the bare host would create a domain cookie and widen its
          // scope to subdomains.
          if (cookie.includeSubdomains) 'domain': '.' + host,
          'path': cookie.path,
          'secure': cookie.isSecure,
          'httpOnly': cookie.isHttpOnly,
        });
        if (result['success'] != true) throw StateError('无法初始化学习通浏览器会话。');
      }
      return driver;
    } catch (_) {
      process?.kill(ProcessSignal.sigkill);
      if (process != null) {
        try { await process.exitCode.timeout(const Duration(seconds: 5)); }
        on TimeoutException {}
      }
      try { await profile.delete(recursive: true); } on FileSystemException {}
      rethrow;
    }
  }

  static String _findBrowser() {
    final override = Platform.environment['SJXUFE_BROWSER_PATH'];
    if (override != null && override.trim().isNotEmpty && File(override).existsSync()) return override;
    final candidates = <String>[
      if (Platform.isWindows) ...[
        if (Platform.environment['PROGRAMFILES(X86)'] case final root?) root + '/Microsoft/Edge/Application/msedge.exe',
        if (Platform.environment['PROGRAMFILES'] case final root?) root + '/Microsoft/Edge/Application/msedge.exe',
        if (Platform.environment['LOCALAPPDATA'] case final root?) root + '/Microsoft/Edge/Application/msedge.exe',
        if (Platform.environment['PROGRAMFILES(X86)'] case final root?) root + '/Google/Chrome/Application/chrome.exe',
        if (Platform.environment['PROGRAMFILES'] case final root?) root + '/Google/Chrome/Application/chrome.exe',
      ],
      if (Platform.isMacOS) ...[
        '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      ],
      if (Platform.isLinux) ...[
        '/usr/bin/microsoft-edge', '/usr/bin/microsoft-edge-stable',
        '/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser',
      ],
    ];
    for (final path in candidates) { if (File(path).existsSync()) return path; }
    throw StateError('找不到 Edge/Chrome；可用 SJXUFE_BROWSER_PATH 指定。');
  }

  static Future<int> _readPort(Directory profile) async {
    final file = File(profile.path + '/DevToolsActivePort');
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 20)) {
      if (await file.exists()) {
        final lines = await file.readAsLines();
        if (lines.isNotEmpty) { final port = int.tryParse(lines.first); if (port != null) return port; }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('等待浏览器 DevTools 端口超时。');
  }

  static Future<String> _createPage(int port) async {
    final client = HttpClient();
    try {
      final request = await client.putUrl(Uri.parse('http://127.0.0.1:' + port.toString() + '/json/new?about%3Ablank'));
      final response = await request.close();
      final value = jsonDecode(await utf8.decoder.bind(response).join());
      if (value is Map && value['webSocketDebuggerUrl'] is String) return value['webSocketDebuggerUrl'] as String;
      throw StateError('浏览器未返回页面 DevTools 地址。');
    } finally { client.close(force: true); }
  }

  @override
  Future<String> navigate(String url) {
    _ensureOpen();
    return _navigation.run(url, _command);
  }

  @override
  Future<String> source() => _readDocument(() async {
    return (await _evaluate('document.documentElement?.outerHTML ?? ""'))
            as String? ??
        '';
  });

  @override
  Future<Map<String, Object?>> dom() => _readDocument(() async {
    const script = '''(() => {const max=5000,depth=32;let count=0;const walk=(n,d)=>{if(++count>max)return {truncated:true};if(n.nodeType===Node.TEXT_NODE){const t=n.textContent.trim();return t?{text:t.slice(0,1000)}:null;}if(n.nodeType!==Node.ELEMENT_NODE)return null;const r={tag:n.tagName.toLowerCase(),id:n.id||null,classes:[...n.classList].slice(0,20),attributes:Object.fromEntries([...n.attributes].slice(0,30).map(a=>[a.name,a.value.slice(0,500)])),children:[]};if(d>=depth){r.truncated=true;return r;}for(const c of n.childNodes){const x=walk(c,d+1);if(x)r.children.push(x);if(count>max){r.truncated=true;break;}}return r;};return {url:location.href,title:document.title,tree:walk(document.documentElement,0),truncated:count>max};})()''';
    final result = await _evaluate(script);
    if (result is Map) return result.cast<String, Object?>();
    throw StateError('浏览器未返回有效 DOM 树。');
  });

  @override
  Future<Map<String, Object?>> snapshot({int limit = 200, bool includeValues = false}) => readCdpPageSnapshot(
    currentDocument: _currentDocument,
    send: _command,
    limit: limit,
    includeValues: includeValues,
  );

  @override
  Future<Uint8List> screenshot() => _readDocument(() async {
    final result = await _command('Page.captureScreenshot', {'format': 'png', 'fromSurface': true, 'captureBeyondViewport': false});
    final data = result['data'];
    if (data is! String || data.isEmpty) throw StateError('浏览器未返回有效截图。');
    return Uint8List.fromList(base64Decode(data));
  });

  static bool _isLearningPage(String url) =>
      isAllowedChaoxingBrowserTarget(url) && !isChaoxingBrowserAuthTarget(url);

  Future<CdpPageDocument> _currentDocument() async {
    final document = await currentCdpPageDocument(_command);
    if (document != null) {
      if (_isLearningPage(document.url)) return document;
      if (isChaoxingBrowserAuthTarget(document.url)) {
        throw const ChaoxingBrowserAuthenticationRequired();
      }
    }
    throw StateError('无法确认当前主文档位于学习通站内。');
  }

  Future<T> _readDocument<T>(Future<T> Function() read) =>
      readFromCdpPageDocument(_currentDocument, read);

  @override
  Future<BrowserHistoryState> historyState() => _traversal.historyState();

  @override
  Future<bool> back() => _traversal.back();
  @override
  Future<bool> forward() => _traversal.forward();

  @override
  Future<bool> reload() => _traversal.reload();

  @override
  Future<Object?> evaluate(String expression) async {
    await _currentDocument();
    return _evaluate(expression);
  }
  Future<Object?> _evaluate(String expression) async {
    final response = await _command('Runtime.evaluate', {'expression': expression, 'awaitPromise': true, 'returnByValue': true, 'userGesture': true});
    if (response['exceptionDetails'] != null) throw StateError('页面脚本执行失败。');
    final result = response['result'];
    return result is Map ? result['value'] : null;
  }

  @override
  Future<Object?> click(String selector) => evaluate('(() => {const e=document.querySelector(' + jsonEncode(selector) + ');if(!e)return {ok:false,error:"not_found"};e.click();return {ok:true,tag:e.tagName.toLowerCase(),id:e.id||null};})()');

  @override
  Future<void> pressKey(String key) async {
    await _currentDocument();
    await _keyboard.press(key);
  }

  @override
  Future<Map<String, Object?>> setFileInputFiles(String selector, List<String> files) =>
      setCdpPageFileInputFiles(
        currentDocument: _currentDocument,
        send: _command,
        selector: selector,
        files: files,
      );

  Future<Map<String, Object?>> _command(String method, [Map<String, Object?> params = const {}]) {
    _ensureOpen();
    final id = ++_nextId; final completer = Completer<Map<String, Object?>>(); _pending[id] = completer;
    _socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
    return completer.future.timeout(const Duration(seconds: 30), onTimeout: () { _pending.remove(id); throw TimeoutException('浏览器操作超时：' + method); });
  }

  void _onMessage(dynamic raw) {
    final message = jsonDecode(raw as String);
    if (message is! Map) return;
    if (message case {'method': final String method, 'params': final Map params}) {
      if (method == 'Page.lifecycleEvent') _navigation.onLifecycleEvent(params);
      _traversal.onEvent(method, params);
      return;
    }
    if (message['id'] is! int) return;
    final completer = _pending.remove(message['id']); if (completer == null || completer.isCompleted) return;
    if (message['error'] != null) { completer.completeError(StateError('CDP 操作失败。')); }
    else { final result = message['result']; completer.complete(result is Map ? result.cast<String, Object?>() : <String, Object?>{}); }
  }

  void _failPending([Object error = const SocketException('browser closed')]) {
    _navigation.onDisconnect();
    _traversal.onDisconnect();
    for (final c in _pending.values) { if (!c.isCompleted) c.completeError(error); }
    _pending.clear();
  }

  @override
  Future<void> close() async {
    if (_closed) return; _closed = true;
    _navigation.onDisconnect();
    _traversal.onDisconnect();
    try { await _socket.close(); } catch (_) {}
    _process.kill(ProcessSignal.sigkill);
    try { await _process.exitCode.timeout(const Duration(seconds: 5)); } on TimeoutException {}
    try { await _profile.delete(recursive: true); } on FileSystemException {}
  }

  void _ensureOpen() { if (_closed) throw StateError('浏览器会话已关闭。'); }
}
