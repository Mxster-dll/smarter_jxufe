import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/rules/domain/doc_blocks.dart';
import 'package:smarter_jxufe/features/rules/presentation/widgets/doc_table.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_standard_sheet.dart';

/// 官方附件完整正文的本地原生阅读页；原文资源不参与体测计分。
class TiceStandardOriginalScreen extends StatefulWidget {
  const TiceStandardOriginalScreen({
    super.key,
    required this.sex,
    required this.level,
    this.documentLoader,
  });

  final TiceSex sex;
  final TiceYearLevel level;
  final Future<String> Function()? documentLoader;

  static const assetPath = 'assets/tice/standard_original.json';

  @override
  State<TiceStandardOriginalScreen> createState() =>
      _TiceStandardOriginalScreenState();
}

class _TiceStandardOriginalScreenState
    extends State<TiceStandardOriginalScreen> {
  late Future<Map<String, dynamic>> _document = _loadDocument();
  int _section = 0;
  static const _labels = ['说明', '指标与权重', '评分表', '附表'];
  static const _headings = ['一、说明', '二、单项指标与权重', '三、评分表', '附表：'];

  Future<Map<String, dynamic>> _loadDocument() async =>
      jsonDecode(
            await (widget.documentLoader?.call() ??
                rootBundle.loadString(TiceStandardOriginalScreen.assetPath)),
          )
          as Map<String, dynamic>;

  Future<void> _openTable() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => TiceStandardScreen(
        sex: widget.sex,
        level: widget.level,
        initialKind: TiceItemKind.vitalCapacity,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: paneAppBar(context, title: const Text('国家学生体质健康标准 · 原文')),
    body: SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < _labels.length; i++)
                  ChoiceChip(
                    key: ValueKey('ticeOriginalSection_$i'),
                    label: Text(_labels[i]),
                    selected: i == _section,
                    onSelected: (_) => setState(() => _section = i),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
              future: _document,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return AppErrorState(
                    title: '原文未能加载',
                    error: snapshot.error!,
                    onRetry: () => setState(() => _document = _loadDocument()),
                  );
                }
                final document = snapshot.data;
                if (document == null) return const AppLoadingState();
                final blocks = (document['blocks'] as List)
                    .cast<Map<String, dynamic>>();
                final start = blocks.indexWhere(
                  (b) => b['text'] == _headings[_section],
                );
                final next = _section == _headings.length - 1
                    ? -1
                    : blocks.indexWhere(
                        (b) => b['text'] == _headings[_section + 1],
                      );
                final selected = start < 0
                    ? <Map<String, dynamic>>[]
                    : blocks.sublist(start, next < 0 ? blocks.length : next);
                return SelectionArea(
                  child: ListView.builder(
                    key: ValueKey('ticeOriginalBody_$_section'),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: selected.length + 1,
                    itemBuilder: (context, index) => index == 0
                        ? _sourceHeader(context, document)
                        : _block(context, selected[index - 1]),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: OutlinedButton.icon(
              key: const Key('ticeOriginalOpenStandardTable'),
              onPressed: _openTable,
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('查看大学评分标准表'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _sourceHeader(BuildContext context, Map<String, dynamic> document) {
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${document['title']}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              '教育部官方附件 · 正文与表格原生排版',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Text(
              '来源：${document['source']}',
              style: TextStyle(fontSize: 11, color: scheme.outline),
            ),
          ],
        ),
      ),
    );
  }

  Widget _block(BuildContext context, Map<String, dynamic> block) {
    if (block['type'] == 'paragraph') {
      final text = block['text'] as String;
      final heading =
          _headings.contains(text) ||
          text.startsWith('表') ||
          text.startsWith('附表') ||
          text.startsWith('（一）') ||
          text.startsWith('（二）');
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
        child: heading
            ? appSectionTitle(context, text: text)
            : Text(text, style: const TextStyle(fontSize: 14, height: 1.65)),
      );
    }
    final rows = (block['rows'] as List)
        .map((row) => (row as List).cast<String>())
        .toList();
    final spans = <int, TableSpan>{};
    for (final entry in ((block['spans'] as Map?) ?? const {}).entries) {
      final size = entry.value as List;
      spans[int.parse('${entry.key}')] = TableSpan(
        size[0] as int,
        size[1] as int,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DocTable(
        data: TableData(
          headers: rows.first,
          rows: rows.skip(1).toList(),
          spans: spans,
        ),
        cellFontSize: 12,
      ),
    );
  }
}
