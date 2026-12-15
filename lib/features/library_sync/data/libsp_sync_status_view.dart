import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_storage.dart';

/// Local account prerequisite for the settings card, not a remote login check.
class LibspSyncAccountView {
  LibspSyncAccountView(String? currentAccount)
    : allowsActions = currentAccount?.trim().isNotEmpty ?? false;

  final bool allowsActions;

  /// Stopping local uploads does not require a library account or session.
  bool canToggleAutomaticSync({required bool enabled}) =>
      enabled || allowsActions;

  String get hint => allowsActions
      ? '存到图书馆「我的订阅」，换机或重装后可恢复'
      : '需要先登录（同步用的是你的统一身份认证账号）';
}

/// Stable status of the sync card, independent of its loading and action state.
class LibspSyncStatusView {
  LibspSyncStatusView(LibspSyncState state, LibspLocalChanges changes)
    : lastUploadedAt = state.lastUploadedAt == null
          ? '没有上传记录'
          : _formatTime(state.lastUploadedAt!),
      localChangesSinceVerifiedUpload = switch (changes) {
        LibspLocalChanges.different => '有改动',
        LibspLocalChanges.unchanged => '无改动（未核对当前云端）',
        LibspLocalChanges.unknown => '未知（无法核对本机数据）',
      },
      lastUploadResult = _receiptText(state.lastUploadResult);

  static const lastUploadedAtLabel = '上次成功上传';
  static const localChangesLabel = '本机与上次完整上传相比';
  static const lastUploadResultLabel = '上次上传结果';

  final String lastUploadedAt;
  final String localChangesSinceVerifiedUpload;
  final String? lastUploadResult;

  static String _formatTime(int epochMs) {
    final time = DateTime.fromMillisecondsSinceEpoch(epochMs);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  }

  static String? _receiptText(LibspUploadReceipt? receipt) {
    if (receipt == null) return null;
    final method = receipt.automatic ? '自动上传' : '手动上传';
    final time = _formatTime(receipt.finishedAt);
    if (receipt.status == LibspUploadStatus.unconfirmed) {
      return '$time $method未确认成功';
    }
    final copies = receipt.verifiedCopies == 1 ? '；仅校验通过一份副本' : '';
    final trim = receipt.trim?.summary ?? '';
    return '$time $method已确认$copies${trim.isEmpty ? '' : '（$trim）'}';
  }
}
