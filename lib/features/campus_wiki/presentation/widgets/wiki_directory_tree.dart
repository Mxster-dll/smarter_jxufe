import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_theme.dart';

import '../../domain/campus_wiki_page.dart';

/// 目录树（递归展开）：一个「页」一行，可展开 / 选中。
///
/// 触摸口径（AGENTS §3「交互必须触摸可用」）：**整行可点 = 选中**，
/// 展开/收起是行首那枚独立的小按钮 —— 不做 hover 门控、不依赖长按。
class WikiDirectoryTree extends StatelessWidget {
  final CampusWikiPage root;

  /// 已展开的页 id 集合。
  final Set<String> expanded;

  /// 当前选中的页 id（高亮）。
  final String? selectedId;

  final ValueChanged<CampusWikiPage> onSelect;
  final ValueChanged<CampusWikiPage> onToggle;

  /// 是否把 [root] 自己那一行也画出来（根就是「江财校园百科」总标题）。
  final bool showRoot;

  const WikiDirectoryTree({
    super.key,
    required this.root,
    required this.expanded,
    required this.onSelect,
    required this.onToggle,
    this.selectedId,
    this.showRoot = false,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    if (showRoot) rows.add(_row(context, root, 0));
    for (final c in root.children) {
      _walk(context, c, 1, rows);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }

  void _walk(
    BuildContext context,
    CampusWikiPage page,
    int depth,
    List<Widget> out,
  ) {
    out.add(_row(context, page, depth));
    if (expanded.contains(page.id)) {
      for (final c in page.children) {
        _walk(context, c, depth + 1, out);
      }
    }
  }

  Widget _row(BuildContext context, CampusWikiPage page, int depth) {
    final scheme = Theme.of(context).colorScheme;
    final active = page.id == selectedId;
    final open = expanded.contains(page.id);
    final indent = 8.0 + depth * 14.0;
    return Material(
      color: active
          ? AppColors.tint(context, scheme.primary, 0.10)
          : Colors.transparent,
      child: InkWell(
        onTap: () => onSelect(page),
        child: Padding(
          padding: EdgeInsets.only(left: indent, right: 8),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                height: 34,
                child: page.hasChildren
                    ? IconButton(
                        key: Key('wikiDirToggle-${page.id}'),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 22,
                          height: 22,
                        ),
                        splashRadius: 16,
                        tooltip: open ? '收起' : '展开',
                        onPressed: () => onToggle(page),
                        icon: Icon(
                          open ? Icons.expand_more : Icons.chevron_right,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 2),
              if (page.icon.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(page.icon, style: const TextStyle(fontSize: 13)),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Text(
                    page.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? scheme.primary : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
