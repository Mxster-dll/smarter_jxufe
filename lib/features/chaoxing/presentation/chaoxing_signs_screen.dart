/// 学习通 · 「全部签到」页（按课程分组 + 手动全量更新）。
///
/// 用户 2026-10-09：「我希望还能接入学习通里的签到记录」；拍板：**主页区块 + 独立页**、
/// 自动刷新**只扫本学期课程**、**允许手动全量更新**。
///
/// 成本口径（决定这一页的两个按钮长什么样）：
/// - 自动刷新（进页面/返回/1 分钟闸门）：签到清单 **1 请求 / 课**，只扫本学期；
/// - 手动「补全全部状态」：清单 + **逐活动**查我的状态（**1 请求 / 活动**）；
/// - 手动「含往期课程」：连**全部课程**的清单一起扫（课程数 × 1 请求）。
///
/// ⚠ 学习通有请求配额（实测 ≈60 个/窗口就回验证码页），所以两个手动动作都要
/// 先弹确认、跑的时候显示进度、撞风控立刻收手（仓库层已实现），并把
/// 「已拿到的照算」如实说 —— 详见 `docs/agents/30` 与 `chaoxing_limits.dart`。
///
/// 2026-10-11 起整页 Fluent（§13）：动作卡与按课分组的卡片都是 `ChaoxingSectionCard`
/// （内部 `FluentCard`），两个手动动作换成 `FluentButton`（主/次分明），
/// 进度条换成 `FluentProgressBar`。**键与文案一个都没动**（守卫钉着）。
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
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'widgets/sign_filters.dart';

