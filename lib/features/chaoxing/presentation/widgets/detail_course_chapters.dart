import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/core/network/cas_browser_session.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/core/web/in_app_web_screen.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/features/auth/data/providers/auth_repository_for_account_provider.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_endpoints.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_session.dart';
import 'package:smarter_jxufe/core/platform/file_share.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_teaching_material_preview_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/data/teaching_material_pages.dart';
import 'package:smarter_jxufe/features/materials/data/images_to_pdf.dart';

class ChaoxingCourseChapters extends ConsumerWidget {
  const ChaoxingCourseChapters({super.key, required this.course});
  final ChaoxingCourse course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(chaoxingCourseProgressProvider(course.courseId));
    return progress.when(
      loading: () => chaoxingDetailLoading(context, '正在取章节与任务点进度…（1 个请求）'),
      error: (e, _) => chaoxingDetailError(
        context,
        '章节进度没取到',
        e,
        () => ref.invalidate(chaoxingCourseProgressProvider(course.courseId)),
      ),
      data: (data) => _chapterView(context, data, ref),
    );
  }

  Widget _chapterView(BuildContext context, ChaoxingCourseProgress data, WidgetRef ref) {
    final p = fluent(context);
    if (!data.hasData) {
      return chaoxingDetailPlain(context, '学习通这一页没有给出可解析的章节（可能是空的目录）。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentCard(
          padding: const EdgeInsets.all(FluentSpacing.lg),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: CircularProgressIndicator(
                        value: data.percent / 100,
                        strokeWidth: 6,
                        backgroundColor: p.controlSecondary,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          data.percent >= 100 ? p.success : p.accent,
                        ),
                      ),
                    ),
                    Text(
                      '${data.percent}%',
                      style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FluentSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('任务点进度', style: FluentType.bodyStrong.copyWith(color: p.textPrimary)),
                    const SizedBox(height: FluentSpacing.xs),
                    Text(
                      '已完成 ${data.donePoints} / ${data.totalPoints}'
                      '${data.pendingSections.isEmpty ? ' · 都做完了' : ' · ${data.pendingSections.length} 节有未完成任务点'}',
                      style: FluentType.caption.copyWith(color: p.textTertiary),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('chaoxingRefreshCourseProgress'),
                tooltip: '重新取章节进度（1 个请求）',
                icon: Icon(Icons.refresh, size: 18, color: p.textTertiary),
                onPressed: () =>
                    ref.invalidate(chaoxingCourseProgressProvider(course.courseId)),
              ),
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.md),
        FluentCard(
          padding: const EdgeInsets.all(FluentSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < data.chapters.length; i++) ...[
                if (i > 0) const SizedBox(height: FluentSpacing.lg),
                _chapterTile(context, data.chapters[i], data, ref),
              ],
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '学习通一次只返回一章，下面显示本次读取到的章节；'
          '「待完成任务点」与作业能否打开直接相关 —— 任务点没做完，学习通会拦住对应作业。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  Widget _chapterTile(BuildContext context, ChaoxingChapter chapter,
      ChaoxingCourseProgress data, WidgetRef ref) {
    final p = fluent(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                chapter.display,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: FluentType.bodyStrong.copyWith(color: p.textPrimary),
              ),
            ),
            const SizedBox(width: FluentSpacing.sm),
            FluentTag(
              text: chapter.complete
                  ? '已完成'
                  : '${chapter.donePoints}/${chapter.totalPoints}',
              tone: chapter.complete ? p.success : p.textSecondary,
              background: chapter.complete ? p.successBg : p.controlSecondary,
            ),
          ],
        ),
        const SizedBox(height: FluentSpacing.sm),
        ClipRRect(
          borderRadius: FluentRadius.controlAll,
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                Expanded(
                  flex: chapter.percent <= 0 ? 0 : chapter.percent,
                  child: Container(color: chapter.complete ? p.success : p.accent),
                ),
                Expanded(
                  flex: 100 - chapter.percent <= 0 ? 0 : 100 - chapter.percent,
                  child: Container(color: p.controlSecondary),
                ),
              ],
            ),
          ),
        ),
        if (chapter.sections.isNotEmpty) ...[
          const SizedBox(height: FluentSpacing.sm),
          for (final s in chapter.sections)
            Padding(
              padding: const EdgeInsets.only(bottom: FluentSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    s.cleared ? Icons.check_circle_outline : Icons.circle_outlined,
                    size: 16,
                    color: s.cleared ? p.success : p.cautionDeep,
                  ),
                  const SizedBox(width: FluentSpacing.sm),
                  Expanded(
                    child: Text(s.display, style: FluentType.body.copyWith(color: p.textPrimary)),
                  ),
                  if (!s.cleared)
                    Text(
                      '${s.pendingPoints} 个待完成',
                      style: FluentType.caption.copyWith(color: p.cautionDeep),
                    ),
                   if (s.canOpen)
                     IconButton(
                       key: ValueKey('chaoxingOpenTaskPoint:${s.knowledgeId}'),
                       tooltip: '查看任务点',
                       icon: Icon(Icons.open_in_new_outlined, size: 18, color: p.accent),
                       onPressed: () => _openTaskPoint(context, ref, data, s),
                     ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _openTaskPoint(BuildContext context, WidgetRef ref,
      ChaoxingCourseProgress data, ChaoxingChapterSection section) async {
    if (!section.canOpen || data.enc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('这个任务点缺少可靠查看地址')),
      );
      return;
    }
    final chapter = data.chapters.firstWhere(
      (item) => item.sections.contains(section),
      orElse: () => data.chapters.first,
    );
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ChaoxingTeachingMaterialPreviewScreen(
        courseName: course.displayName,
        chapter: chapter,
        section: section,
        onLoadPages: () => _loadTaskPointPages(context, ref, data, section),
        onExportPdf: (pages) => _exportTeachingMaterial(
          context,
          pages: pages,
          title: section.name,
        ),
      ),
    ));
  }

  Future<List<Uint8List>> _loadTaskPointPages(BuildContext context, WidgetRef ref,
      ChaoxingCourseProgress data, ChaoxingChapterSection section) async {
      final account = ref.read(currentAccountProvider);
      final auth = await ref.read(
        authRepositoryForAccountProvider(account).future,
      );
      final result = await auth.ensureTgcFor(ChaoxingEndpoints.casServiceUrl);
      final tgc = result.fold(
        (failure) => throw ChaoxingPageException('统一认证登录态不可用：${failure.message}'),
        (value) => value,
      );
      final target = Uri.https(ChaoxingEndpoints.moocHost,
          ChaoxingEndpoints.moocStudentStudyPath, {
        'chapterId': section.knowledgeId,
        'courseId': course.courseId,
        'clazzid': course.classId,
        'cpi': course.cpi,
        'enc': data.enc,
        'mooc2': '1',
        'hidetype': '0',
        'fanyaVersion': '0',
      });
      final transfer = Uri.https(ChaoxingEndpoints.moocHost,
          ChaoxingEndpoints.moocTransferPath, {
        'moocId': course.courseId,
        'clazzid': course.classId,
        'linkTime': '${DateTime.now().millisecondsSinceEpoch}',
        'ut': 's',
        'refer': target.toString(),
      });
      if (!context.mounted) throw StateError('课件预览已关闭');
      final request = EmbeddedWebRequest(
        title: section.name,
        url: transfer.toString(),
        cookies: [casTgcCookie(tgc)],
        captureTeachingMaterialPages: true,
      );
      // The WebView is only a background collector. Keep the native slide
      // preview visible while it loads, then remove this transparent route
      // when the probe has been collected.
      final probe = await Navigator.of(context).push<Object?>(
        PageRouteBuilder<Object?>(
          opaque: false,
          barrierColor: Colors.transparent,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, _, _) =>
              ref.read(webViewScreenBuilderProvider)(request),
        ),
      );
      if (probe == null) {
        throw const FormatException('学习通没有返回课件页面，可能是页面加载失败');
      }
      if (probe is Map) {
        final details = probe['captureDiagnostic'];
        if (details is String) {
          throw FormatException('未识别到课件页面（$details）');
        }
      }
      final pages = parseTeachingMaterialProbe(probe);
      final repository = await ref.read(chaoxingRepositoryProvider.future);
      final imageBytes = <Uint8List>[];
      for (final page in pages) {
        final file = await repository.downloadTeachingMaterialPage(
          url: page.url.toString(),
          referer: target.toString(),
          pageNumber: page.number,
        );
        if (!file.isImage) {
          throw FormatException('第 ${page.number} 页没有下载到图片');
        }
        imageBytes.add(file.bytes);
      }
      return imageBytes;
  }

  Future<void> _exportTeachingMaterial(
    BuildContext context,
    {
    required List<Uint8List> pages,
    required String title,
  }) async {
    final pdf = await imagesToPdf(pages, sourceName: 'chaoxing-slides');
    final safeTitle = title
        .replaceAll(RegExp(r'[<>:"/\\|?*\u0000-\u001f]'), '_')
        .trim();
    final stamp = DateTime.now().toIso8601String().replaceAll(
      RegExp(r'[-:]|\.\d+'),
      '',
    );
    final result = await FileShare.shareBytes(
      bytes: pdf,
      fileName: '${safeTitle.isEmpty ? '教学课件' : safeTitle}_$stamp.pdf',
      mimeType: 'application/pdf',
      subject: title,
    );
    if (!result.ok) throw StateError(result.error ?? 'PDF 保存失败');
    if (context.mounted) {
      final location = result.savedPath == null ? '' : '：${result.savedPath}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导出 ${pages.length} 页 PDF$location')),
      );
    }
  }
}
