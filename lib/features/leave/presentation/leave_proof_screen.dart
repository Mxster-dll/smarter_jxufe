import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:smarter_jxufe/core/platform/file_share.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/features/leave/domain/leave_models.dart';

class LeaveProofScreen extends StatefulWidget {
  const LeaveProofScreen({super.key, required this.bundle});

  final LeaveDetailBundle bundle;

  @override
  State<LeaveProofScreen> createState() => _LeaveProofScreenState();
}

class _LeaveProofScreenState extends State<LeaveProofScreen> {
  final _captureKey = GlobalKey();
  bool _working = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('请假证明'),
        centerTitle: false,
        backgroundColor: Theme.of(context).cardTheme.color,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            key: const Key('leaveProofShare'),
            tooltip: '分享请假证明',
            onPressed: _working ? null : _share,
            icon: const Icon(Icons.share_outlined),
          ),
          IconButton(
            key: const Key('leaveProofExport'),
            tooltip: '导出请假证明',
            onPressed: _working ? null : _export,
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 56),
            child: Center(
              child: RepaintBoundary(
                key: _captureKey,
                child: LeaveProofCard(bundle: widget.bundle),
              ),
            ),
          ),
          if (_working)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x33000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }

  Future<Uint8List> _capture() async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary =
        _captureKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) throw StateError('请假证明尚未完成布局');
    final image = await boundary.toImage(pixelRatio: 2.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw StateError('请假证明图片生成失败');
    return data.buffer.asUint8List();
  }

  String get _fileName {
    final info = widget.bundle.info;
    final date = info.leaveStart.replaceAll(RegExp(r'[^0-9]'), '');
    return '请假证明_${info.appliedByUsername}_${date.isEmpty ? '记录' : date}.png';
  }

  Future<void> _share() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final bytes = await _capture();
      final result = await FileShare.shareBytes(
        bytes: bytes,
        fileName: _fileName,
        mimeType: 'image/png',
        subject: '请假证明',
        text: '智慧er江财生成的请假证明',
      );
      if (!mounted) return;
      if (result.shared) {
        _snack('已调起系统分享');
      } else if (result.savedPath != null) {
        _snack('当前平台不支持分享，已保存到 ${result.savedPath}');
      } else {
        _snack(result.error ?? '分享失败');
      }
    } catch (error) {
      if (mounted) _snack('生成请假证明失败：$error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _export() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final bytes = await _capture();
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        final path = await FilePicker.saveFile(
          dialogTitle: '导出请假证明',
          fileName: _fileName,
          type: FileType.custom,
          allowedExtensions: const ['png'],
          bytes: bytes,
        );
        if (!mounted) return;
        if (path != null) _snack('请假证明已导出');
      } else {
        final result = await FileShare.shareBytes(
          bytes: bytes,
          fileName: _fileName,
          mimeType: 'image/png',
          subject: '导出请假证明',
        );
        if (!mounted) return;
        _snack(result.ok ? '请选择文件应用保存证明' : result.error ?? '导出失败');
      }
    } catch (error) {
      if (mounted) _snack('导出请假证明失败：$error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class LeaveProofCard extends StatelessWidget {
  const LeaveProofCard({super.key, required this.bundle});

  final LeaveDetailBundle bundle;

  @override
  Widget build(BuildContext context) {
    final info = bundle.info;
    final scheme = Theme.of(context).colorScheme;
    final generated = DateTime.now();
    return Container(
      width: 680,
      color: scheme.surface,
      padding: const EdgeInsets.all(36),
      child: Material(
        color: scheme.surface,
        shape: appCardShape(context),
        child: Container(
          padding: const EdgeInsets.fromLTRB(34, 32, 34, 28),
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.verified_outlined, size: 38, color: scheme.primary),
              const SizedBox(height: 12),
              const Text(
                '请假证明',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '江西财经大学学生请假流程数据',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 26),
              Divider(color: scheme.outlineVariant),
              const SizedBox(height: 14),
              _row('申请人', '${info.appliedByName}（${info.appliedByUsername}）'),
              _row('学院', info.deptName),
              _row('班级', info.className),
              _row('请假类型', info.leaveType),
              _row('请假时间', _dateRange(info)),
              _row('请假天数', '${info.leaveDays} 天'),
              _row('是否离昌', info.leaveNanchang),
              if (info.classHours.isNotEmpty) _row('课假节次', info.classHours),
              _row('请假事由', info.reason),
              _row('审批状态', info.statusName.isEmpty ? '办理中' : info.statusName),
              _row('流程实例号', info.instanceId),
              const SizedBox(height: 18),
              Text(
                '审批记录',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              if (bundle.approvals.isEmpty)
                Text(
                  '暂未返回审批记录',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                )
              else
                for (final step in bundle.approvals)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      '• ${step.actName.isEmpty ? '审批节点' : step.actName}'
                      '${step.assignName.isEmpty ? '' : ' · ${step.assignName}'}'
                      '${step.comment.isEmpty ? '' : ' · ${step.comment}'}',
                      style: const TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                  ),
              const SizedBox(height: 24),
              Divider(color: scheme.outlineVariant),
              const SizedBox(height: 12),
              Text(
                '本证明由智慧er江财根据智慧江财学生请假流程实时数据生成，'
                '用于信息展示，不替代学校或学院出具的盖章证明。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '生成时间：${_formatTime(generated)}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, color: scheme.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(child: Text(value.isEmpty ? '—' : value)),
      ],
    ),
  );

  String _dateRange(LeaveDetailInfo info) {
    if (info.leaveEnd.isEmpty || info.leaveEnd == info.leaveStart) {
      return info.leaveStart;
    }
    return '${info.leaveStart} 至 ${info.leaveEnd}';
  }

  String _formatTime(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}';
  }
}
