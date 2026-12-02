import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'chaoxing_list_toolbar.dart';

class ChaoxingSignFilters extends StatelessWidget {
  const ChaoxingSignFilters({
    super.key,
    required this.summary,
    required this.query,
    required this.filter,
    required this.onQueryChanged,
    required this.onFilterChanged,
    required this.onReset,
    this.hint = '搜索课程、签到方式或状态',
  });

  final String hint;
  final String summary;
  final String query;
  final ChaoxingSignFilter filter;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<ChaoxingSignFilter> onFilterChanged;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) => ChaoxingListToolbar(
    hint: hint,
    query: query,
    hasActiveFilters: filter != ChaoxingSignFilter.all,
    onChanged: onQueryChanged,
    onReset: onReset,
    summary: summary,
    filters: FluentSelectorBar(
      key: const Key('chaoxingSignFilter'),
      items: [for (final value in ChaoxingSignFilter.values) value.label],
      selectedIndex: filter.index,
      onChanged: (index) => onFilterChanged(ChaoxingSignFilter.values[index]),
    ),
  );
}
