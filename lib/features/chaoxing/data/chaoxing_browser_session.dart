/// Read-only-by-default browser session for the authenticated learning space.
library;

import 'dart:typed_data';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/web/cdp_page_traversal.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_browser_target.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';

abstract interface class ChaoxingBrowserDriver {
  /// Navigates and returns the final main-frame URL.
  Future<String> navigate(String url);
  Future<String> source();
  Future<Map<String, Object?>> dom();
  Future<Map<String, Object?>> snapshot({int limit = 200, bool includeValues = false});
  Future<Uint8List> screenshot();
  Future<BrowserHistoryState> historyState();
  Future<bool> back();
  Future<bool> forward();
  Future<bool> reload();
  Future<Object?> evaluate(String expression);
  Future<Object?> click(String selector);
  Future<void> pressKey(String key);
  Future<Map<String, Object?>> setFileInputFiles(String selector, List<String> files);
  Future<void> close();
}

class BrowserActionNotAllowed extends AppException {
  const BrowserActionNotAllowed() : super('页面脚本和点击操作需使用 --allow-actions 显式启用。');
}

class ChaoxingBrowserAuthenticationRequired extends AppException {
  const ChaoxingBrowserAuthenticationRequired() : super('学习空间已跳回登录页面。');
}

/// Constrains every requested destination and keeps actions opt-in.
class ChaoxingBrowserSession implements ChaoxingBrowserDriver {
  ChaoxingBrowserSession({
    required ChaoxingBrowserDriver driver,
    bool allowActions = false,
  }) : _driver = driver,
       _allowActions = allowActions;

  final ChaoxingBrowserDriver _driver;
  final bool _allowActions;
  bool _closed = false;

  /// Opens the same learning-space entry point as the GUI.
  Future<String> goHome() => navigate(ChaoxingEndpoints.spaceBase);

  @override
  Future<String> navigate(String url) async {
    _ensureOpen();
    if (!isAllowedChaoxingBrowserTarget(url)) {
      throw const FormatException('只允许访问 HTTPS 学习通站内页面。');
    }
    final landing = await _driver.navigate(
      Uri.parse(url).removeFragment().toString(),
    );
    if (!isAllowedChaoxingBrowserTarget(landing)) {
      await close();
      throw const FormatException('页面未落在学习通站内。');
    }
    if (isChaoxingBrowserAuthTarget(landing)) {
      await close();
      throw const ChaoxingBrowserAuthenticationRequired();
    }
    final uri = Uri.parse(landing);
    return uri.origin + uri.path;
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
  Future<Map<String, Object?>> snapshot({int limit = 200, bool includeValues = false}) {
    _ensureOpen();
    return _driver.snapshot(limit: limit, includeValues: includeValues);
  }

  @override
  Future<Uint8List> screenshot() {
    _ensureOpen();
    return _driver.screenshot();
  }

  @override
  Future<BrowserHistoryState> historyState() {
    _ensureOpen();
    return _driver.historyState();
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
    if (selector.trim().isEmpty) {
      throw const FormatException('CSS selector 不能为空。');
    }
    return _driver.click(selector);
  }

  @override
  Future<void> pressKey(String key) {
    _ensureOpen();
    if (!_allowActions) throw const BrowserActionNotAllowed();
    return _driver.pressKey(key);
  }

  @override
  Future<Map<String, Object?>> setFileInputFiles(String selector, List<String> files) {
    _ensureOpen();
    if (!_allowActions) throw const BrowserActionNotAllowed();
    return _driver.setFileInputFiles(selector, files);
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
