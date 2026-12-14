/// JSON Lines protocol for an isolated authenticated browser session.
///
/// The session is supplied as method tear-offs so this transport layer stays
/// independent of browser startup and lifecycle policy. Its callbacks match
/// the expected EhallBrowserSession public operations.
library;

import 'dart:convert';
import 'dart:io';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/web/cdp_page_keyboard.dart';
import 'package:smarter_jxufe/core/web/cdp_page_traversal.dart';

int writeBrowserPageLoadFailure(StringSink out) {
  out.writeln(jsonEncode({
    'ok': false,
    'op': null,
    'error': {'code': 'network_failed', 'message': '浏览器未能加载页面。'},
  }));
  return 4;
}

/// Processes one JSON request per input line and emits one JSON envelope per
/// request line.
///
/// The caller owns session startup and must explicitly provide the startup
/// allowActions setting. When false, page-changing operations are rejected before
/// their callbacks are invoked.
class BrowserJsonlProtocol {
  BrowserJsonlProtocol({
    required Future<String> Function(String url) navigate,
    Future<String> Function()? home,
    required Future<String> Function() source,
    required Future<Map<String, Object?>> Function() dom,
    Future<Map<String, Object?>> Function()? portalEntries,
    Future<Map<String, Object?>> Function(int limit, bool includeValues)? snapshot,
    required Future<List<int>> Function() screenshot,
    Future<BrowserHistoryState> Function()? historyState,
    required Future<bool> Function() back,
    required Future<bool> Function() forward,
    required Future<bool> Function() reload,
    required Future<Object?> Function(String script) evaluate,
    required Future<Object?> Function(String selector) click,
    Future<Object?> Function(String label)? clickText,
    Future<Object?> Function(String label, String value)? fillText,
    Future<Object?> Function(String label, String option)? selectOption,
    Future<Object?> Function(String label, List<String> options)? selectOptions,
    Future<Object?> Function(String label, bool checked)? setCheckbox,
    Future<Object?> Function(String label)? selectRadio,
    Future<void> Function(String key)? pressKey,
    Future<Object?> Function(String selector, List<String> files)? setFileInputFiles,
    required Future<void> Function() close,
    required this.allowActions,
  }) : _navigate = navigate,
       _home = home,
       _source = source,
       _dom = dom,
       _portalEntries = portalEntries,
       _snapshot = snapshot,
       _screenshot = screenshot,
       _historyState = historyState,
       _back = back,
       _forward = forward,
       _reload = reload,
       _evaluate = evaluate,
       _click = click,
       _clickText = clickText,
       _fillText = fillText,
       _selectOption = selectOption,
       _selectOptions = selectOptions,
       _setCheckbox = setCheckbox,
       _selectRadio = selectRadio,
       _pressKey = pressKey,
       _setFileInputFiles = setFileInputFiles,
       _close = close;

  final Future<String> Function(String url) _navigate;
  final Future<String> Function()? _home;
  final Future<String> Function() _source;
  final Future<Map<String, Object?>> Function() _dom;
  final Future<Map<String, Object?>> Function()? _portalEntries;
  final Future<Map<String, Object?>> Function(int limit, bool includeValues)? _snapshot;
  final Future<List<int>> Function() _screenshot;
  final Future<BrowserHistoryState> Function()? _historyState;
  final Future<bool> Function() _back;
  final Future<bool> Function() _forward;
  final Future<bool> Function() _reload;
  final Future<Object?> Function(String script) _evaluate;
  final Future<Object?> Function(String selector) _click;
  final Future<Object?> Function(String label)? _clickText;
  final Future<Object?> Function(String label, String value)? _fillText;
  final Future<Object?> Function(String label, String option)? _selectOption;
  final Future<Object?> Function(String label, List<String> options)? _selectOptions;
  final Future<Object?> Function(String label, bool checked)? _setCheckbox;
  final Future<Object?> Function(String label)? _selectRadio;
  final Future<void> Function(String key)? _pressKey;
  final Future<Object?> Function(String selector, List<String> files)? _setFileInputFiles;
  final Future<void> Function() _close;

  /// Whether startup explicitly allowed page evaluation and clicks.
  final bool allowActions;

