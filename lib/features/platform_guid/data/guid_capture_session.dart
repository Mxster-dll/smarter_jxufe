import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'ca_installer.dart';
import 'guid_capture_capability.dart';
import 'guid_capture_proxy.dart';
import 'system_proxy.dart';

/// 捕获会话阶段。
enum GuidCaptureStage {
  /// 空闲。
  idle,

  /// 准备中（加载证书 / 安装 CA / 启动代理）。
  preparing,

  /// 等待用户去微信操作（代理已就绪）。
  waiting,

  /// 捕获成功。
  success,

  /// 失败 / 超时 / 用户取消。
  stopped,
}

/// App 内一键捕获 GUID 的会话编排。
///
/// 流程：加载内置 MITM 证书 → 首次安装 CA 到系统 Root → 启动纯 Dart 代理 →
/// 开启系统代理 → 引导用户在微信打开智慧江财 → 捕获 platformUsername →
/// 自动收尾（停代理、还原系统代理）。
class GuidCaptureSession extends ChangeNotifier {
  GuidCaptureSession({void Function(String)? onLog, this.onCaptured})
    : _onLog = onLog;

  final void Function(String)? _onLog;
  final void Function(String guid)? onCaptured;

  GuidCaptureStage _stage = GuidCaptureStage.idle;
  String? _capturedGuid;
  String? _error;
  String? _detail;
  GuidCaptureProxy? _proxy;
  SystemProxySnapshot? _prevProxy;
  Timer? _timeout;
  Completer<void> _settled = Completer<void>();
  bool _disposed = false;
  int _generation = 0;
  bool _ownsProxyBackup = false;

  GuidCaptureStage get stage => _stage;
  String? get capturedGuid => _capturedGuid;
  String? get error => _error;

  /// 状态副文本（给 UI 显示）。
  String? get detail => _detail;

  bool get busy =>
      _stage == GuidCaptureStage.preparing ||
      _stage == GuidCaptureStage.waiting;

