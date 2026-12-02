/// 畅想之星个人会话（统一认证换来的 JWT）本地持久化。
///
/// 与项目其它平台会话一致：**按账号**存 key（`cxstar_tk_<账号>`），
/// 换号不串号；token 有效期 24 小时，过期由仓库重新换证覆盖。
library;

import 'package:hive/hive.dart';

class CxstarAuthLocalDataSource {
  /// 会话存储 box（与手工令牌共用 box，key 前缀区分）。
  static const String boxName = 'cxstar';
  static const String manualTokenKey = 'token';

  static const String keyPrefix = 'cxstar_tk_';

  final Box<String> _box;

  CxstarAuthLocalDataSource(this._box);

  /// 指定账号的会话 key。
  static String keyOf(String account) => '$keyPrefix$account';

  String? getToken(String account) => _readToken(keyOf(account));

  /// 手工回退沿用旧存储，对本安装生效，不归属于某个账号。
  String? get manualToken => _readToken(manualTokenKey);

  Future<void> setManualToken(String? token) {
    final value = token?.trim();
    return value == null || value.isEmpty
        ? _box.delete(manualTokenKey)
        : _box.put(manualTokenKey, value);
  }

  String? _readToken(String key) {
    final value = _box.get(key)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> saveToken(String account, String token) =>
      _box.put(keyOf(account), token);

  Future<void> clearToken(String account) => _box.delete(keyOf(account));
}
