import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_teaching_material_export.dart';

/// Dedicated headless browser adapter for the Chaoxing slide reader.
class ChaoxingCdpBrowserFactory
    implements ChaoxingTeachingMaterialBrowserFactory {
  @override
  Future<ChaoxingTeachingMaterialBrowser> launch({required String tgc}) async {
    if (tgc.isEmpty) throw ArgumentError.value(tgc, 'tgc');
    final executable = _findBrowser();
    final profile = await Directory.systemTemp.createTemp('sjxufe-chaoxing-');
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
      final portFile = File(profile.path + '/DevToolsActivePort');
      final watch = Stopwatch()..start();
      int? port;
      while (watch.elapsed < const Duration(seconds: 20)) {
        if (await portFile.exists()) {
          final lines = await portFile.readAsLines();
          if (lines.isNotEmpty) port = int.tryParse(lines.first);
          if (port != null) break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (port == null) throw TimeoutException('浏览器启动超时');
      final client = HttpClient();
      late String wsUrl;
      try {
        final request = await client.putUrl(Uri.parse(
          'http://127.0.0.1:' + port.toString() + '/json/new?about%3Ablank',
        ));
        final response = await request.close();
        final value = jsonDecode(await utf8.decoder.bind(response).join());
        if (value is! Map || value['webSocketDebuggerUrl'] is! String) {
          throw StateError('浏览器页面初始化失败');
        }
        wsUrl = value['webSocketDebuggerUrl'] as String;
      } finally {
        client.close(force: true);
      }
      final socket = await WebSocket.connect(wsUrl);
      final browser = _ChaoxingCdpBrowser(process, profile, socket);
      socket.listen(browser._onMessage,
          onDone: browser._failPending, onError: (_) => browser._failPending());
      await browser._command('Page.enable');
      await browser._command('Runtime.enable');
      await browser._command('Network.enable');
      final cookie = await browser._command('Network.setCookie', {
        'url': 'https://mooc1.chaoxing.com/', 'name': 'TGC', 'value': tgc,
        'domain': '.chaoxing.com', 'path': '/', 'secure': true,
        'httpOnly': true,
      });
      if (cookie['success'] != true) throw StateError('会话初始化失败');
      return browser;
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
    if (override != null && override.trim().isNotEmpty && File(override).existsSync()) {
      return override;
    }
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
        '/usr/bin/microsoft-edge', '/usr/bin/microsoft-edge-stable',
        '/usr/bin/google-chrome', '/usr/bin/chromium',
      ],
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    throw StateError('找不到 Edge/Chrome；可用 SJXUFE_BROWSER_PATH 指定。');
  }
}

class _ChaoxingCdpBrowser implements ChaoxingTeachingMaterialBrowser {
  _ChaoxingCdpBrowser(this._process, this._profile, this._socket);
  final Process _process;
  final Directory _profile;
  final WebSocket _socket;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  Completer<void>? _loadWaiter;
  int _nextId = 0;
  bool _closed = false;

  @override
  Future<void> navigate(Uri url) async {
    if (url.scheme != 'https' || url.host != 'mooc1.chaoxing.com' ||
        url.path != '/mycourse/transfer' || url.userInfo.isNotEmpty) {
      throw const FormatException('课件浏览器只允许从学习通 transfer 页面开始');
    }
    final waiter = Completer<void>();
    _loadWaiter = waiter;
    try {
      await _command('Page.navigate', {'url': url.toString()});
      await waiter.future.timeout(const Duration(seconds: 30));
    } finally {
      if (identical(_loadWaiter, waiter)) _loadWaiter = null;
    }
  }

  @override
  Future<Object?> capturePages() async {
    const probe = r'''(() => {
      const docs = [];
      const walk = (doc, depth) => {
        if (!doc || depth > 5) return;
        for (const frame of doc.querySelectorAll('iframe')) {
          try {
            const child = frame.contentDocument || frame.contentWindow.document;
            if (frame.id === 'panView') docs.push(child); else walk(child, depth + 1);
          } catch (_) {}
        }
      };
      walk(document, 0);
      for (const doc of docs) {
        const pages = Array.from(doc.querySelectorAll('li[id^="anchor"]')).map(item => {
          const match = /^anchor(\d+)$/.exec(item.id);
          const image = item.querySelector('img');
          const url = image && (image.currentSrc || image.getAttribute('src') ||
            image.getAttribute('data-src') || image.getAttribute('data-original'));
          return match && url ? {number:Number(match[1]), url} : null;
        });
        if (pages.length && pages.every((page, index) => page && page.number === index + 1 &&
            /^https:\/\//i.test(page.url))) return JSON.stringify({pageCount:pages.length,pages});
      }
      return null;
    })()''';
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 60)) {
      final value = await _evaluate(probe);
      if (value != null && value.toString().isNotEmpty && value.toString() != 'null') {
        return value;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    throw const FormatException('课件阅读器未返回完整页序');
  }

  Future<Object?> _evaluate(String expression) async {
    final response = await _command('Runtime.evaluate', {
      'expression': expression, 'awaitPromise': true, 'returnByValue': true,
    });
    if (response['exceptionDetails'] != null) throw StateError('页面采集失败');
    final result = response['result'];
    return result is Map ? result['value'] : null;
  }

  Future<Map<String, Object?>> _command(String method,
      [Map<String, Object?> params = const {}]) {
    if (_closed) throw StateError('浏览器已关闭');
    final id = ++_nextId;
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    _socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
    return completer.future.timeout(const Duration(seconds: 30), onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('浏览器操作超时');
    });
  }

  void _onMessage(dynamic raw) {
    final message = jsonDecode(raw as String);
    if (message is! Map) return;
    if (message['method'] == 'Page.loadEventFired') {
      final waiter = _loadWaiter;
      if (waiter != null && !waiter.isCompleted) waiter.complete();
      return;
    }
    if (message['id'] is! int) return;
    final completer = _pending.remove(message['id']);
    if (completer == null || completer.isCompleted) return;
    if (message['error'] != null) {
      completer.completeError(StateError('CDP 操作失败'));
    } else {
      final result = message['result'];
      completer.complete(result is Map
          ? result.cast<String, Object?>() : <String, Object?>{});
    }
  }

  void _failPending([Object error = const SocketException('browser closed')]) {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try { await _socket.close(); } catch (_) {}
    _process.kill(ProcessSignal.sigkill);
    try { await _process.exitCode.timeout(const Duration(seconds: 5)); }
    on TimeoutException {}
    try { await _profile.delete(recursive: true); } on FileSystemException {}
  }
}
