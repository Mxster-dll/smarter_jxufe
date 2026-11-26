import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/ehall/data/ehall_http_client.dart';

void main() {
  test('authenticated request returns the page after ehall SSO redirects', () async {
    final adapter = _QueueAdapter([
      _response(302, headers: {'location': ['https://ssl.jxufe.edu.cn/cas/login']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/loginSuccess']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/new/index.html']}, setCookie: ['CASTGC=portal-ticket; Path=/']),
      _response(200, body: '<html>portal</html>'),
      _response(200, body: '<html>requested</html>'),
    ]);
    final client = EhallHttpClient(Dio()..httpClientAdapter = adapter);

    final response = await client.request(
      'http://ehall.jxufe.edu.cn/new/index.html',
      tgc: 'private-tgc',
      maxBodyBytes: 1024,
    );

    expect(response.statusCode, 200);
    expect(response.body, '<html>requested</html>');
    expect(adapter.requests[0].uri.host, 'ehall.jxufe.edu.cn');
    expect(adapter.requests[1].headers['cookie'], contains('TGC=private-tgc'));
    expect(adapter.requests[3].headers['cookie'], contains('CASTGC=portal-ticket'));
    expect(adapter.requests.last.headers['cookie'], contains('CASTGC=portal-ticket'));
    expect(adapter.requests.last.headers['cookie'], isNot(contains('private-tgc')));
  });

  test('rejects targets outside the supported ehall and CAS hosts', () async {
    final client = EhallHttpClient(Dio());
    await expectLater(
      client.request('https://example.com/', tgc: 'private-tgc'),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects auth endpoints, including a trailing slash, and nonstandard ports', () {
    expect(
      EhallHttpClient.parseTarget(
        'http://ehall.jxufe.edu.cn/amp-auth-adapter/login/',
      ),
      isNull,
    );
    expect(
      EhallHttpClient.parseTarget('http://ehall.jxufe.edu.cn:8080/new/index.html'),
      isNull,
    );
  });

  test('keeps business HTTP errors and filters credentials from response metadata', () async {
    final adapter = _QueueAdapter([
      _response(302, headers: {'location': ['https://ssl.jxufe.edu.cn/cas/login']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/loginSuccess']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/new/index.html']}, setCookie: ['CASTGC=portal-ticket; Path=/']),
      _response(200, body: '<html>portal</html>'),
      _response(
        500,
        body: 'business failure',
        headers: {'set-cookie': ['session=private'], 'location': ['https://evil.example/']},
      ),
    ]);
    final client = EhallHttpClient(Dio()..httpClientAdapter = adapter);

    final response = await client.request(
      'http://ehall.jxufe.edu.cn/api/data?ticket=secret&view=1',
      tgc: 'private-tgc',
    );

    expect(response.statusCode, 500);
    expect(response.body, 'business failure');
    expect(response.url, contains('view=1'));
    expect(response.url, isNot(contains('secret')));
    expect(response.headers.keys, isNot(contains('set-cookie')));
    expect(response.headers.keys, isNot(contains('location')));
  });

  test('does not send a same-origin business redirect to another host', () async {
    final adapter = _QueueAdapter([
      _response(302, headers: {'location': ['https://ssl.jxufe.edu.cn/cas/login']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/loginSuccess']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/new/index.html']}, setCookie: ['CASTGC=portal-ticket; Path=/']),
      _response(200, body: '<html>portal</html>'),
      _response(302, headers: {'location': ['https://evil.example/steal']}),
    ]);
    final client = EhallHttpClient(Dio()..httpClientAdapter = adapter);

    await expectLater(
      client.request('http://ehall.jxufe.edu.cn/api/data', tgc: 'private-tgc'),
      throwsA(isA<EhallRedirectException>()),
    );
    expect(adapter.requests, hasLength(5));
    expect(adapter.requests.every((r) => r.uri.host != 'evil.example'), isTrue);
  });

  test('truncates response body at the requested UTF-8 byte limit', () async {
    final adapter = _QueueAdapter([
      _response(302, headers: {'location': ['https://ssl.jxufe.edu.cn/cas/login']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/loginSuccess']}),
      _response(302, headers: {'location': ['http://ehall.jxufe.edu.cn/new/index.html']}, setCookie: ['CASTGC=portal-ticket; Path=/']),
      _response(200, body: 'ok'),
      _response(200, body: 'abcdef'),
    ]);
    final client = EhallHttpClient(Dio()..httpClientAdapter = adapter);

    final response = await client.request(
      'http://ehall.jxufe.edu.cn/new/index.html',
      tgc: 'private-tgc',
      maxBodyBytes: 3,
    );

    expect(response.body, 'abc');
    expect(response.bodyTruncated, isTrue);
  });
}

class _QueueAdapter implements HttpClientAdapter {
  _QueueAdapter(this.responses);

  final List<ResponseBody> responses;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (responses.isEmpty) throw StateError('No queued response');
    return responses.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _response(
  int status, {
  String body = '',
  Map<String, List<String>> headers = const {},
  List<String> setCookie = const [],
}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    ...headers,
    if (setCookie.isNotEmpty) 'set-cookie': setCookie,
    'content-type': ['text/html; charset=utf-8'],
  },
);
