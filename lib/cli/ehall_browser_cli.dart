/// JSON Lines protocol for the headless ehall browser session.
///
/// The session is supplied as method tear-offs so this transport layer stays
/// independent of browser startup and lifecycle policy. Its callbacks match
/// the expected EhallBrowserSession public operations.
library;

import 'dart:convert';

import 'package:smarter_jxufe/core/errors/app_exception.dart';

/// Processes one JSON request per input line and emits one JSON envelope per
/// request line.
///
/// The caller owns session startup and must explicitly provide the startup
/// allowActions setting. When false, eval and click are rejected before
/// their callbacks are invoked.
class EhallBrowserJsonlProtocol {
  EhallBrowserJsonlProtocol({
    required Future<String> Function(String url) navigate,
    required Future<String> Function() source,
    required Future<Map<String, Object?>> Function() dom,
    required Future<Object?> Function(String script) evaluate,
    required Future<Object?> Function(String selector) click,
    required Future<void> Function() close,
    required this.allowActions,
  }) : _navigate = navigate,
       _source = source,
       _dom = dom,
       _evaluate = evaluate,
       _click = click,
       _close = close;

  final Future<String> Function(String url) _navigate;
  final Future<String> Function() _source;
  final Future<Map<String, Object?>> Function() _dom;
  final Future<Object?> Function(String script) _evaluate;
  final Future<Object?> Function(String selector) _click;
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
      case 'source':
        return _sessionCall(_source);
      case 'dom':
        return _sessionCall(_dom);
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

class _ProtocolError extends AppException {
  const _ProtocolError(this.code, super.message);

  final String code;
}
