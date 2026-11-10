import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/detail_layout.dart';
import 'package:smarter_jxufe/features/chaoxing/data/anti_corruption/chaoxing_course_material_parser.dart';

class ChaoxingCourseMaterials extends ConsumerWidget {
  const ChaoxingCourseMaterials({super.key, required this.course});
  final ChaoxingCourse course;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final material = ref.watch(chaoxingCourseMaterialProvider(course.courseId));
    return material.when(
      loading: () => chaoxingDetailLoading(context, '正在取资料清单…（1 个请求）'),
      error: (e, _) => chaoxingDetailError(
        context,
        '资料没取到',
        e,
        () => ref.invalidate(chaoxingCourseMaterialProvider(course.courseId)),
      ),
      data: (data) => _materialView(context, data),
    );
  }

  Widget _materialView(BuildContext context, ChaoxingCourseMaterial data) {
    final p = fluent(context);
    if (data.isEmpty) {
      return chaoxingDetailPlain(context, '这门课的资料页里没有可解析的条目（可能是空目录）。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentCard(
          padding: const EdgeInsets.symmetric(vertical: FluentSpacing.sm),
          child: Column(
            children: [
              for (var i = 0; i < data.rows.length; i++) ...[
                if (i > 0) const FluentDivider(),
                _materialRow(context, data.rows[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: FluentSpacing.sm),
        Text(
          '资料清单仅供查看，不提供移动 / 删除；'
          '文件本体要回学习通下载。',
          style: FluentType.caption.copyWith(height: 1.45, color: p.textTertiary),
        ),
      ],
    );
  }

  Widget _materialRow(BuildContext context, ChaoxingMaterialRow row) {
    final p = fluent(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: FluentSpacing.md,
        vertical: FluentSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_iconOf(row.extension), size: 18, color: p.textTertiary),
          const SizedBox(width: FluentSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FluentType.body.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: FluentSpacing.xs),
                Text(
                  [
                    if (row.size.isNotEmpty) row.size,
                    if (row.creator.isNotEmpty) row.creator,
                    if (row.time.isNotEmpty) row.time,
                  ].join(' · '),
                  style: FluentType.caption.copyWith(color: p.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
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
