import 'package:flutter/material.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/app_theme.dart';

import '../domain/material_award_bridge.dart';

Future<void> saveMaterialAwardReview(
  BuildContext context,
  Future<void> Function() save,
) async {
  try {
    await save();
  } on AppException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(friendlyErrorText(error))),
    );
  }
}

/// Why materials didn't count, with a restore action only for ignored entries.
class MaterialAwardReconciliation<T> extends StatelessWidget {
  const MaterialAwardReconciliation({
    super.key,
    required this.links,
    required this.ignoredMaterialIds,
    required this.onRestore,
    required this.keyPrefix,
    required this.ignoredDescription,
    this.skippedDescription,
    this.separateWithDivider = false,
  });

  final List<MaterialAwardLink<T>> links;
  final Set<String> ignoredMaterialIds;
  final ValueChanged<String> onRestore;
  final String keyPrefix;
  final String ignoredDescription;
  final String? skippedDescription;
  final bool separateWithDivider;

  @override
  Widget build(BuildContext context) {
    final materials = splitIgnoredMaterials(links, ignoredMaterialIds);
    final detailStyle = TextStyle(
      fontSize: 11.5,
      height: 1.5,
      color: AppColors.textMuted(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (materials.ignored.isNotEmpty)
          _section(
            context,
            key: Key('${keyPrefix}IgnoredMaterials'),
            title: '已忽略 ${materials.ignored.length} 条',
            description: ignoredDescription,
            detailStyle: detailStyle,
            rows: [
              for (final link in materials.ignored) _restoreRow(link, detailStyle),
            ],
          ),
        if (materials.skipped.isNotEmpty)
          _section(
            context,
            key: Key('${keyPrefix}SkippedMaterials'),
            title: '材料库里还有 ${materials.skipped.length} 条没算进来',
            description: skippedDescription,
            detailStyle: detailStyle,
            rows: [
              for (final link in materials.skipped)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '· ${link.material.displayName}：${link.reason ?? '未识别'}',
                    style: detailStyle,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _section(
    BuildContext context, {
    required Key key,
    required String title,
    required String? description,
    required TextStyle detailStyle,
    required List<Widget> rows,
  }) => Column(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 10),
      if (separateWithDivider) ...[
        Divider(height: 1, color: AppColors.hairline(context)),
        const SizedBox(height: 8),
      ],
      Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.textBase(context),
        ),
      ),
      if (description != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(description, style: detailStyle),
        ),
      ...rows,
    ],
  );

  Widget _restoreRow(MaterialAwardLink<T> link, TextStyle style) {
    final material = link.material;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '· ${material.displayName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          TextButton.icon(
            key: Key('${keyPrefix}RestoreMaterial-${material.id}'),
            onPressed: () => onRestore(material.id),
            icon: const Icon(Icons.undo, size: 14),
            label: const Text('恢复'),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 26),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
