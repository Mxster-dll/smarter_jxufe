import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/core/errors/app_exception.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';

/// 签到详情的唯一入口。查询只补全读取结果，始终由用户自己关闭弹窗。
Future<void> showChaoxingSignDetail(
  BuildContext context,
  ChaoxingSign sign, {
  required DateTime now,
  String? courseName,
  Future<void> Function()? onRefresh,
  bool queryOnOpen = false,
}) => showDialog<void>(
  context: context,
  builder: (_) => ChaoxingSignDetailDialog(
    sign: sign,
    now: now,
    courseName: courseName,
    onRefresh: onRefresh,
    queryOnOpen: queryOnOpen,
  ),
);

/// 按活动键监听最新快照，避免把打开弹窗时的未知状态一直留在屏幕上。
class ChaoxingSignDetailDialog extends ConsumerStatefulWidget {
  const ChaoxingSignDetailDialog({
    super.key,
    required this.sign,
    required this.now,
    this.courseName,
    this.onRefresh,
    this.queryOnOpen = false,
  });

  final ChaoxingSign sign;
  final DateTime now;
  final String? courseName;
  final Future<void> Function()? onRefresh;
  final bool queryOnOpen;

  @override
  ConsumerState<ChaoxingSignDetailDialog> createState() =>
      _ChaoxingSignDetailDialogState();
}

class _ChaoxingSignDetailDialogState
    extends ConsumerState<ChaoxingSignDetailDialog> {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final unknown = !widget.sign.statusLoaded || !widget.sign.status.isKnown;
    if (widget.queryOnOpen && unknown && widget.onRefresh != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _query();
      });
    }
  }

  ChaoxingSign _currentSign() =>
      ref.read(chaoxingControllerProvider).valueOrNull?.signs
          .where((s) => s.key == widget.sign.key && s.classId == widget.sign.classId).firstOrNull ?? widget.sign;

  Future<void> _query() async {
    if (_busy || widget.onRefresh == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onRefresh!();
      if (!mounted) return;
      final sign = _currentSign();
      if (!sign.statusLoaded || !sign.status.isKnown) {
        _error = '这次没能确认我的状态，仍显示「状态未知」。可以重试。';
      }
    } catch (error) {
      if (mounted) _error = friendlyErrorText(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sign = ref.watch(chaoxingControllerProvider.select(
      (value) => value.valueOrNull?.signs
          .where((s) => s.key == widget.sign.key && s.classId == widget.sign.classId).firstOrNull,
    )) ?? widget.sign;
    final p = fluent(context);
    final unknown = !sign.statusLoaded || !sign.status.isKnown;
    final detail = chaoxingSignDetailDisplay(sign, widget.now, courseName: widget.courseName);
    final rows = <(String, String)>[
      ('我的状态', detail.statusText),
      if (detail.signedAtText case final text?) ('签到时间', text),
      if (detail.courseName case final text?) ('课程', text),
      ('方式', detail.methodText),
      ('开始时间', detail.startAtText),
      ('结束时间', detail.endAtText),
      if (detail.durationText case final text?) ('时长', text),
      ('当前', detail.openText),
      if (detail.attendCountText case final text?) ('签到人数', text),
    ];
    return AlertDialog(
      scrollable: true,
      icon: const Icon(Icons.how_to_reg_outlined),
      title: Text(detail.methodText),
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: FluentSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(label, style: FluentType.caption.copyWith(
                        color: p.textTertiary,
                      )),
                    ),
                    Expanded(child: Text(value, style: FluentType.body)),
                  ],
                ),
              ),
            if (unknown)
              Text(
                widget.queryOnOpen
                    ? '你打开了这条记录，正在查询统计接口未能识别的个人状态（1个请求）。'
                    : '统计记录没有可识别的个人状态；点击下方按钮查询一次（1个请求）。',
                style: FluentType.caption.copyWith(
                  height: 1.4, color: p.textTertiary,
                ),
              ),
            if (_busy) ...[
              const SizedBox(height: FluentSpacing.md),
              Semantics(
                liveRegion: true,
                child: const Text('正在查询我的状态…'),
              ),
            ],
            if (_error != null && unknown) ...[
              const SizedBox(height: FluentSpacing.md),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const Key('chaoxingSignLoadError'),
                  style: FluentType.caption.copyWith(color: p.critical),
                ),
              ),
            ],
            if (!unknown)
              Semantics(
                liveRegion: true,
                child: Text(
                  '已确认：${detail.statusText}',
                  key: const Key('chaoxingSignLoadResult'),
                  style: FluentType.caption.copyWith(color: p.textSecondary),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (unknown && widget.onRefresh != null)
          TextButton(
            key: const Key('chaoxingSignLoadStatus'),
            onPressed: _busy ? null : _query,
            child: Text(_error == null ? '查询我的状态' : '重试查询我的状态'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
