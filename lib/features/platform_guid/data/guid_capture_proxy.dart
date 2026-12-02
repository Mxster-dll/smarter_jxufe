import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 纯 Dart HTTPS 中间人代理（零外部依赖）。
///
/// 用途：捕获微信小程序「智慧江财」与 wxcourse.jxufe.* 通信时请求里携带的
/// 平台用户标识（platformUsername=GUID），供 App 内「获取平台标识」使用。
///
/// 工作原理（利用 dart:io 自带的 `SecureSocket.secureServer`，无需 mitmproxy）：
///  1. 本地起普通 HTTP 代理端口，接收客户端的 `CONNECT host:443`；
///  2. 命中目标域（wxcourse.jxufe.edu.cn / wxcourse.jxufe.cn）时：
///     a. 以客户端身份连接真实服务器（SecureSocket.connect，验证真证书）；
///     b. 暂停 CONNECT 头读取订阅，用 `SecureSocket.secureServer` 就地把
///        当前连接升级成 TLS 服务端（证书来自构造时注入的 [tlsContext]）；
///     c. 得到解密后的明文连接，与真实服务器连接双向转发，并在
///        转发字节流中扫描 platformUsername=GUID；
///  3. 其余域名直接 TCP 隧道透传（不解密）。
///
/// 实现约束：dart 的 Socket 是单订阅流 —— 每个连接只 listen 一次，头部
/// （CONNECT 请求）解析与后续数据转发在同一个监听里完成。
class GuidCaptureProxy {
  GuidCaptureProxy({
    required SecurityContext tlsContext,
    this.listenPort = 8899,
    Set<String>? targetHosts,
  })  : _tlsContext = tlsContext,
        _targetHosts = targetHosts ?? defaultTargetHosts;

  static const Set<String> defaultTargetHosts = {
    'wxcourse.jxufe.edu.cn',
    'wxcourse.jxufe.cn',
  };

  final SecurityContext _tlsContext;
  final int listenPort;
  final Set<String> _targetHosts;

  ServerSocket? _server;
  final Set<Socket> _live = <Socket>{};
  bool _captured = false;
  bool _stopping = false;

  /// 捕获到 platformUsername（GUID）时回调一次。
  GuidCapturedCallback? onGuid;

  int? get port => _server?.port;

