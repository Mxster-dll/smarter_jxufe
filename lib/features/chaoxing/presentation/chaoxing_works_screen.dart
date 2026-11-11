/// 完整作业列表：主页分类与独立路由共用，搜索筛选均读取本地快照。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_work_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/chaoxing_list_toolbar.dart';

export 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart' show ChaoxingWorkFilter;

class ChaoxingWorksScreen extends ConsumerStatefulWidget {
  const ChaoxingWorksScreen({super.key, this.initialFilter = ChaoxingWorkFilter.all,
    this.embedded = false, this.filterRequest = 0, this.requestedFilter});

  final ChaoxingWorkFilter initialFilter;
  final bool embedded;

  /// 主页指标卡的筛选请求版本；普通分类切换不改变它。
  final int filterRequest;
  final ChaoxingWorkFilter? requestedFilter;

  @override
  ConsumerState<ChaoxingWorksScreen> createState() => _ChaoxingWorksScreenState();
}

class _ChaoxingWorksScreenState extends ConsumerState<ChaoxingWorksScreen> {
  late ChaoxingWorkFilter _filter = widget.requestedFilter ?? widget.initialFilter;
  String _query = '';

  @override
  void didUpdateWidget(covariant ChaoxingWorksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filterRequest != widget.filterRequest &&
        widget.requestedFilter != null) {
      setState(() => _filter = widget.requestedFilter!);
    }
  }

  String _coverageSummary(ChaoxingSnapshot snapshot, int visibleCount) {
    final scope = (snapshot.courses.length - snapshot.skippedCourseKeys.length)
        .clamp(0, snapshot.courses.length);
    final unresolved = snapshot.unscannedCourseKeys.length;
    final confirmed = (scope - unresolved).clamp(0, scope);
    return '显示 $visibleCount 条 · 当下学期已确认 $confirmed/$scope 门'
      '${unresolved > 0 ? ' · 本轮未确认 $unresolved 门' : ''}'
      '${snapshot.skippedCourseKeys.isNotEmpty ? ' · 往期未扫描 ${snapshot.skippedCourseKeys.length} 门' : ''}';
  }

  String _emptyText(ChaoxingSnapshot snapshot) {
    if (_query.trim().isNotEmpty) return '没有匹配的作业，试试其他关键词';
    if (snapshot.fetchedAt == null) return '还没有读取作业清单，请先更新学习通';
    final scope = (snapshot.courses.length - snapshot.skippedCourseKeys.length)
        .clamp(0, snapshot.courses.length);
    final unresolved = snapshot.unscannedCourseKeys.length;
    final label = _filter == ChaoxingWorkFilter.all ? '作业' : '${_filter.label}作业';
    if (unresolved > 0 || snapshot.skippedCourseKeys.isNotEmpty) {
      final uncertain = [
        if (unresolved > 0) '本轮仍有 $unresolved 门课程未确认',
        if (snapshot.skippedCourseKeys.isNotEmpty)
          '${snapshot.skippedCourseKeys.length} 门往期课程未扫描',
      ].join('；');
      return '已确认扫描的当下学期课程中没有$label；$uncertain。';
    }
    return scope == 0 ? '当前没有可确认的课程作业范围。'
      : '已扫描的 $scope 门当下学期课程中没有$label。';
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(chaoxingControllerProvider).valueOrNull ?? ChaoxingSnapshot.empty;
    final now = DateTime.now();
    final works = chaoxingFilteredWorks(snapshot, filter: _filter, query: _query);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChaoxingListToolbar(
          hint: '搜索作业或课程',
          query: _query,
          hasActiveFilters: _filter != ChaoxingWorkFilter.all,
          onChanged: (q) => setState(() => _query = q),
          onReset: () => setState(() {
            _query = '';
            _filter = ChaoxingWorkFilter.all;
          }),
          summary: _coverageSummary(snapshot, works.length),
          filters: FluentSelectorBar(
            items: [for (final f in ChaoxingWorkFilter.values)
              '${f.label}（${chaoxingFilteredWorks(snapshot, filter: f).length}）'],
            selectedIndex: _filter.index,
            onChanged: (i) => setState(() => _filter = ChaoxingWorkFilter.values[i]),
          ),
        ),
        Expanded(
          child: works.isEmpty
            ? Center(child: ChaoxingEmptyHint(
                text: _emptyText(snapshot),
                icon: Icons.assignment_outlined,
              ))
            : ListView.separated(
                key: const PageStorageKey('chaoxingWorksList'),
                padding: const EdgeInsets.fromLTRB(FluentSpacing.lg, 0, FluentSpacing.lg, 48),
                itemCount: works.length,
                separatorBuilder: (_, _) => const FluentDivider(
                  indent: FluentSpacing.md, endIndent: FluentSpacing.md),
                itemBuilder: (context, i) => ChaoxingWorkRow(
                  work: works[i], now: now,
                  showCourse: i == 0 || works[i - 1].courseId != works[i].courseId,
                  onTap: () => openChaoxingWorkDetail(context, works[i], now: now),
                ),
              ),
        ),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('全部作业'), centerTitle: false),
      body: FluentPageBackground(maxContentWidth: 1000, child: body),
    );
  }
}
