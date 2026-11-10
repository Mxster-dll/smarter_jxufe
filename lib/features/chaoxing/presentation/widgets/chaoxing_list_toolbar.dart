/// 列表工具栏：本地搜索与结果说明，所有分类共用。
library;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';

class ChaoxingListToolbar extends StatelessWidget {
  const ChaoxingListToolbar({
    super.key,
    required this.hint,
    required this.onChanged,
    required this.summary,
    this.filters,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final String summary;
  final Widget? filters;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return Padding(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('chaoxingListSearch'),
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: p.controlDefault,
              border: const OutlineInputBorder(
                borderRadius: FluentRadius.controlAll,
              ),
            ),
          ),
          if (filters != null) ...[
            const SizedBox(height: FluentSpacing.md),
            filters!,
          ],
          const SizedBox(height: FluentSpacing.sm),
          Text(summary, style: FluentType.caption.copyWith(color: p.textSecondary)),
        ],
      ),
    );
  }
}
