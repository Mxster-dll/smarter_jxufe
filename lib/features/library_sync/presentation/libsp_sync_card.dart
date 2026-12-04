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
    final signedIn = account.trim().isNotEmpty;
    final receipt = state.lastUploadResult;
    final localChanges = ref.watch(libspLocalChangesProvider(account.trim()));

    return AppCard(
      elevation: 0,
      shape: appCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            value: state.enabled,
            onChanged: controller.busy
                ? null
                : (value) async {
                    if (!signedIn) {
                      _snack(context, '请先在 App 里登录后再开启同步');
                      return;
                    }
                    if (value) {
                      final agreed = await _showDisclosure(context);
                      if (!agreed) return;
                    }
                    try {
                      await prefsStore.setEnabled(value);
                    } catch (_) {
                      if (context.mounted) _snack(context, '同步设置保存失败，请重试');
                    }
                  },
            title: const Text('同步我的设置与分数估计'),
            subtitle: Text(
              signedIn
                  ? '存到图书馆「我的订阅」，换机或重装后可恢复'
                  : '需要先登录（同步用的是你的统一身份认证账号）',
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StatusRow(
                  label: '上次成功上传',
                  value: state.lastUploadedAt == null
                      ? '没有上传记录'
                      : _fmtTime(state.lastUploadedAt!),
                ),
                _StatusRow(
                  label: '本机与上次完整上传相比',
                  value: localChanges.isLoading
                      ? '正在比对…'
                      : switch (localChanges.valueOrNull) {
                          LibspLocalChanges.different => '有改动',
                          LibspLocalChanges.unchanged => '无改动（未核对当前云端）',
                          _ => '未知（无法核对本机数据）',
                        },
                ),
                if (controller.message != null)
                  _StatusRow(
                    label: controller.status == LibspSyncStatus.failed
                        ? '上次失败'
                        : '上次结果',
                    value: controller.message!,
                    emphasize: controller.status == LibspSyncStatus.failed,
                  )
                else if (receipt != null && !controller.busy)
                  _StatusRow(
                    label: '上次上传结果',
                    value: _uploadReceiptText(receipt),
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
                          _snack(context, controller.message ?? '已同步');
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
                      : () => _clear(context, controller),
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
    final LibspCloudSummary? summary;
    try {
      summary = await controller.preview();
    } catch (_) {
      if (context.mounted) _snack(context, kLibspRestorePreviewFailed);
      return;
    }
    if (!context.mounted) return;
    final snapshot = summary;
    if (snapshot == null) {
      _snack(context, '$kLibspNoRestorableSnapshot，先点「立即同步」');
      return;
    }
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
            child: const Text('覆盖本机数据'),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final ok = await controller.restoreFromCloud(expectedSnapshotId: snapshot.snapshotId);
    if (!context.mounted) return;
    _snack(context, ok ? '已从云端恢复' : (controller.message ?? '恢复失败'));
  }

  Future<void> _clear(
    BuildContext context,
    LibspSyncController controller,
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
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    await controller.clearCloud();
    if (!context.mounted) return;
    _snack(context, controller.message ?? '清除完成');
  }

  Future<bool> _showDisclosure(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.cloud_outlined),
        title: const Text('同步会用到图书馆的「我的订阅」'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('会同步这些内容：', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final item in kLibspSyncDisclosureItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('· $item'),
              ),
            const SizedBox(height: 12),
            const Text('不会同步：', style: TextStyle(fontWeight: FontWeight.w600)),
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
            child: const Text('知道了，开启'),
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

  static String _fmtTime(int epochMs) {
    final t = DateTime.fromMillisecondsSinceEpoch(epochMs);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}

String _uploadReceiptText(LibspUploadReceipt receipt) {
  final method = receipt.automatic ? '自动上传' : '手动上传';
  final time = LibspSyncCard._fmtTime(receipt.finishedAt);
  if (receipt.status == LibspUploadStatus.unconfirmed) {
    return '$time $method未确认成功';
  }
  final copies = receipt.verifiedCopies == 1 ? '；仅校验通过一份副本' : '';
  final trim = receipt.trim?.summary ?? '';
  return '$time $method已确认$copies${trim.isEmpty ? '' : '（$trim）'}';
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
