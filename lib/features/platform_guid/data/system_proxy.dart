import 'dart:convert';
import 'dart:io';

typedef SystemProxySnapshot = ({
  bool enabled,
  bool hasServer,
  String server,
  bool hasOverride,
  String proxyOverride,
  bool hasAutoConfig,
  String autoConfigUrl,
  bool hasAutoDetect,
  bool autoDetect,
});

/// Windows 用户级系统代理（HKCU Internet Settings）读写。
///
/// 仅影响当前 Windows 用户；改注册表后无需管理员权限，微信等新进程即生效
/// （已在运行的进程不会刷新，需重启——见捕获流程 UI 提示）。
class SystemProxy {
  SystemProxy._();

  static const String _regPath =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  static const String _backupPath = r'HKCU\Software\SmarterJxUFE\GuidCapture';
  static String get _regExe {
    final windows = Platform.environment['SystemRoot'];
    if (windows == null || windows.isEmpty) return 'reg.exe';
    final candidate = '$windows\\System32\\reg.exe';
    return File(candidate).existsSync() ? candidate : 'reg.exe';
  }

  /// 读取当前代理全貌。
  ///
  /// PAC / 自动检测 / bypass 会让微信绕过本地代理；因此不能只保存
  /// ProxyEnable + ProxyServer，否则捕获会“看起来启动了但零流量”。
  static Future<SystemProxySnapshot> read() async {
    final enable = await _readValue('ProxyEnable');
    final server = await _readValue('ProxyServer');
    final override = await _readValue('ProxyOverride');
    final autoConfig = await _readValue('AutoConfigURL');
    final autoDetect = await _readValue('AutoDetect');
    return (
      enabled: enable?.data.trim().endsWith('0x1') ?? false,
      hasServer: server != null,
      server: server?.data ?? '',
      hasOverride: override != null,
      proxyOverride: override?.data ?? '',
      hasAutoConfig: autoConfig != null,
      autoConfigUrl: autoConfig?.data ?? '',
      hasAutoDetect: autoDetect != null,
      autoDetect: autoDetect?.data.trim().endsWith('0x1') ?? false,
    );
  }

  /// 开启系统代理指向本机代理端口。
  static Future<bool> enable(String host, int port) async {
    // 捕获期间临时关闭 PAC、自动检测和 bypass，确保目标域名一定走本地代理；
    // 这些值都在 SystemProxySnapshot 里保存，收尾逐项恢复。
    await _deleteValue('AutoConfigURL');
    await _setValue('AutoDetect', 'REG_DWORD', '0');
    await _deleteValue('ProxyOverride');
    final serverOk =
        await _setValue('ProxyServer', 'REG_SZ', '$host:$port');
    final enableOk = await _setValue('ProxyEnable', 'REG_DWORD', '1');
    return serverOk && enableOk;
  }