  void _log(String s) {
    _detail = s;
    _onLog?.call(s);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _isCurrent(int generation) =>
      !_disposed && generation == _generation;

  /// 取消 / 销毁不能只把返回按钮关掉：已经越过的 await 仍会继续。
  /// 每个资源创建点后都用这个闸门复核，并把这一轮已创建的东西收干净。
  Future<bool> _abortIfStale(int generation) async {
    if (_isCurrent(generation)) return false;
    await _teardown();
    return true;
  }

  // ------------------------------------------------------------------
  // 主流程
  // ------------------------------------------------------------------

  /// 开始一键捕获。返回后 UI 通过 [stage] 跟踪进度。
  Future<void> startCapture() async {
    if (_disposed || busy) return;
    final generation = ++_generation;
    _capturedGuid = null;
    _error = null;
    _settled = Completer<void>();
    _stage = GuidCaptureStage.preparing;
    _log('正在准备证书与代理…');
    _notify();

    try {
      final platformName = defaultTargetPlatform.name;
      if (!supportsOneClickGuidCapture(platformName)) {
        await _finish(
          success: false,
          error: oneClickGuidCaptureUnavailableText(platformName),
          generation: generation,
        );
        return;
      }

      final context = await _buildServerContext();
      if (await _abortIfStale(generation)) return;

      // 1) 首次安装 CA 到系统 Root。
      if (!await CaInstaller.isInstalled()) {
        if (await _abortIfStale(generation)) return;
        _log('首次使用，正在把本地证书加入系统信任…');
        final dir = await getTemporaryDirectory();
        if (await _abortIfStale(generation)) return;
        final caFile = '${dir.path}${Platform.pathSeparator}smarter_jxufe_ca.cer';
        final caAsset = await _loadCaptureAsset('assets/capture_certs/ca.cer');
        await File(caFile).writeAsBytes(caAsset.buffer.asUint8List());
        final installed = await CaInstaller.install(caFile);
        if (await _abortIfStale(generation)) return;
        if (!installed) {
          throw StateError('证书安装失败，请检查系统是否允许（首次需要确认一次）');
        }
        _log('证书已加入系统信任。');
      } else {
        _log('本地证书已在系统信任中。');
      }

      // 上次应用被强杀可能还留着指向已不存在随机端口的系统代理。
      await SystemProxy.recoverPreviousCapture();
      if (await _abortIfStale(generation)) return;

      // 2) 启动本地 MITM 代理。
      // 端口交给系统分配，避免固定 8899 被其他开发代理 / 抓包工具占用。
      final proxy = GuidCaptureProxy(tlsContext: context, listenPort: 0);
      _proxy = proxy;
      proxy.onGuid = (guid) => _onGuid(guid, generation);
      await proxy.start();
      if (await _abortIfStale(generation)) return;
      final proxyPort = proxy.port;
      if (proxyPort == null) {
        throw StateError('本地捕获代理启动后没有监听端口');
      }

      // 3) 开启系统代理（记录原状，收尾还原）。
      final prev = await SystemProxy.read();
      if (await _abortIfStale(generation)) return;
      _prevProxy = prev;
      if (!await SystemProxy.persistSnapshot(prev)) {
        _log('无法写入崩溃恢复点，继续捕获；本次正常结束仍会恢复系统代理。');
      } else {
        _ownsProxyBackup = true;
      }
      if (await _abortIfStale(generation)) return;
      final ok = await SystemProxy.enable('127.0.0.1', proxyPort);
      if (await _abortIfStale(generation)) return;
      if (!ok) {
        throw StateError('无法开启系统代理');
      }
      _log('代理已就绪：系统流量已指向本机 $proxyPort。');

      // 4) 等待捕获（90s 超时）。
      _stage = GuidCaptureStage.waiting;
      _timeout = Timer(const Duration(seconds: 90), () {
        unawaited(_finish(
          success: false,
          error: '等待超时：未在微信中检测到平台标识。请确认已打开智慧江财并进入需要登录的功能页。',
          generation: generation,
        ));
      });
      _notify();
      await _settled.future;
    } catch (e) {
      await _finish(
        success: false,
        error: _captureErrorText(e),
        generation: generation,
      );
    }
  }

  String _captureErrorText(Object error) {
    final text = error.toString();
    const prefix = 'Bad state: ';
    return text.startsWith(prefix) ? text.substring(prefix.length) : text;
  }

  /// 捕获成功回调（来自代理扫描）。
  void _onGuid(String guid, int generation) {
    if (!_isCurrent(generation) || _settled.isCompleted) return;
    _log('捕获到平台标识！');
    _capturedGuid = guid;
    try {
      onCaptured?.call(guid);
    } catch (_) {
      // 落盘由页面负责；自动保存失败不能把“已成功捕获”改成捕获失败。
    }
    unawaited(_finish(success: true, generation: generation));
  }

  Future<void> _finish({
    required bool success,
    required int generation,
    String? error,
  }) async {
    if (!_isCurrent(generation) || _settled.isCompleted) return;
    _timeout?.cancel();
    _error = error;
    // teardown 真正完成后才宣布成功；否则 UI 的“系统设置已还原”会先于
    // 注册表恢复，用户此时关应用就会留下失效的系统代理。
    final restored = await _teardown(
      drain: success ? const Duration(seconds: 2) : Duration.zero,
    );
    if (!_isCurrent(generation) || _settled.isCompleted) return;
    final finalSuccess = success && restored;
    if (!finalSuccess) {
      _stage = GuidCaptureStage.stopped;
      _error = error ?? (success ? '系统代理恢复失败，请到 Windows 设置中关闭代理' : null);
      _detail = _error;
    } else {
      _stage = GuidCaptureStage.success;
    }
    if (!_settled.isCompleted) _settled.complete();
    _notify();
  }

  /// 用户主动取消并还原环境。
  Future<void> cancel() async {
    if (_disposed || !busy) return;
    _generation++;
    _timeout?.cancel();
    if (!_settled.isCompleted) _settled.complete();
    _stage = GuidCaptureStage.stopped;
    _detail = '已取消';
    await _teardown();
    _notify();
  }

  Future<bool> _teardown({
    Duration drain = Duration.zero,
  }) async {
    var restored = true;
    var remainingDrain = drain;
    // 准备阶段被取消时，dispose 的第一次 teardown 可能看到字段还是空的；
    // startCapture 随后创建的资源必须被下一轮循环接住。
    while (true) {
      final proxy = _proxy;
      _proxy = null;
      final prev = _prevProxy;
      _prevProxy = null;
      if (proxy == null && prev == null) {
        if (restored && _ownsProxyBackup) {
          _ownsProxyBackup = false;
          await SystemProxy.clearSnapshot();
        }
        return restored;
      }
      try {
        await proxy?.stopListening();
      } catch (_) {
        // 停监听失败不阻断后面的系统代理恢复。
      }
      if (prev != null) {
        restored = await SystemProxy.restore(prev) && restored;
      }
      try {
        await proxy?.finishStop(drain: remainingDrain);
      } catch (_) {
        // 残留的监听 / 连接随进程回收；系统代理下一轮循环仍会恢复。
      }
      remainingDrain = Duration.zero;
    }
  }

  void reset() {
    if (_disposed) return;
    _stage = GuidCaptureStage.idle;
    _capturedGuid = null;
    _error = null;
    _detail = null;
    _notify();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _timeout?.cancel();
    if (!_settled.isCompleted) _settled.complete();
    unawaited(_teardown().then<void>((_) {}));
    super.dispose();
  }

  // ------------------------------------------------------------------
  // 证书加载
  // ------------------------------------------------------------------

  Future<SecurityContext> _buildServerContext() async {
    final cert = await _loadCaptureAsset('assets/capture_certs/leaf.crt');
    final ca = await _loadCaptureAsset('assets/capture_certs/ca.crt');
    final key = await _loadCaptureAsset('assets/capture_certs/leaf.key');
    final ctx = SecurityContext();
    ctx.useCertificateChainBytes(
      Uint8List.fromList([...cert.buffer.asUint8List(), ...ca.buffer.asUint8List()]),
    );
    ctx.usePrivateKeyBytes(key.buffer.asUint8List());
    return ctx;
  }

  Future<ByteData> _loadCaptureAsset(String path) async {
    try {
      return await rootBundle.load(path);
    } catch (_) {
      throw StateError(
        '安装包缺少 $path。发布构建前必须把配对的 capture_certs 证书与私钥'
        '作为资产打入（见 pubspec.yaml 与 test/platform_guid_capture_test.dart）。',
      );
    }
  }

  // ------------------------------------------------------------------
  // 微信进程辅助
  // ------------------------------------------------------------------

  static const List<String> _wechatImages = [
    'Weixin.exe',
    'WeChat.exe',
    'WeChatAppEx.exe',
    'WeChatApp.exe',
  ];

  /// 微信主程序（或小程序容器）是否在运行。
  static Future<bool> wechatRunning() async {
    final r = await Process.run('tasklist', const ['/FO', 'CSV', '/NH']);
    final output = (r.stdout as String).toLowerCase();
    return _wechatImages.any((name) => output.contains(name.toLowerCase()));
  }

  /// 关闭微信（含小程序容器进程）。代理变更需要微信重启才生效。
  static Future<bool> stopWechat() async {
    for (final name in _wechatImages) {
      await Process.run('taskkill', ['/IM', name, '/F']);
    }
    for (var i = 0; i < 10; i++) {
      if (!await wechatRunning()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return !await wechatRunning();
  }

  /// 重新打开微信（读注册表安装路径；失败返回 false）。
  static Future<bool> startWechat() async {
    final path = await _findWechatExecutable();
    if (path == null) return false;
    try {
      await Process.start(path, const []);
      for (var i = 0; i < 15; i++) {
        if (await wechatRunning()) return true;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      return wechatRunning();
    } catch (_) {
      return false;
    }
  }

  static Future<String?> _findWechatExecutable() async {
    for (final key in const [
      'HKCU\\Software\\Tencent\\Weixin',
      'HKCU\\Software\\Tencent\\WeChat',
      'HKLM\\Software\\Tencent\\Weixin',
      'HKLM\\Software\\Tencent\\WeChat',
      'HKLM\\Software\\WOW6432Node\\Tencent\\WeChat',
    ]) {
      final reg = await Process.run('reg', ['query', key, '/v', 'InstallPath']);
      if (reg.exitCode != 0) continue;
      final line = (reg.stdout as String)
          .split('\n')
          .firstWhere((l) => l.contains('InstallPath'), orElse: () => '');
      final idx = line.lastIndexOf('REG_SZ');
      if (idx < 0) continue;
      final root = line.substring(idx + 6).trim();
      if (root.isEmpty) continue;
      for (final image in const ['Weixin.exe', 'WeChat.exe']) {
        final candidate = '$root\\$image';
        if (File(candidate).existsSync()) return candidate;
      }
    }

    for (final appPath in const [
      'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\App Paths\\Weixin.exe',
      'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\App Paths\\WeChat.exe',
    ]) {
      final reg = await Process.run('reg', ['query', appPath, '/ve']);
      if (reg.exitCode != 0) continue;
      final m = RegExp(r'REG_SZ\s+(.+?)\s*$', multiLine: true)
          .firstMatch(reg.stdout as String);
      final candidate = m?.group(1)?.trim();
      if (candidate != null &&
          candidate.isNotEmpty &&
          File(candidate).existsSync()) {
        return candidate;
      }
    }

    for (final key in const [
      'ProgramFiles',
      'ProgramW6432',
      'ProgramFiles(x86)',
    ]) {
      final root = Platform.environment[key];
      if (root == null || root.isEmpty) continue;
      for (final suffix in const [
        r'\Tencent\Weixin\Weixin.exe',
        r'\Tencent\WeChat\WeChat.exe',
      ]) {
        final candidate = '$root$suffix';
        if (File(candidate).existsSync()) return candidate;
      }
    }
    return null;
  }
}