class ChaoxingSignsScreen extends ConsumerStatefulWidget {
  const ChaoxingSignsScreen({super.key, this.embedded = false});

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
    if (oldWidget.embedded != widget.embedded) _configureAutoRefresh();
  }

  void _configureAutoRefresh() {
    _autoRefresh?.dispose();
    _autoRefresh = widget.embedded ? null :
        (PageAutoRefresher(onRefresh: _autoRefreshAll)..start());
  }

  /// 从子页面返回 / 回前台：按主页同一口径刷一次（**受 1 分钟闸门约束**，
  /// 不传 `force` —— 自动刷新要尊重风控冷却）。
  void _autoRefreshAll() {
    if (!mounted || widget.embedded) return;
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

  /// 手动全量更新（清单 + 状态）。[allCourses] = 含往期课程。
  Future<void> _fullUpdate({required bool allCourses}) async {
    if (_fullUpdateRunning) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.sync_problem_outlined),
        title: Text(allCourses ? '含往期课程更新？' : '补全全部签到状态？'),
        content: SizedBox(
          width: 380,
          child: Text(
            allCourses
                ? '会把全部课程（含往期学期）的签到清单重新取一遍，再逐条补「我的状态」。\n\n'
                      '学习通有请求配额：约 60 个请求就会回验证码页（实测），'
                      '所以这次可能只完成一部分 —— 已拿到的照算，剩下的下次再补。'
                : '会逐条打开每个签到活动的详情页来取「我的状态」（1 个活动 = 1 个请求）。\n\n'
                      '学习通有请求配额：约 60 个请求就会回验证码页（实测），'
                      '所以这次可能只完成一部分 —— 已拿到的照算，剩下的下次再补。',
            style: const TextStyle(fontSize: 13, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const Key('chaoxingSignFullUpdateConfirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('开始更新'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _fullUpdateRunning = true);
    try {
      await ref.read(chaoxingControllerProvider.notifier)
          .refreshSignsFull(allCourses: allCourses);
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
    final courseNames = {
      for (final c in snapshot.courses) c.courseId: c.name,
    };

    final failedCourseNames = snapshot.failedSignCourseKeys
        .map((key) => courseNames[key.split('/').first] ?? '')
        .where((name) => name.isNotEmpty).toSet();
    final failedCourseNote = failedCourseNames.isEmpty
        ? '' : '受影响课程：${failedCourseNames.join('、')}。';
    final visible = filterChaoxingSigns(
      snapshot.signs,
      query: _query,
      filter: _filter,
      now: _now,
      courseNames: courseNames,
    );
    final active = visible.where((sign) => sign.isOpenAt(_now)).toList();
    final byCourse = <String, List<ChaoxingSign>>{};
    for (final sign in visible.where((item) => !item.isOpenAt(_now))) {
      byCourse.putIfAbsent(sign.courseId, () => []).add(sign);
    }
    final body = FluentPageBackground(
      maxContentWidth: 1000,
      child: ListView(
        key: const PageStorageKey('chaoxingSignsList'),
        padding: const EdgeInsets.fromLTRB(
          FluentSpacing.lg, FluentSpacing.md, FluentSpacing.lg, 48,
        ),
        children: [
          Text('签到记录', style: FluentType.title.copyWith(color: fluent(context).textPrimary)),
          const SizedBox(height: FluentSpacing.xs),
          Text('只查询记录，不会执行签到；单条状态由你按需查询。',
            style: FluentType.body.copyWith(color: fluent(context).textSecondary)),
          const SizedBox(height: FluentSpacing.md),
          ChaoxingSignFilters(
            summary: '显示 ${visible.length} / ${snapshot.signs.length} 条 · 当前活动优先',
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
          if (snapshot.failedSignCourseKeys.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: FluentSpacing.md),
              child: FluentInfoBar(
                severity: FluentInfoSeverity.warning,
                title: '部分签到记录未更新',
                message: '${snapshot.failedSignCourseKeys.length} 门课的签到清单本轮没取到，'
                    '已有记录沿用上次数据。$failedCourseNote',
              ),
            ),
          if (busy && progress != null) ...[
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
          if (visible.isEmpty)
            ChaoxingSectionCard(
              title: '签到记录',
              children: [
                ChaoxingEmptyHint(
                  text: snapshot.signs.isNotEmpty
                      ? '没有符合搜索或筛选条件的签到记录。'
                      : snapshot.failedSignCourseKeys.isEmpty
                          ? '还没有签到记录；部分课程可能尚未扫描到。'
                          : '签到清单暂不可用：${snapshot.failedSignCourseKeys.length} 门课失败，'
                              '保留上次数据供查看。',
                  icon: Icons.how_to_reg_outlined,
                ),
              ],
            )
          else
            for (final entry in byCourse.entries) ...[
              _buildCourseCard(
                courseNames[entry.key] ?? entry.value.first.courseName,
                entry.value,
              ),
              const SizedBox(height: FluentSpacing.md),
            ],
          _buildActionsCard(snapshot, busy, progress),
        ],
      ),
    );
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
  ) {
    final p = fluent(context);
    final unknown = snapshot.unknownSignStatusCount;
    final caption = FluentType.caption.copyWith(color: p.textTertiary);
    return ExpansionTile(
      key: const Key('chaoxingSignBulkActions'),
      tilePadding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
      initiallyExpanded: false,
      title: const Text('更多更新操作'),
      subtitle: Text('补全未知状态 $unknown 条 · 可选择包含往期课程', style: caption),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
          child: Text(
            '手动补全会逐活动查询；含往期课程会额外扫描更大范围。每次都先确认，遇安全验证会停止，已拿到的结果保留。',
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
                label: unknown > 0 ? '补全全部状态（$unknown 条）' : '补全全部状态',
                onPressed: busy ? null : () => _fullUpdate(allCourses: false),
              ),
              FluentButton(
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
      Text('清单不含个人状态；“状态未知”不等于未签到。',
        style: FluentType.caption.copyWith(color: fluent(context).textSecondary)),
      for (final sign in signs)
        ChaoxingSignRow(
          sign: sign,
          now: _now,
          onTap: () => showChaoxingSignDetail(
            context, sign, now: _now,
            onRefresh: () => _loadStatus(sign),
          ),
          onQuery: () => _queryStatusInline(sign),
          queryBusy: _queryingSignKeys.contains(sign.key),
        ),
    ],
  );

  Widget _buildCourseCard(
    String courseName,
    List<ChaoxingSign> signs,
  ) {
    return ChaoxingSectionCard(
      title: courseName.isEmpty ? '（未知课程）' : courseName,
      trailing: _countChip(chaoxingSignCourseSummary(signs)),
      children: [
        for (final sign in signs)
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
