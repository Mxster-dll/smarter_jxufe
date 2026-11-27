import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/core/platform/file_share.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';

class ChaoxingCourseMaterials extends ConsumerStatefulWidget {
  const ChaoxingCourseMaterials({super.key, required this.course});
  final ChaoxingCourse course;

  @override
  ConsumerState<ChaoxingCourseMaterials> createState() =>
      _ChaoxingCourseMaterialsState();
}

class _ChaoxingCourseMaterialsState extends ConsumerState<ChaoxingCourseMaterials> {
  final List<ChaoxingCourseMaterial> _parents = [];
  ChaoxingCourseMaterial? _openedFolder;
  final Set<String> _busyKeys = {};

  ChaoxingCourse get course => widget.course;

  @override
  Widget build(BuildContext context) {
    final material = ref.watch(chaoxingCourseMaterialProvider(course.courseId));
    return material.when(
      loading: () => chaoxingDetailLoading(context, '正在取资料清单…（1 个请求）'),
      error: (e, _) => chaoxingDetailError(
        context,
        '资料没取到',
        e,
        () => ref.invalidate(chaoxingCourseMaterialProvider(course.courseId)),
      ),
      data: (data) => _materialView(context, _openedFolder ?? data),
    );
  }

  Widget _materialView(BuildContext context, ChaoxingCourseMaterial data) {
    final p = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_parents.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
            child: Row(children: [
              IconButton(
                tooltip: '返回上一级资料夹',
                onPressed: _goBack,
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(child: Text(data.folderName.isEmpty ? '课程资料' : data.folderName,
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary))),
            ]),
          ),
        if (data.isEmpty)
          chaoxingDetailPlain(context, '这个资料夹里没有可解析的条目。')
        else
          FluentCard(
            padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
            child: Column(children: [
              for (var i = 0; i < data.rows.length; i++) ...[
                if (i > 0) const FluentDivider(),
                _materialRow(context, data, data.rows[i]),
              ],
            ]),
          ),
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '仅提供站方标记允许下载的文件；资料夹可进入查看。不会移动或删除课程资料。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  Widget _materialRow(BuildContext context, ChaoxingCourseMaterial material,
      ChaoxingMaterialRow row) {
    final p = fluent(context);
    final busy = _busyKeys.contains(row.dataId);
    final isFolder = row.isFolder;
    return InkWell(
      onTap: isFolder && !busy ? () => unawaited(_openFolder(material, row)) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md,
          vertical: FluentSpacing.sm),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: FluentSpacing.xs),
            child: Icon(isFolder ? Icons.folder_outlined : _iconOf(row.extension),
              size: 20, color: p.textTertiary)),
          const SizedBox(width: FluentSpacing.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(row.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: FluentType.body.copyWith(color: p.textPrimary)),
              const SizedBox(height: FluentSpacing.xs),
              Text([
                if (row.size.isNotEmpty && row.size != '-') row.size,
                if (row.creator.isNotEmpty) row.creator,
                if (row.time.isNotEmpty) row.time,
                if (!isFolder && !row.canDownload) '不可下载',
              ].join(' · '), style: FluentType.caption.copyWith(color: p.textTertiary)),
            ])),
          if (isFolder)
            IconButton(tooltip: '打开资料夹', onPressed: busy ? null : () => unawaited(_openFolder(material, row)),
              icon: const Icon(Icons.chevron_right))
          else
            IconButton(
              tooltip: row.canDownload ? '下载 ${row.name}' : '该资料不可下载',
              onPressed: busy || !row.canDownload ? null : () => unawaited(_download(material, row)),
              icon: busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(row.canDownload ? Icons.download_outlined : Icons.block_outlined),
            ),
        ]),
      ),
    );
  }

  Future<void> _openFolder(ChaoxingCourseMaterial current, ChaoxingMaterialRow row) async {
    if (_busyKeys.contains(row.dataId)) return;
    setState(() => _busyKeys.add(row.dataId));
    try {
      final repository = await ref.read(chaoxingRepositoryProvider.future);
      final next = await repository.courseMaterial(course, current: current, folder: row);
      if (!mounted) return;
      _parents.add(current);
      setState(() => _openedFolder = next);
    } catch (error) {
      if (mounted) _showMessage(friendlyErrorText(error));
    } finally {
      _busyKeys.remove(row.dataId);
      if (mounted) setState(() {});
    }
  }

  void _goBack() {
    if (_parents.isEmpty) return;
    setState(() => _openedFolder = _parents.removeLast());
  }

  Future<void> _download(ChaoxingCourseMaterial material, ChaoxingMaterialRow row) async {
    if (!row.canDownload || !_busyKeys.add(row.dataId)) return;
    setState(() {});
    try {
      final repository = await ref.read(chaoxingRepositoryProvider.future);
      final file = await repository.downloadCourseMaterial(course,
        material: material, row: row);
      if (!mounted) return;
      final result = await FileShare.shareBytes(
        bytes: file.bytes, fileName: file.fileName, mimeType: file.mimeType,
        subject: file.fileName,
      );
      if (!mounted) return;
      if (!result.ok) {
        _showMessage(result.error ?? '下载完成，但保存失败');
      } else if (result.savedPath != null && !FileShare.isSupported) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('已保存：${file.fileName}'),
            persist: false,
            action: SnackBarAction(label: '打开', onPressed: () => unawaited(
            FileShare.openFile(result.savedPath!))),
        ));
      } else {
        _showMessage('已交给系统处理：${file.fileName}');
      }
    } catch (error) {
      if (mounted) _showMessage(friendlyErrorText(error));
    } finally {
      _busyKeys.remove(row.dataId);
      if (mounted) setState(() {});
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
  /// 按扩展名给图标（不用 emoji）。
  IconData _iconOf(String ext) {
    if (const {'mp4', 'avi', 'mov', 'mkv', 'flv'}.contains(ext)) {
      return Icons.movie_outlined;
    }
    if (const {'mp3', 'wav', 'm4a'}.contains(ext)) return Icons.audiotrack_outlined;
    if (const {'png', 'jpg', 'jpeg', 'gif', 'webp'}.contains(ext)) {
      return Icons.image_outlined;
    }
    if (const {'ppt', 'pptx'}.contains(ext)) return Icons.slideshow_outlined;
    if (const {'xls', 'xlsx'}.contains(ext)) return Icons.table_chart_outlined;
    if (const {'zip', 'rar', '7z'}.contains(ext)) return Icons.folder_zip_outlined;
    if (const {'pdf', 'doc', 'docx', 'txt', 'md'}.contains(ext)) {
      return Icons.description_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

}
