import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/features/auth/data/account_avatar_store.dart';
import 'package:smarter_jxufe/features/auth/data/account_repository.dart';
import 'package:smarter_jxufe/features/auth/domain/account_avatar.dart';
import 'package:smarter_jxufe/features/auth/domain/entities/account.dart';

enum AccountAvatarFailure { accountMissing, invalidImage, unavailable, storage }

class AccountAvatarException extends AppException {
  const AccountAvatarException(this.failure, super.message);

  final AccountAvatarFailure failure;
}

typedef AccountAvatarState = ({String fileName, String? path});
typedef AccountAvatarPresentation = ({
  AvatarKind kind,
  AvatarKind fallbackKind,
  String? initial,
  String? format,
});

/// Shared account-scoped avatar operations. Frontends decide how to pick and
/// present files, but never change the avatar field or private files directly.
class AccountAvatarApplication {
  AccountAvatarApplication(this._accounts, this._files);

  final AccountRepository _accounts;
  final AccountAvatarStore _files;
  Future<void> _pending = Future.value();

  List<Account> _readAccounts() => _accounts.getAccounts().fold(
    (_) => throw const AccountAvatarException(
      AccountAvatarFailure.storage, '无法读取本地账号。',
    ),
    (accounts) => accounts,
  );

  Account _requireAccount(String account) {
    final record = _readAccounts()
        .where((record) => record.cardNumber == account).firstOrNull;
    if (record == null) {
      throw const AccountAvatarException(
        AccountAvatarFailure.accountMissing, '本地没有该账号。',
      );
    }
    return record;
  }

  AccountAvatarState _avatarState(Account account) {
    final name = account.avatar;
    return (fileName: name, path: _files.ownsName(account.cardNumber, name)
        ? _files.resolve(name)
        : null);
  }

  AccountAvatarState read(String account) => _avatarState(_requireAccount(account));

  /// Describes the local account avatar without exposing its file path. An
  /// image is a configured file, not a guarantee that a GUI can decode it.
  AccountAvatarPresentation describe(String account) {
    final record = _requireAccount(account);
    final avatar = _avatarState(record);
    final resolved = resolveAvatarKind(
      hasFile: avatar.path != null,
      displayName: record.displayName,
    );
    return (
      kind: resolved.kind,
      fallbackKind: resolved.initial.isEmpty ? AvatarKind.placeholder : AvatarKind.initial,
      initial: resolved.initial.isEmpty ? null : resolved.initial,
      format: avatar.path == null ? null : p.extension(avatar.fileName).substring(1),
    );
  }

  Future<T> _serial<T>(Future<T> Function() operation) {
    final next = _pending.then((_) => operation());
    _pending = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> copyLegacy(Directory directory) async {
    for (final record in _readAccounts()) {
      if (_files.ownsName(record.cardNumber, record.avatar)) {
        await _files.copyLegacy(directory, record.avatar);
      }
    }
  }

  Future<AccountAvatarState> set(String account, String sourcePath) =>
      _serial(() async {
    final previous = read(account);
    final String name;
    try {
      name = await _files.save(account, sourcePath);
    } on FormatException catch (error) {
      throw AccountAvatarException(AccountAvatarFailure.invalidImage, error.message);
    } on FileSystemException {
      throw const AccountAvatarException(
        AccountAvatarFailure.storage, '无法读取源文件或保存头像。',
      );
    }
    try {
      await _write(account, name);
    } catch (_) {
      await _files.remove(name);
      rethrow;
    }
    await _removePrevious(account, previous.fileName);
    return read(account);
  });

  Future<bool> clear(String account) => _serial(() async {
    final previous = read(account);
    if (previous.fileName.isEmpty) return false;
    await _write(account, '');
    await _removePrevious(account, previous.fileName);
    return true;
  });

  Future<void> _write(String account, String name) async {
    final result = await _accounts.updateAvatar(account, name);
    if (result.isLeft()) {
      throw const AccountAvatarException(
        AccountAvatarFailure.storage, '无法保存账号头像设置。',
      );
    }
  }

  Future<void> _removePrevious(String account, String name) async {
    if (_files.ownsName(account, name)) {
      // Legacy names were derived from a sanitized card number. A malformed
      // legacy account could refer to the same old file as another account.
      final accounts = _accounts.getAccounts().getOrElse(() => const []);
      if (accounts.isNotEmpty && !accounts.any((record) => record.avatar == name)) {
        await _files.remove(name);
      }
    }
  }

  Future<String> export(String account, String outputPath) => _serial(() async {
    final avatar = read(account);
    final source = avatar.path;
    if (source == null) {
      throw const AccountAvatarException(
        AccountAvatarFailure.unavailable, '该账号没有可导出的头像图片。',
      );
    }
    final target = File(outputPath);
    try {
      await target.create(exclusive: true);
      try {
        await File(source).openRead().pipe(target.openWrite());
      } catch (_) {
        try {
          await target.delete();
        } on FileSystemException {
          // Do not obscure the original copy failure.
        }
        rethrow;
      }
    } on FileSystemException {
      throw const AccountAvatarException(
        AccountAvatarFailure.storage, '无法导出头像，请使用尚不存在且可写入的目标文件。',
      );
    }
    return p.extension(avatar.fileName).substring(1);
  });
}