  /// Consumes JSONL requests until a close operation or input EOF.
  Future<void> run(Stream<String> input, StringSink out) async {
    await for (final line in input) {
      if (await _handleLine(line, out)) break;
    }
  }

  /// Returns true when this request asks the protocol to stop consuming input.
  Future<bool> _handleLine(String line, StringSink out) async {
    Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      _write(
        out,
        _errorEnvelope(
          null,
          'invalid_json',
          'Input line must be a JSON object.',
        ),
      );
      return false;
    }

    if (decoded is! Map) {
      _write(
        out,
        _errorEnvelope(
          null,
          'invalid_request',
          'Request must be a JSON object.',
        ),
      );
      return false;
    }

    final request = Map<String, Object?>.from(decoded);
    final rawOp = request['op'];
    final op = rawOp is String ? rawOp : null;
    try {
      if (op == null || op.isEmpty) {
        throw const _ProtocolError(
          'invalid_request',
          'Request requires a non-empty string "op".',
        );
      }
      final data = await _dispatch(op, request);
      _write(out, {'ok': true, 'op': op, 'data': data});
    } on _ProtocolError catch (error) {
      _write(out, _errorEnvelope(op, error.code, error.message));
    } catch (_) {
      // Do not serialize browser/session exception text: page data and driver
      // diagnostics can contain sensitive content or implementation details.
      _write(
        out,
        _errorEnvelope(
          op,
          'session_error',
          'Browser session operation failed.',
        ),
      );
    }
    return op == 'close';
  }

  Future<Object?> _dispatch(String op, Map<String, Object?> request) async {
    switch (op) {
      case 'navigate':
        final url = _requiredString(request, op, 'url', nonEmpty: true);
        return _sessionCall(() => _navigate(url));
      case 'home' when _home != null:
        if (request.length != 1) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "home" takes no arguments.',
          );
        }
        return _sessionCall(_home);
      case 'source':
        return _sessionCall(_source);
      case 'dom':
        return _sessionCall(_dom);
      case 'portal-entries' when _portalEntries != null:
        if (request.length != 1) {
          throw const _ProtocolError('invalid_request', 'Operation "portal-entries" takes no arguments.');
        }
        return _sessionCall(_portalEntries);
      case 'snapshot' when _snapshot != null:
        if (request.keys.any((key) => !const {'op', 'limit', 'includeValues'}.contains(key))) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "snapshot" accepts optional "limit" and boolean "includeValues".',
          );
        }
        final rawLimit = request['limit'] ?? 200;
        if (rawLimit is! int || rawLimit < 1 || rawLimit > 500) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "snapshot" requires an integer "limit" within 1..500.',
          );
        }
        final includeValues = request.containsKey('includeValues')
            ? request['includeValues']
            : false;
        if (includeValues is! bool) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "snapshot" requires a boolean "includeValues".',
          );
        }
        return _sessionCall(() => _snapshot(rawLimit, includeValues));
      case 'history-state' when _historyState != null:
        if (request.length != 1) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "history-state" takes no arguments.',
          );
        }
        return _sessionCall(() async {
          final state = await _historyState();
          return {
            'canGoBack': state.canGoBack,
            'canGoForward': state.canGoForward,
          };
        });
      case 'back':
        return _sessionCall(_back);
      case 'forward':
        return _sessionCall(_forward);
      case 'reload':
        return _sessionCall(_reload);
      case 'screenshot':
        final path = _requiredString(request, op, 'path', nonEmpty: true);
        final result = await _sessionCall(() async => _screenshot());
        if (result is! List<int>) {
          throw const _ProtocolError(
            'screenshot_unavailable',
            'Browser returned an invalid screenshot.',
          );
        }
        final bytes = result;
        return _saveScreenshot(path, bytes);
      case 'eval':
        final script = _requiredString(request, op, 'script');
        _requireActions();
        return _sessionCall(() => _evaluate(script));
      case 'click':
        final selector = _requiredString(
          request,
          op,
          'selector',
          nonEmpty: true,
        );
        _requireActions();
        return _sessionCall(() => _click(selector));
      case 'scroll':
        if (request.keys.any(
          (key) => !const {'op', 'deltaX', 'deltaY', 'selector'}.contains(key),
        )) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "scroll" accepts only "deltaX", "deltaY" and "selector".',
          );
        }
        final deltaX = _scrollDelta(request, 'deltaX');
        final deltaY = _scrollDelta(request, 'deltaY');
        if (deltaX == 0 && deltaY == 0) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "scroll" requires a non-zero delta.',
          );
        }
        final rawSelector = request['selector'];
        if (request.containsKey('selector') &&
            (rawSelector is! String ||
                rawSelector.trim().isEmpty ||
                rawSelector.length > 500)) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "scroll" requires a non-empty CSS selector of at most 500 characters.',
          );
        }
        _requireActions();
        final script = _scrollScript(
          deltaX: deltaX,
          deltaY: deltaY,
          selector: rawSelector as String?,
        );
        return _sessionCall(() => _evaluate(script));
      case 'click-text' when _clickText != null:
        if (request.length != 2) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "click-text" requires only "op" and "label".',
          );
        }
        final label = _requiredString(request, op, 'label', nonEmpty: true);
        _requireActions();
        return _sessionCall(() => _clickText(label));
      case 'fill-text' when _fillText != null:
        if (request.length != 3) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "fill-text" requires only "op", "label" and "value".',
          );
        }
        final label = _requiredString(request, op, 'label', nonEmpty: true);
        final value = _requiredString(request, op, 'value');
        _requireActions();
        return _sessionCall(() => _fillText(label, value));
      case 'select-option' when _selectOption != null:
        if (request.length != 3) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "select-option" requires only "op", "label" and "option".',
          );
        }
        final label = _requiredString(request, op, 'label', nonEmpty: true);
        final option = _requiredString(request, op, 'option', nonEmpty: true);
        _requireActions();
        return _sessionCall(() => _selectOption(label, option));
      case 'select-options' when _selectOptions != null:
        if (request.length != 3 || request['options'] is! List ||
            (request['options'] as List).length > 200 ||
            (request['options'] as List).any(
              (value) => value is! String || value.trim().isEmpty,
            )) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "select-options" requires only "op", "label" and a string-list "options".',
          );
        }
        final label = _requiredString(request, op, 'label', nonEmpty: true);
        final options = (request['options'] as List).cast<String>();
        if (options.map((value) => value.replaceAll(RegExp(r'\s+'), ' ').trim()).toSet().length != options.length) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "select-options" does not accept duplicate option labels.',
          );
        }
        _requireActions();
        return _sessionCall(() => _selectOptions(label, options));
      case 'set-checkbox' when _setCheckbox != null:
        if (request.length != 3) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "set-checkbox" requires only "op", "label" and "checked".',
          );
        }
        final label = _requiredString(request, op, 'label', nonEmpty: true);
        final checked = request['checked'];
        if (checked is! bool) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "set-checkbox" requires a boolean "checked".',
          );
        }
        _requireActions();
        return _sessionCall(() => _setCheckbox(label, checked));
      case 'select-radio' when _selectRadio != null:
        if (request.length != 2) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "select-radio" requires only "op" and "label".',
          );
        }
        final label = _requiredString(request, op, 'label', nonEmpty: true);
        _requireActions();
        return _sessionCall(() => _selectRadio(label));
      case 'press-key' when _pressKey != null:
        if (request.length != 2) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "press-key" requires only "op" and "key".',
          );
        }
        final key = _requiredString(request, op, 'key', nonEmpty: true);
        if (!CdpPageKeyboard.supports(key)) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "press-key" requires a supported key name.',
          );
        }
        _requireActions();
        await _sessionCall(() async {
          await _pressKey(key);
          return true;
        });
        return {'ok': true};
      case 'set-file-input' when _setFileInputFiles != null:
        if (request.length != 3 || request['files'] is! List) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "set-file-input" requires only "op", "selector" and "files".',
          );
        }
        final selector = _requiredString(request, op, 'selector', nonEmpty: true);
        final rawFiles = request['files'] as List;
        if (selector.length > 500 || rawFiles.isEmpty || rawFiles.length > 20 ||
            rawFiles.any((value) => value is! String || value.trim().isEmpty || value.length > 4096)) {
          throw const _ProtocolError(
            'invalid_request',
            'Operation "set-file-input" requires a selector up to 500 characters and 1..20 file paths.',
          );
        }
        _requireActions();
        return _sessionCall(() => _setFileInputFiles(selector, rawFiles.cast<String>()));
      case 'close':
        await _sessionCall(_close);
        return null;
      default:
        throw _ProtocolError(
          'unknown_operation',
          'Unknown browser operation "$op".',
        );
    }
  }

  String _requiredString(
    Map<String, Object?> request,
    String op,
    String key, {
    bool nonEmpty = false,
  }) {
    final value = request[key];
    if (value is String && (!nonEmpty || value.trim().isNotEmpty)) {
      return value;
    }
    final requirement = nonEmpty ? 'a non-empty string' : 'a string';
    throw _ProtocolError(
      'invalid_request',
      'Operation "$op" requires $requirement "$key".',
    );
  }

  double _scrollDelta(Map<String, Object?> request, String key) {
    if (!request.containsKey(key)) return 0;
    final value = request[key];
    if (value is! num || !value.isFinite || value.abs() > 2000) {
      throw _ProtocolError(
        'invalid_request',
        'Operation "scroll" requires numeric deltas within -2000..2000.',
      );
    }
    return value.toDouble();
  }

  String _scrollScript({
    required double deltaX,
    required double deltaY,
    required String? selector,
  }) {
    final target = selector == null
        ? 'window'
        : 'document.querySelector(${jsonEncode(selector)})';
    return '''(() => {
      const target = $target;
      if (!target) return {ok:false,error:"not_found"};
      target.scrollBy({left:${jsonEncode(deltaX)},top:${jsonEncode(deltaY)},behavior:"instant"});
      const root = target === window ? (document.scrollingElement || document.documentElement) : target;
      return {
        ok:true,
        scrollLeft:target === window ? window.scrollX : root.scrollLeft,
        scrollTop:target === window ? window.scrollY : root.scrollTop,
        maxScrollLeft:target === window ? Math.max(0, root.scrollWidth - innerWidth) : Math.max(0, root.scrollWidth - root.clientWidth),
        maxScrollTop:target === window ? Math.max(0, root.scrollHeight - innerHeight) : Math.max(0, root.scrollHeight - root.clientHeight)
      };
    })()''';
  }

  void _requireActions() {
    if (!allowActions) {
      throw const _ProtocolError(
        'action_not_allowed',
        'Browser actions require --allow-actions.',
      );
    }
  }

  Future<Object?> _sessionCall(Future<Object?> Function() action) async {
    try {
      return await action();
    } catch (_) {
      throw const _ProtocolError(
        'session_error',
        'Browser session operation failed.',
      );
    }
  }

  Future<Map<String, Object?>> _saveScreenshot(
    String path,
    List<int> bytes,
  ) async {
    if (bytes.isEmpty) {
      throw const _ProtocolError(
        'screenshot_unavailable',
        'Browser returned an empty screenshot.',
      );
    }
    final file = File(path);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const _ProtocolError(
        'output_exists',
        'Screenshot path already exists; existing data was preserved.',
      );
    }
    var created = false;
    try {
      await file.parent.create(recursive: true);
      await file.create(exclusive: true);
      created = true;
      await file.writeAsBytes(bytes, flush: true);
    } on FileSystemException {
      if (created) {
        try {
          await file.delete();
        } on FileSystemException {
          // Keep the write error stable and never remove a path we did not create.
        }
      }
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const _ProtocolError(
          'output_exists',
          'Screenshot path already exists; existing data was preserved.',
        );
      }
      throw const _ProtocolError(
        'output_failed',
        'Could not create the screenshot file.',
      );
    }
    return {
      'path': file.absolute.path,
      'format': 'png',
      'sizeInBytes': bytes.length,
    };
  }

  void _write(StringSink out, Map<String, Object?> envelope) {
    out.writeln(jsonEncode(envelope));
  }

  Map<String, Object?> _errorEnvelope(
    String? op,
    String code,
    String message,
  ) => {
    'ok': false,
    'op': op,
    'error': {'code': code, 'message': message},
  };
}

/// Compatibility name retained for the original ehall browser command.
typedef EhallBrowserJsonlProtocol = BrowserJsonlProtocol;

class _ProtocolError extends AppException {
  const _ProtocolError(this.code, super.message);

  final String code;
}
