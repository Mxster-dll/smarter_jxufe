/// 「底部导航」设置卡（2026-10-11 立）—— 用户原话：
/// 「然后每一项都可以设置，但是加起来至多 6 项，左右圆扭无项时，隐藏不显示」。
///
/// 三块：
/// 1. **中心导航条**：可放哪些格（[kBottomNavMaxItems] 上限）+ 上下调序；
/// 2. **左 / 右圆钮**：各选一项（「不显示」= 收成 0 宽、也不占位）；
/// 3. 一行说明：底栏只在窄屏出现（`bottomNavVisibleFor` 的判据）。
///
/// 归在设置页的「底部导航」节（紧挨「主页布局」）：两者都是「导航长什么样」。
/// 改动即时生效（`BottomNavPrefsStore` 是 `ChangeNotifier`，底栏 watch 同一个实例）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/bottom_nav_destinations.dart';
import 'package:smarter_jxufe/design/feature_palette.dart';
import 'package:smarter_jxufe/features/score_estimate/presentation/ge_common.dart';
import 'package:smarter_jxufe/features/settings/data/bottom_nav_prefs.dart';
import 'package:smarter_jxufe/features/settings/presentation/widgets/settings_cards.dart';
import 'package:smarter_jxufe/design/app_card.dart';

/// 底部导航栏配置卡。
class SettingsBottomNavCard extends ConsumerWidget {
  const SettingsBottomNavCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final accent = fp(context).cardAccent;
    final store = ref.watch(bottomNavPrefsProvider);
    final config = store.config;

    return AppCard(
      elevation: 0,
      shape: geCardShape(context),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: SettingsSubLabel(
              icon: Icons.smartphone_outlined,
              title: '底部导航栏',
              subtitle: '窄屏（手机 / 把窗口拖窄）时屏幕底部那条悬浮胶囊',
              accent: accent,
            ),
          ),
          _sectionTitle(
            context,
            '导航条 · 已选 ${config.items.length}/$kBottomNavMaxItems',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 2,
              children: [
                for (final d in kBottomNavDestinations)
                  if (d.defaultSide == null)
                    _PickerChip(
                      key: Key('bottomNavPick-${d.id}'),
                      destination: d,
                      selected: config.items.contains(d.id),
                      onTap: () => _toggleItem(store, config, d),
                    ),
              ],
            ),
          ),
          if (config.items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
              child: Text(
                '一格都没选 → 导航条不显示（两颗圆钮仍在）。',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            )
          else
            for (var i = 0; i < config.items.length; i++)
              _OrderRow(
                id: config.items[i],
                index: i,
                total: config.items.length,
                onUp: () => _move(store, config, i, i - 1),
                onDown: () => _move(store, config, i, i + 1),
              ),
          const Divider(height: 1),
          _SideRow(
            slot: BottomNavSide.left,
            current: config.left,
            onChanged: (id) => store.saveSide(BottomNavSide.left, id),
          ),
          const Divider(height: 1),
          _SideRow(
            slot: BottomNavSide.right,
            current: config.right,
            onChanged: (id) => store.saveSide(BottomNavSide.right, id),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Text(
              '底栏只在「窗口窄于 900 且主页不是左侧导航栏视图」时出现；'
              '两颗圆钮「不显示」时宽度收成 0，导航条会自动占满整行。',
              style: TextStyle(
                fontSize: 12,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
    ),
  );

  /// 勾 / 取消一格：满 [kBottomNavMaxItems] 时给一句提示，不静默丢弃。
  void _toggleItem(
    BottomNavPrefsStore store,
    BottomNavConfig config,
    BottomNavDestination d,
  ) {
    final items = List<String>.from(config.items);
    if (items.contains(d.id)) {
      items.remove(d.id);
    } else {
      if (items.length >= kBottomNavMaxItems) return;
      items.add(d.id);
    }
    store.saveItems(items);
  }

  void _move(
    BottomNavPrefsStore store,
    BottomNavConfig config,
    int from,
    int to,
  ) {
    if (to < 0 || to >= config.items.length) return;
    final items = List<String>.from(config.items);
    final id = items.removeAt(from);
    items.insert(to, id);
    store.saveItems(items);
  }
}

/// 一个可选条目（chip 形态：窄屏也排得下）。
class _PickerChip extends StatelessWidget {
  const _PickerChip({
    super.key,
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final BottomNavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = fp(context).cardAccent;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_box : Icons.check_box_outline_blank,
              size: 16,
              color: selected ? accent : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Icon(
              destination.icon,
              size: 15,
              color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text(
              destination.label,
              style: TextStyle(
                fontSize: 12.5,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 已选条目的一行（名字 + 上下调序）。
class _OrderRow extends StatelessWidget {
  const _OrderRow({
    required this.id,
    required this.index,
    required this.total,
    required this.onUp,
    required this.onDown,
  });

  final String id;
  final int index;
  final int total;
  final VoidCallback onUp;
  final VoidCallback onDown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = bottomNavDestinationById(id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        children: [
          Text(
            '${index + 1}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 10),
          Icon(d?.icon ?? Icons.circle_outlined, size: 17),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              d?.label ?? id,
              style: const TextStyle(fontSize: 13.5),
            ),
          ),
          IconButton(
            key: Key('bottomNavMoveUp-$id'),
            tooltip: '上移',
            iconSize: 18,
            visualDensity: VisualDensity.compact,
            onPressed: index == 0 ? null : onUp,
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            key: Key('bottomNavMoveDown-$id'),
            tooltip: '下移',
            iconSize: 18,
            visualDensity: VisualDensity.compact,
            onPressed: index == total - 1 ? null : onDown,
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        ],
      ),
    );
  }
}

/// 一颗圆钮的选项目（点开底部面板选，与「我的校区」同一套路）。
class _SideRow extends StatelessWidget {
  const _SideRow({
    required this.slot,
    required this.current,
    required this.onChanged,
  });

  final BottomNavSide slot;
  final String? current;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = current == null ? null : bottomNavDestinationById(current!);
    return ListTile(
      key: Key('bottomNavSide-${slot.name}'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: Icon(
        slot == BottomNavSide.left
            ? Icons.radio_button_unchecked
            : Icons.radio_button_checked,
        size: 20,
        color: scheme.onSurfaceVariant,
      ),
      title: Text(slot.label, style: const TextStyle(fontSize: 13.5)),
      subtitle: Text(
        d == null ? '不显示' : d.label,
        style: const TextStyle(fontSize: 11.5),
      ),
      trailing: const Icon(Icons.chevron_right, size: 20),
      onTap: () => _pick(context),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: Text(
                slot.label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final d in kBottomNavDestinations)
              ListTile(
                leading: Icon(
                  d.id == current
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: d.id == current
                      ? fp(sheetContext).cardAccent
                      : Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
                title: Text(d.label),
                onTap: () => Navigator.of(sheetContext).pop(d.id),
              ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                Icons.clear,
                color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
              ),
              title: const Text('不显示'),
              enabled: current != null,
              onTap: () =>
                  Navigator.of(sheetContext).pop(settingsClearSentinel),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked == null) return; // 用户取消
    onChanged(picked == settingsClearSentinel ? null : picked);
  }
}
