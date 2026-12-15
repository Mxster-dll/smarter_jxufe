import 'dart:convert';

import 'package:hive/hive.dart';

import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';

/// 多账户本地存储（JSON 序列化）。
class AccountLocalDataSource {
  final Box<String> _box;

  static const _keyAccounts = 'accounts';
  static const _keyCurrentIndex = 'currentAccountIndex';

  AccountLocalDataSource(this._box) {
    _migrateIfNeeded();
  }

  /// 获取全部账户列表。
  List<Account> getAccounts() {
    final raw = _box.get(_keyAccounts);
    if (raw == null) return [];
    final list = json.decode(raw) as List<dynamic>;
    return list
        .map(
          (e) => Account(
            cardNumber: e['cardNumber'] as String,
            password: e['password'] as String,
            displayName: e['displayName'] as String? ?? '',
            // 旧数据没有 avatar 字段 → 空串 = 未设置头像（界面回退首字）
            avatar: e['avatar'] as String? ?? '',
          ),
        )
        .toList();
  }

  /// 保存账户（去重）。
  Future<void> saveAccount(Account account) async {
    final accounts = getAccounts();
    final exists = accounts.any((a) => a.cardNumber == account.cardNumber);
    if (exists) return;
    accounts.add(account);
    await _saveList(accounts);
  }

  /// 删除指定账户；保留其他当前账户的身份，不自动选择剩余账户。
  Future<void> deleteAccount(String cardNumber) async {
    final accounts = getAccounts();
    if (!accounts.any((a) => a.cardNumber == cardNumber)) return;
    final currentIndex = getCurrentIndex();
    final current = currentIndex != null && currentIndex >= 0 &&
            currentIndex < accounts.length
        ? accounts[currentIndex].cardNumber
        : null;
    accounts.removeWhere((a) => a.cardNumber == cardNumber);
    final nextIndex = accounts.indexWhere((a) => a.cardNumber == current);
    // Publish the list and selection together, so readers never resolve the
    // old index against the shortened list. An empty index means unselected.
    await _box.putAll({
      _keyAccounts: _encodeList(accounts),
      _keyCurrentIndex: nextIndex < 0 ? '' : nextIndex.toString(),
    });
  }

  /// 获取当前登录账户索引。
  int? getCurrentIndex() {
    final raw = _box.get(_keyCurrentIndex);
    return raw != null ? int.tryParse(raw) : null;
  }

  /// 设置当前登录账户索引。
  Future<void> setCurrentIndex(int? index) async {
    if (index == null) {
      await _box.delete(_keyCurrentIndex);
    } else {
      await _box.put(_keyCurrentIndex, index.toString());
    }
  }

  /// 获取当前登录的账户。
  Account? getCurrentAccount() {
    final index = getCurrentIndex();
    if (index == null) return null;
    final accounts = getAccounts();
    if (index < 0 || index >= accounts.length) return null;
    return accounts[index];
  }

  /// 清除当前账户标记（不会删除账户数据本身）。
  Future<void> clearCurrentAccount() async {
    await _box.delete(_keyCurrentIndex);
  }

  /// 清空所有账户。
  Future<void> clearAll() async {
    await _box.delete(_keyAccounts);
    await _box.delete(_keyCurrentIndex);
  }

  Future<void> _saveList(List<Account> accounts) =>
      _box.put(_keyAccounts, _encodeList(accounts));

  String _encodeList(List<Account> accounts) {
    final data = accounts
        .map(
          (a) => {
            'cardNumber': a.cardNumber,
            'password': a.password,
            'displayName': a.displayName,
            'avatar': a.avatar,
          },
        )
        .toList();
    return json.encode(data);
  }

  /// 更新指定账户的显示名称（其余字段原样保留，别把头像冲掉）。
  Future<void> updateDisplayName(String cardNumber, String displayName) async {
    final accounts = getAccounts();
    final idx = accounts.indexWhere((a) => a.cardNumber == cardNumber);
    if (idx == -1) throw StateError('本地没有该账号。');
    accounts[idx] = accounts[idx].copyWith(displayName: displayName);
    await _saveList(accounts);
  }

  /// 更新指定账户的头像文件名（空串 = 移除头像）。
  Future<void> updateAvatar(String cardNumber, String avatar) async {
    final accounts = getAccounts();
    final idx = accounts.indexWhere((a) => a.cardNumber == cardNumber);
    if (idx == -1) throw StateError('本地没有该账号。');
    accounts[idx] = accounts[idx].copyWith(avatar: avatar);
    await _saveList(accounts);
  }

  /// 从旧格式（单账号 key-value）迁移到新格式（JSON 列表）。
  void _migrateIfNeeded() {
    final oldUsername = _box.get('account_username');
    final oldPassword = _box.get('account_password');
    if (oldUsername == null || oldPassword == null) return;

    // 检查新格式是否已有数据
    final existing = getAccounts();
    if (existing.any((a) => a.cardNumber == oldUsername)) return;

    existing.add(Account(cardNumber: oldUsername, password: oldPassword));
    _saveList(existing);

    // 删除旧 key
    _box.delete('account_username');
    _box.delete('account_password');
  }
}
