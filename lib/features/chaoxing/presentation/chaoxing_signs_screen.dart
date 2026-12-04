/// 每门课程的签到记录：一次统计请求读取全部记录与个人状态。
/// 查询/筛选使用缓存；本课更新只读一个接口，不逐活动补查。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';

import 'package:smarter_jxufe/core/navigation/page_auto_refresh.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/features/chaoxing/data/chaoxing_repository.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_scan.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'widgets/sign_filters.dart';

class ChaoxingSignsScreen extends ConsumerStatefulWidget {
  const ChaoxingSignsScreen({super.key, this.embedded = false, this.course});

  /// 课程视图由父页面承载滚动与刷新，所有查询/覆盖提示只属于这门课。
  final ChaoxingCourse? course;

  /// 主页内嵌时由主页统一刷新，不再注册独立的自动刷新器。
  final bool embedded;

  @override
  ConsumerState<ChaoxingSignsScreen> createState() => _ChaoxingSignsScreenState();
}

class _ChaoxingSignsScreenState extends ConsumerState<ChaoxingSignsScreen> {
  PageAutoRefresher? _autoRefresh;
  String _query = '';
  ChaoxingSignFilter _filter = ChaoxingSignFilter.all;
  bool _fullUpdateRunning = false;
  final Set<String> _queryingSignKeys = {};

  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _configureAutoRefresh();
  }

  @override
  void dispose() {
    _autoRefresh?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ChaoxingSignsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.embedded != widget.embedded || oldWidget.course?.key != widget.course?.key) {
      _configureAutoRefresh();
      if (oldWidget.course?.key != widget.course?.key) {
        _query = '';
        _filter = ChaoxingSignFilter.all;
      }
    }
  }

  void _configureAutoRefresh() {
    _autoRefresh?.dispose();
    _autoRefresh = widget.embedded || widget.course != null ? null :
        (PageAutoRefresher(onRefresh: _autoRefreshAll)..start());
  }

  /// 从子页面返回 / 回前台：按主页同一口径刷一次（**受 1 分钟闸门约束**，
  /// 不传 `force` —— 自动刷新要尊重风控冷却）。
  void _autoRefreshAll() {
    if (!mounted || widget.embedded || widget.course != null) return;
    final snapshot = ref.read(chaoxingControllerProvider).valueOrNull;
    final gate = ref.read(chaoxingRefreshGateProvider);
    if (snapshot != null && !snapshot.isEmpty && !gate.allowsAutoRefresh) {
      setState(() => _now = DateTime.now());
      return;
    }
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() => _now = DateTime.now());
    await ref.read(chaoxingControllerProvider.notifier).refresh();
    if (mounted) setState(() => _now = DateTime.now());
  }

  Future<void> _loadStatus(ChaoxingSign sign) async {
    if (!_queryingSignKeys.add(sign.key)) return;
    if (mounted) {
      setState(() {});
    }
    try {
      await ref.read(chaoxingControllerProvider.notifier).loadSignDetail(sign);
    } finally {
      _queryingSignKeys.remove(sign.key);
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    }
  }

  Future<void> _queryStatusInline(ChaoxingSign sign) async {
    try {
      await _loadStatus(sign);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorText(error))),
        );
      }
    }
  }

  /// 课程内一次请求更新；兼容批量多课入口仍先说明范围。
  Future<void> _fullUpdate({required bool allCourses}) async {
    if (_fullUpdateRunning) return;
    final course = widget.course;
    final scope = ChaoxingSignRefreshScope.fromAllCourses(allCourses);
    final ok = course != null ? true : await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.sync_problem_outlined),
        title: Text(scope.title),
        content: SizedBox(
          width: 380,
          child: Text(
            scope.message,
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(scope.cancelLabel),
          ),
          TextButton(
            key: const Key('chaoxingSignFullUpdateConfirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(scope.confirmLabel),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _fullUpdateRunning = true);
    try {
      await ref.read(chaoxingControllerProvider.notifier)
          .refreshSignsFull(allCourses: course == null && allCourses, course: course);
    } finally {
      if (mounted) {
        setState(() {
          _fullUpdateRunning = false;
          _now = DateTime.now();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(chaoxingControllerProvider);
    final snapshot = async.valueOrNull ?? ChaoxingSnapshot.empty;
    final progress = ref.watch(chaoxingProgressProvider);
    final busy = _fullUpdateRunning || async.isLoading || progress != null;
    final course = widget.course;
    final result = chaoxingSignList(snapshot, course: course, query: _query,
      filter: _filter, now: _now);
    final visible = result.signs;
    final empty = result.empty;
    final coverageWarning = result.coverageWarning;

    final active = result.ongoingSigns;
    final list = ListView(
        key: PageStorageKey('chaoxingSignsList:${course?.key ?? "all"}'),
        shrinkWrap: course != null,
        primary: course == null ? null : false,
        physics: course == null ? null : const NeverScrollableScrollPhysics(),
        padding: course != null ? EdgeInsets.zero : const EdgeInsets.fromLTRB(
          FluentSpacing.lg, FluentSpacing.md, FluentSpacing.lg, 48,
        ),
        children: [
          Text('签到记录', style: FluentType.title.copyWith(color: fluent(context).textPrimary)),
          const SizedBox(height: FluentSpacing.xs),
          Text('更新时一次读取本课的签到记录与个人状态；只查询，不会执行签到。',
            style: FluentType.body.copyWith(color: fluent(context).textSecondary)),
          const SizedBox(height: FluentSpacing.md),
          if (course != null) ...[
            Align(alignment: Alignment.centerLeft, child: FluentButton(
              key: const Key('chaoxingSignFillStatus'),
              label: _fullUpdateRunning ? '正在更新…' : '更新本课签到',
              icon: Icons.refresh,
              onPressed: busy ? null : () => _fullUpdate(allCourses: false),
            )),
            const SizedBox(height: FluentSpacing.xs),
            Text('1个请求读取本课当前班级的全部记录与个人状态。',
              style: FluentType.caption.copyWith(color: fluent(context).textSecondary)),
            const SizedBox(height: FluentSpacing.md),
          ],
          ChaoxingSignFilters(
            hint: course == null ? '搜索课程、签到方式或状态' : '搜索本课签到方式或状态',
            summary: '显示 ${visible.length} / ${result.totalCount} 条 · 当前活动优先',
            query: _query,
            filter: _filter,
            onQueryChanged: (value) => setState(() => _query = value),
            onFilterChanged: (value) => setState(() {
              _filter = value;
              _now = DateTime.now();
            }),
            onReset: () => setState(() {
              _query = '';
              _filter = ChaoxingSignFilter.all;
            }),
          ),
          const SizedBox(height: FluentSpacing.md),
          if (coverageWarning != null)
            Padding(
              padding: const EdgeInsets.only(bottom: FluentSpacing.md),
              child: FluentInfoBar(
                severity: FluentInfoSeverity.warning,
                title: coverageWarning.title,
                message: coverageWarning.message,
              ),
            ),
          if (busy && progress != null && (course == null || _fullUpdateRunning)) ...[
            FluentProgressBar(value: progress.fraction, height: 4,
              semanticLabel: '签到更新进度'),
            const SizedBox(height: FluentSpacing.sm),
            Text('正在更新签到 ${progress.done}/${progress.total} 步；遇到安全验证会自动停止。',
              style: FluentType.caption.copyWith(color: fluent(context).textSecondary)),
            const SizedBox(height: FluentSpacing.md),
          ],
          if (active.isNotEmpty) ...[
            _buildActiveCard(active),
            const SizedBox(height: FluentSpacing.md),
          ],
          if (empty != null)
            ChaoxingSectionCard(
              title: '签到记录',
              children: [
                ChaoxingEmptyHint(
                  text: empty.text,
                  icon: Icons.how_to_reg_outlined,
                ),
              ],
            )
          else
            for (final group in result.historyGroups) ...[
              _buildCourseCard(group),
              const SizedBox(height: FluentSpacing.md),
            ],
          if (course == null) _buildActionsCard(snapshot, busy, progress, result.unknownCount),
        ],
      );
    // The parent course page already owns a ListView and its background.
    if (course != null) return list;
    final body = FluentPageBackground(maxContentWidth: 1000, child: list);
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('全部签到')),
      body: PaneBody(padding: EdgeInsets.zero, child: body),
    );
  }

  Widget _buildActionsCard(
    ChaoxingSnapshot snapshot,
    bool busy,
    ChaoxingProgress? progress,
    int unknown,
  ) {
    final p = fluent(context);
    final course = widget.course;
    final caption = FluentType.caption.copyWith(color: p.textTertiary);
    return ExpansionTile(
      key: const Key('chaoxingSignBulkActions'),
      tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
      initiallyExpanded: false,
      title: const Text('更多更新操作'),
      subtitle: Text(course == null
        ? '补全未知状态 $unknown 条 · 可选择包含往期课程'
        : '本课未知状态 $unknown 条 · 仅更新本课当前班级', style: caption),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
          child: Text(
            course == null
                ? '按课程批量读取记录与个人状态，每门课1个请求；含往期课程会扩大课程范围，遇安全验证停止。'
                : '只读取本课当前班级的签到记录与个人状态，遇安全验证会停止。',
            style: FluentType.caption.copyWith(height: 1.45, color: p.textSecondary),
          ),
        ),
        if (busy) ...[
          const SizedBox(height: FluentSpacing.sm),
          Padding(padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
            child: FluentProgressBar(
              value: progress?.fraction ?? 0, height: 4,
              semanticLabel: '签到更新进度',
            )),
          const SizedBox(height: FluentSpacing.xs),
          Padding(padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
            child: Text(
              '正在更新签到 ${progress?.done ?? 0}/${progress?.total ?? 0} 步；'
              '遇到学习通安全验证会停止。', style: caption)),
        ],
        Padding(
          padding: const EdgeInsets.all(FluentSpacing.md),
          child: Wrap(
            spacing: FluentSpacing.sm,
            runSpacing: FluentSpacing.xs,
            children: [
              FluentButton(
                key: const Key('chaoxingSignFillStatus'),
                label: course != null ? '更新本课签到'
                    : unknown > 0 ? '补全全部状态（$unknown 条）' : '补全全部状态',
                onPressed: busy ? null : () => _fullUpdate(allCourses: false),
              ),
              if (course == null) FluentButton(
                key: const Key('chaoxingSignFullUpdate'),
                label: '含往期课程一起更新',
                onPressed: busy ? null : () => _fullUpdate(allCourses: true),
              ),
            ],
          ),
        ),
        if (snapshot.throttled)
          Padding(padding: const EdgeInsets.fromLTRB(FluentSpacing.md, 0, FluentSpacing.md, FluentSpacing.md),
            child: Text('上一轮触发学习通安全验证，本轮沿用了上次数据；过一两分钟再试更稳。',
              style: FluentType.caption.copyWith(color: p.critical))),
      ],
    );
  }

  Widget _buildActiveCard(List<ChaoxingSign> signs) => ChaoxingSectionCard(
    title: '正在进行的签到',
    trailing: _countChip('${signs.length} 场'),
    children: [
      Text('统计接口未返回或未识别的状态仍显示“状态未知”，不会推断为未签到。',
        style: FluentType.caption.copyWith(color: fluent(context).textSecondary)),
      for (final sign in signs)
        ChaoxingSignRow(
          sign: sign,
          now: _now,
          showCourse: widget.course == null,
          onTap: () => showChaoxingSignDetail(
            context, sign, now: _now,
            onRefresh: () => _loadStatus(sign),
          ),
          onQuery: () => _queryStatusInline(sign),
          queryBusy: _queryingSignKeys.contains(sign.key),
        ),
    ],
  );

  Widget _buildCourseCard(ChaoxingSignHistoryGroup group) {
    return ChaoxingSectionCard(
      title: group.courseTitle,
      trailing: widget.course == null ? _countChip(group.summary) : null,
      children: [
        if (widget.course != null) Text(group.summary,
          style: FluentType.caption.copyWith(color: fluent(context).textSecondary)),
        for (final sign in group.signs)
          ChaoxingSignRow(
            sign: sign,
            now: _now,
            showCourse: false,
            onTap: () => showChaoxingSignDetail(
              context,
              sign,
              now: _now,
              onRefresh: () => _loadStatus(sign),
            ),
            onQuery: () => _queryStatusInline(sign),
            queryBusy: _queryingSignKeys.contains(sign.key),
          ),
      ],
    );
  }

  Widget _countChip(String text) {
    final p = fluent(context);
    return FluentTag(text: text, tone: p.accent, background: p.accentSubtle);
  }
}
