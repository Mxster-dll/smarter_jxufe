/// 通知完整列表：本地检索、未读筛选；阅读不写入学习通已读状态。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';
import 'package:smarter_jxufe/features/chaoxing/data/providers/chaoxing_providers.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice_display.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_common.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_notice_detail_screen.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/widgets/chaoxing_list_toolbar.dart';

class ChaoxingNoticesScreen extends ConsumerStatefulWidget {
  const ChaoxingNoticesScreen({super.key, this.embedded = false,
    this.filterRequest = 0, this.requestedFilter});
  final bool embedded;

  /// 主页指标卡的筛选请求版本；普通分类切换不改变它。
  final int filterRequest;
  final int? requestedFilter;

  @override
  ConsumerState<ChaoxingNoticesScreen> createState() => _ChaoxingNoticesScreenState();
}

class _ChaoxingNoticesScreenState extends ConsumerState<ChaoxingNoticesScreen> {
  String _query = '';
  late int _filter = widget.requestedFilter ?? 0;

  @override
  void didUpdateWidget(covariant ChaoxingNoticesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filterRequest != widget.filterRequest &&
        widget.requestedFilter != null) {
      setState(() => _filter = widget.requestedFilter!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(chaoxingControllerProvider).valueOrNull;
    final now = DateTime.now();
    final filter = switch (_filter) {
      1 => ChaoxingNoticeFilter.unread,
      2 => ChaoxingNoticeFilter.pinned,
      _ => ChaoxingNoticeFilter.all,
    };
    final list = chaoxingNoticeList(snapshot, filter: filter, query: _query);
    final notices = list.notices;
    final warningText = list.warningText;
    final empty = list.empty;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
      ChaoxingListToolbar(
        hint: '搜索通知、发件人或正文',
        query: _query,
        hasActiveFilters: _filter != 0,
        onChanged: (q) => setState(() => _query = q),
        onReset: () => setState(() { _query = ''; _filter = 0; }),
        summary: list.summary,
        filters: FluentSelectorBar(
          items: [for (final option in list.filterOptions) option.text],
          selectedIndex: _filter,
          onChanged: (i) => setState(() => _filter = i),
        ),
      ),
      if (warningText != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.lg),
          child: FluentInfoBar(severity: FluentInfoSeverity.warning,
            message: warningText),
        ),
      Expanded(child: empty != null
        ? Center(child: ChaoxingEmptyHint(
            text: empty.text,
            icon: Icons.notifications_none,
          ))
        : ListView.separated(
            key: const PageStorageKey('chaoxingNoticesList'),
            padding: const EdgeInsets.fromLTRB(FluentSpacing.lg, 0, FluentSpacing.lg, 48),
            itemCount: notices.length,
            separatorBuilder: (_, _) => const FluentDivider(indent: FluentSpacing.md, endIndent: FluentSpacing.md),
            itemBuilder: (context, i) => ChaoxingNoticeRow(
              notice: notices[i], now: now, snippetLength: chaoxingFullNoticeSnippetLength,
              onTap: () => openChaoxingNoticeDetail(context, notices[i]),
            ),
          )),
    ]);
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('通知消息'), centerTitle: false),
      body: FluentPageBackground(maxContentWidth: 1000, child: body),
    );
  }
}
