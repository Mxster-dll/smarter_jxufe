/// 按用户主动点击获取文件；PDF与图片原位预览，其它格式保存/系统打开。
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/platform/file_share.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_attachment.dart';

Future<void> openChaoxingAttachment(
  BuildContext context, {
  required String title,
  required Future<ChaoxingAttachmentFile> Function() load,
}) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
  ChaoxingAttachmentScreen(title: title, load: load)));

class ChaoxingAttachmentScreen extends StatefulWidget {
  const ChaoxingAttachmentScreen({
    super.key,
    required this.title,
    required this.load,
    this.save,
    this.openLocalFile,
  });

  final String title;
  final Future<ChaoxingAttachmentFile> Function() load;
  final Future<FileShareResult> Function(ChaoxingAttachmentFile file)? save;
  final Future<bool> Function(String path)? openLocalFile;

  @override
  State<ChaoxingAttachmentScreen> createState() => _ChaoxingAttachmentScreenState();
}

class _ChaoxingAttachmentScreenState extends State<ChaoxingAttachmentScreen> {
  ChaoxingAttachmentFile? _file;
  bool _busy = false;
  String? _error;
  String? _savedPath;

  Future<ChaoxingAttachmentFile?> _ensureLoaded() async {
    if (_file != null) return _file;
    if (_busy) return null;
    setState(() { _busy = true; _error = null; });
    try {
      final file = await widget.load();
      if (!mounted) return null;
      setState(() => _file = file);
      return file;
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is AppException
            ? friendlyErrorText(error)
            : '附件没能读取，请检查学习通登录状态或稍后重试。');
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    final file = await _ensureLoaded();
    if (!mounted || file == null) return;
    try {
      final result = await (widget.save ?? _saveFile)(file);
      if (!mounted) return;
      if (result.shared) {
        _message('已调起系统文件操作面板，可选择保存或打开');
      } else if (result.savedPath != null) {
        setState(() => _savedPath = result.savedPath);
        _message('已保存到下载目录', action: SnackBarAction(
          label: '打开', onPressed: () => _openPath(result.savedPath!),
        ));
      } else {
        _message(result.error ?? '附件保存失败');
      }
    } catch (_) {
      if (mounted) _message('附件保存失败');
    }
  }

  Future<FileShareResult> _saveFile(ChaoxingAttachmentFile file) =>
      FileShare.shareBytes(
        bytes: file.bytes,
        fileName: file.fileName,
        mimeType: file.mimeType,
        subject: file.fileName,
      );

  Future<void> _openPath(String path) async {
    final ok = await (widget.openLocalFile ?? FileShare.openFile)(path);
    if (!ok && mounted) _message('系统暂时无法打开这个文件');
  }

  void _message(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), action: action, persist: false),
      );
  }

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final file = _file;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        centerTitle: false),
      body: SafeArea(top: false, child: FluentPageBackground(maxContentWidth: 1000,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(FluentSpacing.lg),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.title, style: FluentType.subtitle.copyWith(color: p.textPrimary)),
              const SizedBox(height: FluentSpacing.xs),
              Text(file == null
                  ? '选择“查看”或“下载”后才从学习通读取附件。'
                  : '${file.fileName} · ${_sizeText(file.bytes.length)}',
                style: FluentType.caption.copyWith(color: p.textSecondary)),
              const SizedBox(height: FluentSpacing.md),
              Wrap(spacing: FluentSpacing.sm, runSpacing: FluentSpacing.sm, children: [
                FluentButton(
                  key: const Key('chaoxingAttachmentPreview'),
                  label: file?.canPreview == false ? '此格式不支持预览' : '查看',
                  icon: Icons.visibility_outlined,
                  onPressed: _busy || file?.canPreview == false ? null : _ensureLoaded,
                ),
                FluentButton(
                  key: const Key('chaoxingAttachmentDownload'),
                  label: _busy ? '正在读取…' : '下载',
                  icon: Icons.download_outlined,
                  onPressed: _busy ? null : _download,
                ),
              ]),
              if (_busy) ...[
                const SizedBox(height: FluentSpacing.md),
                const LinearProgressIndicator(),
              ],
              if (_error != null) ...[
                const SizedBox(height: FluentSpacing.md),
                FluentInfoBar(severity: FluentInfoSeverity.error, message: _error!),
              ],
              if (_savedPath != null && file != null && !file.canPreview) ...[
                const SizedBox(height: FluentSpacing.sm),
                TextButton.icon(
                  onPressed: () => _openPath(_savedPath!),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('用系统应用打开已下载文件'),
                ),
              ],
            ]),
          ),
          if (file != null && file.canPreview) ...[
            const Divider(height: 1),
            Expanded(child: _preview(file)),
          ] else
            const Expanded(child: SizedBox.shrink()),
        ]))),
    );
  }

  Widget _preview(ChaoxingAttachmentFile file) {
    if (file.isPdf) {
      return PdfViewer.data(
        Uint8List.fromList(file.bytes),
        sourceName: file.fileName,
        params: const PdfViewerParams(margin: 8),
      );
    }
    if (file.isImage) {
      return Center(child: InteractiveViewer(
        child: Image.memory(file.bytes,
          key: const Key('chaoxingAttachmentImagePreview'),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Text('图片无法预览')),
      ));
    }
    return const SizedBox.shrink();
  }

  static String _sizeText(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
