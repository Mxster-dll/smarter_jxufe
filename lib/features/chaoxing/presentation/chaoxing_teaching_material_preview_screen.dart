import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';

/// Native Flutter slide viewer. The original slide images are shown unchanged.
class ChaoxingTeachingMaterialPreviewScreen extends StatefulWidget {
  const ChaoxingTeachingMaterialPreviewScreen({
    super.key,
    required this.courseName,
    required this.chapter,
    required this.section,
    required this.onLoadPages,
    this.onExportPdf,
  });

  final String courseName;
  final ChaoxingChapter chapter;
  final ChaoxingChapterSection section;
  final Future<List<Uint8List>> Function() onLoadPages;
  final Future<void> Function(List<Uint8List> pages)? onExportPdf;

  @override
  State<ChaoxingTeachingMaterialPreviewScreen> createState() =>
      _ChaoxingTeachingMaterialPreviewScreenState();
}

class _ChaoxingTeachingMaterialPreviewScreenState
    extends State<ChaoxingTeachingMaterialPreviewScreen> {
  List<Uint8List>? _pages;
  Object? _error;
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPages());
  }

  Future<void> _loadPages() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final pages = await widget.onLoadPages();
      if (!mounted) return;
      if (pages.isEmpty) throw const FormatException('课件没有可显示的页面');
      setState(() {
        _pages = List<Uint8List>.unmodifiable(pages);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _export() async {
    final pages = _pages;
    final callback = widget.onExportPdf;
    if (pages == null || callback == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      await callback(pages);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('PDF 导出失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final pages = _pages;
    return Scaffold(
      appBar: AppBar(
        title: const Text('课件预览'),
        centerTitle: false,
        actions: [
          if (pages != null && widget.onExportPdf != null)
            IconButton(
              key: const Key('chaoxingExportTeachingMaterial'),
              tooltip: '导出课件 PDF',
              onPressed: _exporting ? null : _export,
              icon: _exporting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: FluentPageBackground(
          maxContentWidth: 1100,
          child: _loading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('正在读取课件页面…'),
                    ],
                  ),
                )
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          size: 40,
                          color: p.textSecondary,
                        ),
                        const SizedBox(height: 12),
                        Text('课件页面加载失败', style: FluentType.title),
                        const SizedBox(height: 8),
                        Text(_error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 20),
                        FluentButton(
                          key: const Key('chaoxingTeachingMaterialRetry'),
                          label: '重试',
                          icon: Icons.refresh,
                          onPressed: _loadPages,
                        ),
                      ],
                    ),
                  ),
                )
              : CustomScrollView(
                  key: const Key('chaoxingTeachingMaterialPages'),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                 '${widget.courseName} · ${widget.chapter.display} · ${widget.section.display}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: FluentType.bodyStrong.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '${pages!.length} 页',
                              style: FluentType.caption.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: pages.length,
                      itemBuilder: (context, index) => Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                 '第 ${index + 1} 页',
                                style: FluentType.caption.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                            ClipRRect(
                              borderRadius: FluentRadius.controlAll,
                              child: ColoredBox(
                                color: Colors.white,
                                child: Image.memory(
                                  pages[index],
                                   key: ValueKey('chaoxingSlidePage:${index + 1}'),
                                  fit: BoxFit.contain,
                                  gaplessPlayback: true,
                                   errorBuilder: (_, _, _) => const SizedBox(
                                    height: 180,
                                    child: Center(
                                      child: Icon(Icons.broken_image_outlined),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