  /// 在改系统代理前落一份恢复快照；进程被强杀后下次捕获先恢复它。
  static Future<bool> persistSnapshot(SystemProxySnapshot snapshot) async {
    final json = jsonEncode({
      'enabled': snapshot.enabled,
      'hasServer': snapshot.hasServer,
      'server': snapshot.server,
      'hasOverride': snapshot.hasOverride,
      'proxyOverride': snapshot.proxyOverride,
      'hasAutoConfig': snapshot.hasAutoConfig,
      'autoConfigUrl': snapshot.autoConfigUrl,
      'hasAutoDetect': snapshot.hasAutoDetect,
      'autoDetect': snapshot.autoDetect,
    });
    for (var attempt = 0; attempt < 3; attempt++) {
      final keyOk = await Process.run(_regExe, [
        'add', _backupPath, '/f',
      ]);
      if (keyOk.exitCode != 0) continue;
      final backupOk = await _setValueAt(
        _backupPath,
        'snapshot',
        'REG_SZ',
        json,
      );
      final activeOk = await _setValueAt(
        _backupPath,
        'active',
        'REG_DWORD',
        '1',
      );
      if (backupOk && activeOk) return true;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return false;
  }

  /// 上次捕获没收尾时，先恢复快照。没有残留也会安全返回。
  static Future<bool> recoverPreviousCapture() async {
    final active = await _readValueAt(_backupPath, 'active');
    if (active == null || !active.data.trim().endsWith('0x1')) return false;
    final raw = await _readValueAt(_backupPath, 'snapshot');
    if (raw == null) return false;
    try {
      final map = jsonDecode(raw.data) as Map<String, dynamic>;
      final snapshot = (
        enabled: map['enabled'] == true,
        hasServer: map['hasServer'] == true,
        server: map['server'] as String? ?? '',
        hasOverride: map['hasOverride'] == true,
        proxyOverride: map['proxyOverride'] as String? ?? '',
        hasAutoConfig: map['hasAutoConfig'] == true,
        autoConfigUrl: map['autoConfigUrl'] as String? ?? '',
        hasAutoDetect: map['hasAutoDetect'] == true,
        autoDetect: map['autoDetect'] == true,
      );
      final restored = await restore(snapshot);
      if (restored) await clearSnapshot();
      return restored;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearSnapshot() async {
    await Process.run(_regExe, ['delete', _backupPath, '/f']);
  }

  /// 逐项还原 [snapshot]；返回 false 表示至少一个注册表值没恢复成功。
  static Future<bool> restore(SystemProxySnapshot snapshot) async {
    final results = <bool>[
      await _setValue('ProxyEnable', 'REG_DWORD', snapshot.enabled ? '1' : '0'),
      await _restoreValue(
        'ProxyServer',
        exists: snapshot.hasServer,
        value: snapshot.server,
      ),
      await _restoreValue(
        'ProxyOverride',
        exists: snapshot.hasOverride,
        value: snapshot.proxyOverride,
      ),
      await _restoreValue(
        'AutoConfigURL',
        exists: snapshot.hasAutoConfig,
        value: snapshot.autoConfigUrl,
      ),
      snapshot.hasAutoDetect
          ? await _setValue(
              'AutoDetect',
              'REG_DWORD',
              snapshot.autoDetect ? '1' : '0',
            )
          : await _deleteValue('AutoDetect'),
    ];
    return results.every((ok) => ok);
  }

  static Future<({String type, String data})?> _readValue(String name) async {
    return _readValueAt(_regPath, name);
  }

  static Future<bool> _setValue(
    String name,
    String type,
    String data,
  ) async {
    return _setValueAt(_regPath, name, type, data);
  }

  static Future<bool> _setValueAt(
    String path,
    String name,
    String type,
    String data,
  ) async {
    final r = await Process.run(_regExe, [
      'add', path, '/v', name, '/t', type, '/d', data, '/f',
    ]);
    return r.exitCode == 0;
  }

  static Future<bool> _restoreValue(
    String name, {
    required bool exists,
    required String value,
  }) async {
    if (exists) return _setValue(name, 'REG_SZ', value);
    return _deleteValue(name);
  }

  static Future<bool> _deleteValue(String name) async {
    final r = await Process.run(_regExe, [
      'delete', _regPath, '/v', name, '/f',
    ]);
    if (r.exitCode == 0) return true;
    // reg delete 对“值本来就不存在”返回非零；以查询结果为准，避免把
    // 幂等删除误报成恢复失败。
    return await _readValue(name) == null;
  }

  static Future<({String type, String data})?> _readValueAt(
    String path,
    String name,
  ) async {
    final r = await Process.run(_regExe, ['query', path, '/v', name]);
    if (r.exitCode != 0) return null;
    final pattern = RegExp(
      '^\\s*${RegExp.escape(name)}\\s+(REG_\\S+)\\s+(.*?)\\s*\$',
      multiLine: true,
    );
    final m = pattern.firstMatch(r.stdout as String);
    if (m == null) return null;
    return (type: m.group(1)!, data: m.group(2) ?? '');
  }
}
