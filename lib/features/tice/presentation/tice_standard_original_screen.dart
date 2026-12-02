import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/design/pane_chrome.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/rules/domain/doc_blocks.dart';
import 'package:smarter_jxufe/features/rules/presentation/widgets/doc_table.dart';
import 'package:smarter_jxufe/features/tice/data/tice_standard_document.dart';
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

  static const assetPath = TiceStandardDocument.assetPath;

  @override
  State<TiceStandardOriginalScreen> createState() =>
      _TiceStandardOriginalScreenState();
}

class _TiceStandardOriginalScreenState
    extends State<TiceStandardOriginalScreen> {
  late Future<TiceStandardDocument> _document = _loadDocument();
  var _section = TiceStandardSection.intro;

  Future<TiceStandardDocument> _loadDocument() async =>
      TiceStandardDocument.decode(
        await (widget.documentLoader?.call() ??
            rootBundle.loadString(TiceStandardOriginalScreen.assetPath)),
      );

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
                for (final section in TiceStandardSection.values)
                  ChoiceChip(
                    key: ValueKey('ticeOriginalSection_${section.index}'),
                    label: Text(section.label),
                    selected: section == _section,
                    onSelected: (_) => setState(() => _section = section),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<TiceStandardDocument>(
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
                final selected = document.blocks(_section);
                return SelectionArea(
                  child: ListView.builder(
                    key: ValueKey('ticeOriginalBody_${_section.index}'),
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

  Widget _sourceHeader(BuildContext context, TiceStandardDocument document) {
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
              document.title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              '教育部官方附件 · 正文与表格原生排版',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Text(
              '来源：${document.source}',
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
          TiceStandardSection.values.any((s) => s.heading == text) ||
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
