/// 分类列表共用的搜索、过滤重置和覆盖范围摘要。
library;

import 'package:flutter/material.dart';
import 'package:smarter_jxufe/design/fluent/fluent.dart';

class ChaoxingListToolbar extends StatefulWidget {
  const ChaoxingListToolbar({
    super.key,
    required this.hint,
    required this.onChanged,
    required this.summary,
    this.query = '',
    this.hasActiveFilters = false,
    this.onReset,
    this.filters,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final String summary;
  final String query;
  final bool hasActiveFilters;
  final VoidCallback? onReset;
  final Widget? filters;

  @override
  State<ChaoxingListToolbar> createState() => _ChaoxingListToolbarState();
}

class _ChaoxingListToolbarState extends State<ChaoxingListToolbar> {
  late final TextEditingController _query = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(covariant ChaoxingListToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_query.text != widget.query) {
      _query.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _query.clear();
    widget.onChanged('');
  }

  void _reset() {
    if (widget.onReset != null) {
      widget.onReset!();
    } else {
      _clearQuery();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final active = widget.query.isNotEmpty || widget.hasActiveFilters;
    return Padding(
      padding: const EdgeInsets.all(FluentSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('chaoxingListSearch'),
            controller: _query,
            onChanged: widget.onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: widget.hint,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: widget.query.isEmpty ? null : IconButton(
                key: const Key('chaoxingClearSearch'),
                tooltip: '清空搜索',
                onPressed: _clearQuery,
                icon: const Icon(Icons.close),
              ),
              filled: true,
              fillColor: p.controlDefault,
              border: const OutlineInputBorder(
                borderRadius: FluentRadius.controlAll,
              ),
            ),
          ),
          if (widget.filters != null) ...[
            const SizedBox(height: FluentSpacing.md),
            widget.filters!,
          ],
          const SizedBox(height: FluentSpacing.sm),
          Row(children: [
            Expanded(child: Text(widget.summary,
              style: FluentType.caption.copyWith(color: p.textSecondary))),
            if (active) TextButton.icon(
              key: const Key('chaoxingResetListConditions'),
              onPressed: _reset,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
              label: const Text('清除条件'),
            ),
          ]),
        ],
      ),
    );
  }
}
