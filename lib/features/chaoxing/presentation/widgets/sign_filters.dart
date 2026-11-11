import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'chaoxing_list_toolbar.dart';

/// 「已知」要求取到且认出状态，读过详情但解析未知仍属于待确认。
enum ChaoxingSignFilter {
  all('全部'),
  unknown('状态未知'),
  known('状态已知'),
  ongoing('进行中');

  const ChaoxingSignFilter(this.label);
  final String label;

  bool matches(ChaoxingSign sign, DateTime now) => switch (this) {
    all => true,
    unknown => !sign.statusLoaded || !sign.status.isKnown,
    known => sign.statusLoaded && sign.status.isKnown,
    ongoing => sign.isOpenAt(now),
  };
}

/// 签到列表只读查询；嵌入主页与独立页共用，不增加请求。
List<ChaoxingSign> filterChaoxingSigns(
  Iterable<ChaoxingSign> signs, {
  required String query,
  required ChaoxingSignFilter filter,
  required DateTime now,
  Map<String, String> courseNames = const {},
}) {
  final result = signs.where((sign) => filter.matches(sign, now) &&
      chaoxingMatchesQuery(query, [
        sign.typeName,
        sign.courseName,
        courseNames[sign.courseId] ?? '',
        sign.statusLoaded && sign.status.isKnown ? sign.status.label : '状态未知',
      ])).toList();
  result.sort((a, b) {
    final aOpen = a.isOpenAt(now), bOpen = b.isOpenAt(now);
    if (aOpen != bOpen) return aOpen ? -1 : 1;
    final aStart = a.startAt, bStart = b.startAt;
    if (aStart == null && bStart == null) return a.key.compareTo(b.key);
    if (aStart == null) return 1;
    if (bStart == null) return -1;
    return bStart.compareTo(aStart);
  });
  return result;
}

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