  Future<void> start() async {
    if (_server != null) return;
    _captured = false;
    _stopping = false;
    _server = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      listenPort,
    );
    _server!.listen(_onConn, onError: (_) {});
  }

  Future<void> stop() async {
    await stopListening();
    await finishStop();
  }

  /// 停止接收新连接，但继续转发已建立的请求。
  Future<void> stopListening() async {
    final srv = _server;
    _server = null;
    try {
      await srv?.close();
    } catch (_) {
      // 停止阶段尽力而为：监听套接字关不掉也无所谓（引用已置空，端口随进程回收）。
    }
  }

  /// 给命中的当前请求一点时间收完响应，再关闭全部连接。
  Future<void> finishStop({Duration drain = Duration.zero}) async {
    if (drain > Duration.zero) await Future<void>.delayed(drain);
    _stopping = true;
    for (final s in List<Socket>.of(_live)) {
      try {
        s.destroy();
      } catch (_) {
        // 同一个道理：单条连接销毁失败不影响其余连接与整体拆除。
      }
    }
    _live.clear();
  }

  // ------------------------------------------------------------------
  // 连接处理（单订阅）
  // ------------------------------------------------------------------

  bool _isTarget(String host) {
    final h = host.toLowerCase();
    if (_targetHosts.contains(h)) return true;
    return _targetHosts.any(
      (t) => t.startsWith('*.') && h.endsWith(t.substring(1)),
    );
  }

  Future<void> _onConn(Socket client) async {
    _live.add(client);
    final headBytes = <int>[];
    var headParsed = false;
    final outbox = <List<int>>[];
    bool sinkSet = false;
    void Function(List<int>)? sink;
    StreamSubscription<List<int>>? subscription;

    // 把数据转发到已建立的目标（目标就绪前排入 outbox）。
    void send(List<int> data) {
      if (sinkSet) {
        try {
          sink!(data);
        } catch (_) {
          // 抓包代理是**尽力而为的旁路**：目标 socket 断了就丢掉这一段，
          // 绝不能把异常抛回 App 的正常请求路径（那会为了抓包把功能弄坏）。
        }
      } else {
        outbox.add(data);
      }
    }

    subscription = client.listen(
      (data) {
        if (!headParsed) {
          headBytes.addAll(data);
          final text = latin1.decode(headBytes, allowInvalid: true);
          final end = text.indexOf('\r\n\r\n');
          if (end >= 0) {
            headParsed = true;
            // SecureSocket.secureServer 会接管这条 Socket。先暂停当前订阅，
            // 避免 CONNECT 后紧随其后的 TLS ClientHello 被旧回调吃掉。
            final sub = subscription!;
            sub.pause();
            final trailing = headBytes.sublist(end + 4);
            unawaited(_handleConnect(client, text, trailing, sub, send, (s) {
              sink = s;
              sinkSet = true;
              for (final o in outbox) {
                try {
                  s(o);
                } catch (_) {
                  // 目标就绪后补发积压数据：某一段发不出去就跳过，
                  // 不能让一段坏数据把整条连接卡死（同一「尽力而为」口径）。
                }
              }
              outbox.clear();
            }));
          } else if (headBytes.length > 65536) {
            // CONNECT 头异常大，直接拒绝，避免无限积压。
            client.destroy();
          }
        } else {
          send(data);
        }
      },
      onDone: () => client.destroy(),
      onError: (_) => client.destroy(),
      cancelOnError: true,
    );
  }

  /// 解析 CONNECT 并按其目标分派（tunnel / MITM）。
  Future<void> _handleConnect(
    Socket client,
    String headText,
    List<int> trailing,
    StreamSubscription<List<int>> clientSub,
    void Function(List<int>) send,
    void Function(void Function(List<int>)) establish,
  ) async {
    final lines = const LineSplitter().convert(headText);
    final first = lines.isEmpty ? '' : lines.first;
    final parts = first.split(' ');
    if (parts.length < 3 || parts[0].toUpperCase() != 'CONNECT') {
      client.destroy();
      return;
    }
    final authority = parts[1];
    final colon = authority.lastIndexOf(':');
    final host = colon > 0 ? authority.substring(0, colon) : authority;
    final port =
        colon > 0 ? int.tryParse(authority.substring(colon + 1)) ?? 443 : 443;

    if (_isTarget(host)) {
      await _mitm(client, host, port, trailing);
    } else {
      await _tunnel(client, host, port, trailing, clientSub, establish);
    }
  }

  // ------------------------------------------------------------------
  // 非目标域：纯隧道透传
  // ------------------------------------------------------------------

  Future<void> _tunnel(
    Socket client,
    String host,
    int port,
    List<int> trailing,
    StreamSubscription<List<int>> clientSub,
    void Function(void Function(List<int>)) establish,
  ) async {
    Socket up;
    try {
      up = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 10),
      );
    } catch (_) {
      client.destroy();
      return;
    }
    _live.add(up);
    client.write('HTTP/1.1 200 Connection established\r\n\r\n');
    establish((d) => up.add(d));
    clientSub.resume();
    if (trailing.isNotEmpty) {
      try {
        up.add(trailing);
      } catch (_) {
        client.destroy();
      }
    }
    up.listen(
      (d) => client.add(d),
      onDone: () => client.destroy(),
      onError: (_) => client.destroy(),
      cancelOnError: true,
    );
  }

  // ------------------------------------------------------------------
  // 目标域：MITM
  // ------------------------------------------------------------------

  Future<void> _mitm(
    Socket client,
    String host,
    int port,
    List<int> trailing,
  ) async {
    SecureSocket up;
    try {
      up = await SecureSocket.connect(
        host,
        port,
        timeout: const Duration(seconds: 12),
      );
    } catch (_) {
      client.destroy();
      return;
    }
    _live.add(up);

    // 就地把客户端 Socket 升级成 TLS 服务端。相比“再起回环端口、把字节
    // 来回泵一遍”，这条路径少两份流和一次握手竞态，微信的 ClientHello
    // 直接由当前连接处理。
    client.write('HTTP/1.1 200 Connection established\r\n\r\n');
    SecureSocket down;
    try {
      down = await SecureSocket.secureServer(
        client,
        _tlsContext,
        bufferedData: trailing.isEmpty ? null : trailing,
      );
    } catch (_) {
      up.destroy();
      client.destroy();
      return;
    }
    _live.add(down);

    // 明文应用层：down(微信侧解密) <-> up(真实服务器)，下行扫描。
    final scanBuf = BytesBuilder(copy: false);
    down.listen(
      (data) {
        if (_stopping) return;
        if (!_captured) {
          scanBuf.add(data);
          _scan(scanBuf);
        }
        up.add(data);
      },
      onDone: () => up.destroy(),
      onError: (_) => up.destroy(),
      cancelOnError: true,
    );
    up.listen(
      (data) {
        if (_stopping) return;
        try {
          down.add(data);
        } catch (_) {
          // 上行（目标 → App）转发失败：对端已断，丢掉这一段，
          // 拆除交给下面 onDone / onError 的 destroy。
        }
      },
      onDone: () => down.destroy(),
      onError: (_) => down.destroy(),
      cancelOnError: true,
    );
  }

  // ------------------------------------------------------------------
  // 扫描
  // ------------------------------------------------------------------

  static final RegExp _guidRe = RegExp(
    r'platformUsername=([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}'
    r'-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})',
  );

  /// 在累积字节中扫描 platformUsername=GUID；命中触发 [onGuid]。
  void _scan(BytesBuilder buf) {
    var bytes = buf.toBytes();
    if (bytes.length > 65536) {
      final keep = bytes.sublist(bytes.length - 16384);
      buf.clear();
      buf.add(keep);
      bytes = keep;
    }
    final text = latin1.decode(bytes, allowInvalid: true);
    final m = _guidRe.firstMatch(text);
    if (m == null) return;
    _captured = true;
    final guid = m.group(1)!;
    onGuid?.call(guid);
  }
}

/// 捕获回调。
typedef GuidCapturedCallback = void Function(String guid);
