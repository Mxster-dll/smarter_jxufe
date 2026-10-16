import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import 'package:smarter_jxufe/core/platform/file_share.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/leave/data/providers/leave_providers.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';

/// 「学生请假证明」——**校方电子签章 PDF 原件**的查看页。
///
/// 口径来自官方查看表单 `formId=199` 的自定义脚本：审批结论为「同意」时，官方把
/// `signPdf/studentLeaveCertificate/…pdf` 写进控件；原小程序只提供「预览 + 复制
/// 下载地址」。本页在此之上增强三件事：
///   1. 查看 —— App 内直接渲染同一份 PDF（不再是系统浏览器）；
///   2. 分享 —— 把 PDF 原件交给系统分享面板；
///   3. 导出 —— 桌面端另存为 .pdf。
///
/// ⚠ 这里**不重新排版证明内容**：一旦自己画一张「证明」，就不再是学校签发的原件。
/// 页面上的查看 / 分享 / 导出三处共用 [LeaveOfficialProof.bytes] 同一份字节。
class LeaveProofScreen extends ConsumerStatefulWidget {
  const LeaveProofScreen({super.key, required this.info});

  final LeaveDetailInfo info;

  @override
  ConsumerState<LeaveProofScreen> createState() => _LeaveProofScreenState();
}

class _LeaveProofScreenState extends ConsumerState<LeaveProofScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // main.dart 已初始化，这里再调一次是防御（幂等）：直接进本页时也不依赖启动顺序。
    pdfrxFlutterInitialize();
  }

  @override
  Widget build(BuildContext context) {
    final proofAsync = ref.watch(leaveOfficialProofProvider(widget.info));
    return Scaffold(
      appBar: AppBar(
        title: const Text('请假证明'),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
        actions: proofAsync.when<List<Widget>>(
          data: _actions,
          loading: () => const <Widget>[],
          error: (_, _) => const <Widget>[],
        ),
      ),
      body: proofAsync.when(
        loading: () => const AppLoadingState(message: '正在获取学校电子签章证明'),
        error: (error, _) => AppErrorState(
          error: error,
          title: '暂时取不到请假证明',
          onRetry: () =>
              ref.invalidate(leaveOfficialProofProvider(widget.info)),
        ),
        data: (proof) => _buildViewer(context, proof),
      ),
    );
  }

  List<Widget> _actions(LeaveOfficialProof proof) => [
    IconButton(
      key: const Key('leaveProofCopyLink'),
      tooltip: '复制下载地址',
      onPressed: _busy ? null : () => _copyLink(proof),
      icon: const Icon(Icons.link_outlined),
    ),
    IconButton(
      key: const Key('leaveProofShare'),
      tooltip: '分享请假证明',
      onPressed: _busy ? null : () => _share(proof),
      icon: const Icon(Icons.share_outlined),
    ),
    IconButton(
      key: const Key('leaveProofExport'),
      tooltip: '导出请假证明',
      onPressed: _busy ? null : () => _export(proof),
      icon: const Icon(Icons.download_outlined),
    ),
    const SizedBox(width: 4),
  ];

  Widget _buildViewer(BuildContext context, LeaveOfficialProof proof) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_outlined,
                    size: 16,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '学校电子签章原件 · ${proof.fileName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PdfViewer.data(
                Uint8List.fromList(proof.bytes),
                sourceName: proof.sourceUrl,
                params: const PdfViewerParams(
                  margin: 8,
                  backgroundColor: Colors.transparent,
                ),
              ),
            ),
          ],
        ),
        if (_busy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x33000000),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }

  Future<void> _copyLink(LeaveOfficialProof proof) async {
    await Clipboard.setData(ClipboardData(text: proof.sourceUrl));
    if (mounted) _snack('已复制证明下载地址');
  }

  Future<void> _share(LeaveOfficialProof proof) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await FileShare.shareBytes(
        bytes: Uint8List.fromList(proof.bytes),
        fileName: proof.fileName,
        mimeType: 'application/pdf',
        subject: '请假证明',
        text: '学生请假证明（学校电子签章）',
      );
      if (!mounted) return;
      if (result.shared) {
        _snack('已调起系统分享');
      } else if (result.savedPath != null) {
        _snack(
          '当前平台没有分享面板，已保存到 ${result.savedPath}',
          action: SnackBarAction(
            label: '打开',
            onPressed: () => FileShare.openFile(result.savedPath!),
          ),
        );
      } else {
        _snack(result.error ?? '分享失败');
      }
    } catch (error) {
      if (mounted) _snack('分享失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export(LeaveOfficialProof proof) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = Uint8List.fromList(proof.bytes);
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        final path = await FilePicker.saveFile(
          dialogTitle: '导出请假证明',
          fileName: proof.fileName,
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
          bytes: bytes,
        );
        if (!mounted) return;
        if (path != null) {
          _snack(
            '请假证明已导出',
            action: SnackBarAction(
              label: '打开',
              onPressed: () => FileShare.openFile(path),
            ),
          );
        }
      } else {
        final result = await FileShare.shareBytes(
          bytes: bytes,
          fileName: proof.fileName,
          mimeType: 'application/pdf',
          subject: '导出请假证明',
        );
        if (!mounted) return;
        _snack(result.ok ? '请选择「保存到文件」完成导出' : result.error ?? '导出失败');
      }
    } catch (error) {
      if (mounted) _snack('导出失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message), action: action));
  }
}
