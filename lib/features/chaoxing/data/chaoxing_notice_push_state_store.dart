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
