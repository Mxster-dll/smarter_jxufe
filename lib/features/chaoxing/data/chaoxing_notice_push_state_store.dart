import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:smarter_jxufe/core/logging/app_log.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_notice_push_storage_keys.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_push.dart';

/// Local desktop notice-push ledger shared by the GUI runtime and CLI.
class ChaoxingNoticePushStateStore {
  const ChaoxingNoticePushStateStore({this.openBox});

  final Future<Box<String>> Function()? openBox;

  Future<Box<String>> _box() =>
      openBox?.call() ?? Hive.openBox<String>(chaoxingPrefsBoxName);

  Future<ChaoxingNoticePushState> read() async {
    try {
      final raw = (await _box()).get(chaoxingNoticePushStateKey);
      if (raw == null || raw.isEmpty) return const ChaoxingNoticePushState();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return ChaoxingNoticePushState.fromJson(decoded);
      }
    } catch (error) {
      appLog('[chaoxing_push] 账本读取失败（${error.runtimeType}）');
    }
    return const ChaoxingNoticePushState();
  }

  String _checkKey(String account) => 'noticePushCheck:$account';

  /// Newest visible check for this account, without changing delivery history
  /// or using a headless check to postpone the next desktop poll.
  Future<({ChaoxingNoticePushState state, int? lastNewCount})> readStatus(
    String account,
  ) async {
    account = account.trim();
    final state = chaoxingNoticePushStateForAccount(await read(), account);
    final lastPoll = state.lastCheckAt;
    final fallback = (state: state, lastNewCount: lastPoll == null ? null : state.lastNewCount);
    if (account.isEmpty) return fallback;
    try {
      final raw = (await _box()).get(_checkKey(account));
      if (raw == null) return fallback;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return fallback;
      final checkedAt = DateTime.tryParse(decoded['checkedAt']?.toString() ?? '');
      final text = decoded['text'];
      final count = decoded['newCount'];
      if (checkedAt == null || text is! String || text.isEmpty ||
          (lastPoll != null && !checkedAt.isAfter(lastPoll))) {
        return fallback;
      }
      final newCount = count is int && count >= 0 ? count : null;
      return (
        state: state.copyWith(lastCheckAt: checkedAt.toLocal(), lastResult: text,
          lastNewCount: newCount),
        lastNewCount: newCount,
      );
    } catch (error) {
      appLog('[chaoxing_push] 检查记录读取失败（${error.runtimeType}）');
      return fallback;
    }
  }

  /// Only for an explicit headless check. Surface storage errors to the caller
  /// so it cannot report a receipt that was never persisted.
  Future<void> recordCheck(
    String account, {
    required DateTime checkedAt,
    required int? newCount,
    required String text,
    void Function()? beforeWrite,
  }) async {
    final box = await _box();
    beforeWrite?.call();
    await box.put(_checkKey(account), jsonEncode({
      'checkedAt': checkedAt.toIso8601String(),
      'newCount': newCount,
      'text': text,
    }));
  }

  Future<bool> write(
    ChaoxingNoticePushState state, {
    bool Function()? canWrite,
  }) async {
    try {
      final box = await _box();
      if (canWrite != null && !canWrite()) return false;
      await box.put(chaoxingNoticePushStateKey, jsonEncode(state.toJson()));
      return true;
    } catch (error) {
      appLog('[chaoxing_push] 账本写入失败（${error.runtimeType}）');
      return false;
    }
  }
}
