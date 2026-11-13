import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/leave/data/leave_api_guard_interceptor.dart';

class _GuardAdapter implements HttpClientAdapter {
  final List<RequestOptions> calls = <RequestOptions>[];
  var handshakeCount = 0;
  var tokenCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    final path = options.uri.path;
    if (path.endsWith('/platForm/api/littleProgram/application/checkAppAuth')) {
      return _json(<String, dynamic>{
        'code': 200,
        'result': <String, dynamic>{'username': 'synthetic-platform-user'},
      });
    }
    if (path.endsWith('/proxy/interface/api/auth/token')) {
      tokenCount++;
      expect(options.headers['userId'], 'synthetic-platform-user');
      return _json(<String, dynamic>{
        'code': 1,
        'result': <String, dynamic>{
          'access_token': 'synthetic-access-token',
          'expires_in': 3600,
        },
      });
    }
    if (path.endsWith('/proxy/interface/api/guard/handshake')) {
      handshakeCount++;
      return _json(<String, dynamic>{
        'code': 1,
        'keyId': 'synthetic-key-id',
        'signKey': 'synthetic-sign-key',
        'expireAt': 1,
      });
    }
    if (path.endsWith(
      '/proxy/interface/api/interface/verifyInitiationPermission',
    )) {
      final body = Map<String, dynamic>.from(options.data as Map);
      final canonical = (body.keys.toList()..sort())
          .map((key) => '$key=${body[key] ?? ''}')
          .join('&');
      final signature = Hmac(
        md5,
        utf8.encode('synthetic-sign-key'),
      ).convert(utf8.encode(canonical)).toString().toUpperCase();
      expect(options.headers['X-Key-Id'], 'synthetic-key-id');
      expect(options.headers['X-Sign'], signature);
      expect(options.headers['Authorization'], 'Bearer synthetic-access-token');
      return _json(<String, dynamic>{
        'code': 1,
        'result': <String, dynamic>{'statusCode': 200, 'message': ''},
      });
    }

    return ResponseBody.fromString(
      '<html><title>401 Authorization Required</title></html>',
      401,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['text/html'],
      },
    );
  }

  ResponseBody _json(Map<String, dynamic> value) => ResponseBody.fromString(
    jsonEncode(value),
    200,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'old direct route would 401; interceptor uses proxy token and per-request guard',
    () async {
      final adapter = _GuardAdapter();
      final guardedDio = Dio()..httpClientAdapter = adapter;
      guardedDio.interceptors.add(LeaveApiGuardInterceptor(guardedDio));
      final body = <String, dynamic>{
        'appid': '1617072114687',
        'username': 'synthetic-guid',
        'bn_timestamp': 1700000000000,
        'bn_nonce': '0123456789abcd',
        'bn_sign': 'A' * 32,
        'forwardUrl': '/management/processLibrary/isHaveProcessPrivilege.htm',
        'optionalField': null,
      };

      final first = await guardedDio.post<dynamic>(
        'https://wxcourse.jxufe.edu.cn/interface/api/interface/verifyInitiationPermission',
        data: body,
      );
      final second = await guardedDio.post<dynamic>(
        'https://wxcourse.jxufe.edu.cn/interface/api/interface/verifyInitiationPermission',
        data: body,
      );

      expect(first.data['result']['statusCode'], 200);
      expect(second.data['result']['statusCode'], 200);
      expect(
        adapter.calls.where(
          (call) => call.uri.path.endsWith('/api/guard/handshake'),
        ),
        hasLength(2),
      );
      expect(adapter.tokenCount, 1);
      expect(
        adapter.calls.where(
          (call) => call.uri.path.contains('/proxy/interface/api/interface/'),
        ),
        hasLength(2),
      );
    },
  );
}
