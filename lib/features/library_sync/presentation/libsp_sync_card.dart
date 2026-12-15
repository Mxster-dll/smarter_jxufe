/// 图书馆订阅词云同步 · 设置页「云同步」节。
///
/// 这一节是 Q2「明示 + opt-in + 一键清除」的**唯一落地处**：
/// - 开关首次打开时**逐项列出**会同步的内容（含宿舍房间号 —— Q7-B 的直接要求）；
/// - 常驻状态行回答「它在传什么、传到哪了、云端存的是什么」；
/// - 恢复是两步确认 + 展示可读摘要（不做盲盒覆盖），恢复前自动留档在协议层完成；
/// - 「清除云端数据」按结构全删 + 对账，结果如实回报。
///
/// **关闭开关只停上传、不删云端**（Q13）：想清干净得走「清除云端数据」。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_controller.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_prefs.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_service.dart';
import 'package:smarter_jxufe/features/library_sync/data/libsp_sync_status_view.dart';
import 'package:smarter_jxufe/features/library_sync/data/providers/libsp_providers.dart';

export 'package:smarter_jxufe/features/library_sync/data/libsp_sync_storage.dart'
    show kLibspSyncDisclosureItems, kLibspSyncExcludedItems, kLibspSyncStorageNote;

/// 设置页「云同步」卡片。
class LibspSyncCard extends ConsumerWidget {
  const LibspSyncCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefsStore = ref.watch(libspSyncPrefsProvider);
    final controller = ref.watch(libspSyncControllerProvider);
    final account = ref.watch(currentAccountProvider);
    final state = prefsStore.state;
    final accountView = LibspSyncAccountView(account);
    final signedIn = accountView.allowsActions;
    final receipt = state.lastUploadResult;
    final localChanges = ref.watch(libspLocalChangesProvider(account.trim()));
    final statusView = LibspSyncStatusView(
      state,
      localChanges.valueOrNull ?? LibspLocalChanges.unknown,
    );
    final receiptText = statusView.lastUploadResult;

    return AppCard(
      elevation: 0,
      shape: appCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            value: state.enabled,
            onChanged: controller.busy ||
                    !accountView.canToggleAutomaticSync(enabled: state.enabled)
                ? null
                : (value) async {
                    bool canApplyConsent() {
                      if (!context.mounted) return false;
                      if (ref.read(currentAccountProvider).trim() == account.trim()) {
                        return true;
                      }
                      _snack(context, '账号已变更，未开启自动同步，请重新确认。');
                      return false;
                    }

                    if (value) {
                      if (!signedIn) return;
                      final agreed = await _showDisclosure(context);
                      if (!agreed || !canApplyConsent()) return;
                    }
                    try {
                      final storage = await prefsStore.storage;
                      if (value && !canApplyConsent()) return;
                      await storage.setEnabled(value);
                    } catch (_) {
                      if (context.mounted) _snack(context, '同步设置保存失败，请重试');
                    }
                  },
            title: const Text('同步我的设置与分数估计'),
            subtitle: Text(accountView.hint),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StatusRow(
                  label: LibspSyncStatusView.lastUploadedAtLabel,
                  value: statusView.lastUploadedAt,
                ),
                _StatusRow(
                  label: LibspSyncStatusView.localChangesLabel,
                  value: localChanges.isLoading
                      ? '正在比对…'
                      : statusView.localChangesSinceVerifiedUpload,
                ),
                if (controller.message != null)
                  _StatusRow(
                    label: controller.status == LibspSyncStatus.failed
                        ? '上次失败'
                        : '上次结果',
                    value: controller.message!,
                    emphasize: controller.status == LibspSyncStatus.failed,
                  )
                else if (receipt != null && receiptText != null && !controller.busy)
                  _StatusRow(
                    label: LibspSyncStatusView.lastUploadResultLabel,
                    value: receiptText,
                    emphasize: receipt.status == LibspUploadStatus.unconfirmed,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: controller.busy || !signedIn
                      ? null
                      : () async {
                          await controller.syncNow();
                          if (!context.mounted) return;
                          _snack(context, controller.message ?? '未确认同步成功');
                        },
                  icon: controller.busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_upload_outlined, size: 18),
                  label: const Text('立即同步'),
                ),
                OutlinedButton.icon(
                  onPressed: controller.busy || !signedIn
                      ? null
                      : () => _restore(context, controller),
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  label: const Text('从云端恢复'),
                ),
                TextButton.icon(
                  onPressed: controller.busy || !signedIn
                      ? null
                      : () => _clear(context, controller, account.trim()),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('清除云端数据'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _restore(
    BuildContext context,
    LibspSyncController controller,
  ) async {
    final ({String account, LibspCloudSummary summary})? preview;
    try {
      preview = await controller.preview();
    } catch (_) {
      if (context.mounted) _snack(context, kLibspRestorePreviewFailed);
      return;
    }
    if (!context.mounted) return;
    if (preview == null) {
      _snack(context, kLibspRestoreEmptyMessage);
      return;
    }
    final snapshot = preview.summary;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.cloud_download_outlined),
        title: const Text(kLibspSyncRestoreTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(snapshot.label),
            const SizedBox(height: 12),
            const Text(kLibspSyncRestoreScope),
            const SizedBox(height: 8),
            const Text(kLibspSyncRestoreBackup),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(kLibspSyncRestoreLabel),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final ok = await controller.restoreFromCloud(
      expectedAccount: preview.account,
      expectedSnapshotId: snapshot.snapshotId,
    );
    if (!context.mounted) return;
    _snack(context, ok ? kLibspSyncRestoredMessage : (controller.message ?? '恢复失败'));
  }

  Future<void> _clear(
    BuildContext context,
    LibspSyncController controller,
    String account,
  ) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: const Text(kLibspSyncClearTitle),
        content: const Text(kLibspSyncClearExplanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(kLibspSyncClearLabel),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    await controller.clearCloud(expectedAccount: account);
    if (!context.mounted) return;
    if (controller.message case final message?) _snack(context, message);
  }

  Future<bool> _showDisclosure(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.cloud_outlined),
        title: const Text(kLibspSyncDisclosureTitle),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(kLibspSyncIncludesTitle, style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final item in kLibspSyncDisclosureItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('· $item'),
              ),
            const SizedBox(height: 12),
            const Text(kLibspSyncExcludesTitle, style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final item in kLibspSyncExcludedItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('· $item'),
              ),
            const SizedBox(height: 12),
            Text(
              kLibspSyncStorageNote,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('暂不开启'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(kLibspSyncEnableLabel),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  static void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                color: emphasize ? scheme.error : scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
