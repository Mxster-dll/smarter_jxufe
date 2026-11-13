import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

/// 智慧江财当前 `/proxy/interface/api` 网关的短效认证。
///
/// 官方 JSSDK 对每个业务接口请求执行 guard handshake，再附 HMAC-MD5
/// 请求签名和 bearer token。旧 App 直接访问 `/interface/api/interface`
/// 会在 Nginx 层收到 401。
class LeaveApiGuardInterceptor extends Interceptor {
  LeaveApiGuardInterceptor(this._dio);

  static const _host = 'https://wxcourse.jxufe.edu.cn';
  static const _appId = '1617072114687';
  static const _referer =
      'https://servicewechat.com/wx70c0beda0bb7b021/143/page-frame.html';

  final Dio _dio;
  String? _platformGuid;
  String? _platformUserId;
  String? _accessToken;
  DateTime? _tokenExpiresAt;
  Future<String>? _platformUserIdPending;
  Future<String>? _accessTokenPending;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final uri = options.uri;
    if (uri.host != Uri.parse(_host).host ||
        !uri.path.contains('/interface/api/interface/')) {
      handler.next(options);
      return;
    }

    try {
      final body = _map(options.data);
      final guid = body['username']?.toString().trim() ?? '';
      if (guid.isEmpty) throw StateError('请假请求缺少平台标识');
      if (_platformGuid != guid) {
        _platformGuid = guid;
        _platformUserId = null;
        _accessToken = null;
        _tokenExpiresAt = null;
      }
      final userId = await _userId();
      final token = await _token(userId);
      final guard = await _guardKey();
      final canonical = _canonical(body);
      final signature = Hmac(
        md5,
        utf8.encode(guard.signKey),
      ).convert(utf8.encode(canonical)).toString().toUpperCase();

      options.path = uri
          .replace(
            path: uri.path.replaceFirst(
              '/interface/api/',
              '/proxy/interface/api/',
            ),
          )
          .toString();
      options.headers['X-Key-Id'] = guard.keyId;
      options.headers['X-Sign'] = signature;
      options.headers['Authorization'] = 'Bearer $token';
      handler.next(options);
    } catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          stackTrace: stackTrace,
          message: '请假接口授权失败',
        ),
      );
    }
  }

  Future<String> _userId() async {
    final existing = _platformUserId;
    if (existing != null) return existing;
    final pending = _platformUserIdPending;
    if (pending != null) return pending;
    final request = _loadUserId();
    _platformUserIdPending = request;
    try {
      return await request;
    } finally {
      _platformUserIdPending = null;
    }
  }

  Future<String> _loadUserId() async {
    final response = await _dio.get<dynamic>(
      '$_host/platForm/api/littleProgram/application/checkAppAuth',
      queryParameters: <String, dynamic>{
        'appid': _appId,
        'platformUsername': await _guid(),
      },
      options: Options(headers: <String, dynamic>{'Referer': _referer}),
    );
    final data = _map(response.data);
    if (!_success(data['code'], expected: 200)) {
      throw StateError('平台用户授权查询失败');
    }
    final result = _map(data['result']);
    final userId = result['username']?.toString() ?? '';
    if (userId.isEmpty) throw StateError('平台用户授权信息缺失');
    _platformUserId = userId;
    return userId;
  }

  Future<String> _guid() async {
    final guid = _platformGuid?.trim() ?? '';
    if (guid.isEmpty) throw StateError('未配置平台标识（GUID）');
    return guid;
  }

  Future<String> _token(String userId) async {
    final existing = _accessToken;
    final expiry = _tokenExpiresAt;
    if (existing != null &&
        expiry != null &&
        expiry.isAfter(DateTime.now().add(const Duration(seconds: 15)))) {
      return existing;
    }
    final pending = _accessTokenPending;
    if (pending != null) return pending;
    final request = _loadToken(userId);
    _accessTokenPending = request;
    try {
      return await request;
    } finally {
      _accessTokenPending = null;
    }
  }

  Future<String> _loadToken(String userId) async {
    final response = await _dio.post<dynamic>(
      '$_host/proxy/interface/api/auth/token',
      data: const <String, dynamic>{},
      options: Options(
        headers: <String, dynamic>{'userId': userId, 'Referer': _referer},
      ),
    );
    final data = _map(response.data);
    if (!_success(data['code'], expected: 1)) {
      throw StateError('平台业务令牌获取失败');
    }
    final result = _map(data['result']);
    final token = result['access_token']?.toString() ?? '';
    if (token.isEmpty) throw StateError('平台业务令牌缺失');
    final seconds =
        int.tryParse(result['expires_in']?.toString() ?? '') ?? 7200;
    _accessToken = token;
    _tokenExpiresAt = DateTime.now().add(
      Duration(seconds: seconds > 30 ? seconds - 30 : seconds),
    );
    return token;
  }

  Future<_LeaveGuardKey> _guardKey() async {
    final response = await _dio.post<dynamic>(
      '$_host/proxy/interface/api/guard/handshake',
      data: const <String, dynamic>{},
      options: Options(headers: <String, dynamic>{'Referer': _referer}),
    );
    final data = _map(response.data);
    if (!_success(data['code'], expected: 1)) {
      throw StateError('平台接口签名握手失败');
    }
    final keyId = data['keyId']?.toString() ?? '';
    final signKey = data['signKey']?.toString() ?? '';
    if (keyId.isEmpty || signKey.isEmpty) {
      throw StateError('平台接口签名密钥缺失');
    }
    return _LeaveGuardKey(keyId: keyId, signKey: signKey);
  }

  String _canonical(Map<String, dynamic> values) =>
      (values.keys.toList()..sort())
          .map((key) => '$key=${_canonicalValue(values[key])}')
          .join('&');

  String _canonicalValue(dynamic value) {
    if (value == null) return '';
    if (value is List) {
      return '[${value.map(_canonicalValue).join(',')}]';
    }
    if (value is Map) {
      final nested = value.map(
        (key, nestedValue) => MapEntry('$key', nestedValue),
      );
      return '{${_canonical(nested)}}';
    }
    return value.toString();
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is! Map) throw const FormatException('平台接口响应格式异常');
    return value.map((key, entry) => MapEntry(key.toString(), entry));
  }

  bool _success(dynamic value, {required int expected}) =>
      value == expected || value?.toString() == '$expected';
}

class _LeaveGuardKey {
  const _LeaveGuardKey({required this.keyId, required this.signKey});

  final String keyId;
  final String signKey;
}
