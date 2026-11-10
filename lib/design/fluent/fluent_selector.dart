import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'fluent_tokens.dart';

/// 控件共用的键盘与无障碍动作。视觉尺寸不变，触摸平台扩展到 48 命中区。
///
/// 放在手势表面外层：命中新增留白时也能激活，避免只增加布局而没扩大点击区。
class FluentKeyboardAction extends StatefulWidget {
  const FluentKeyboardAction({
    super.key,
    required this.child,
    required this.onActivate,
    this.label,
    this.selected,
  });

  final Widget child;
  final VoidCallback? onActivate;
  final String? label;
  final bool? selected;

  @override
  State<FluentKeyboardAction> createState() => _FluentKeyboardActionState();
}

class _FluentKeyboardActionState extends State<FluentKeyboardAction> {
  bool _showFocus = false;
  bool _hasFocus = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onActivate != null;
    final touch = switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS || TargetPlatform.fuchsia => true,
      _ => false,
    };
    return Semantics(
      button: true,
      enabled: enabled,
      focusable: enabled,
      focused: _hasFocus,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: widget.onActivate,
      child: FocusableActionDetector(
        enabled: enabled,
        onFocusChange: (value) => setState(() => _hasFocus = value),
        onShowFocusHighlight: (value) => setState(() => _showFocus = value),
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onActivate?.call();
            return null;
          }),
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onActivate,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: FluentRadius.controlAll,
              border: _showFocus && enabled
                  ? Border.all(color: fluent(context).accent, width: 2)
                  : null,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: touch ? 48 : 0,
                minHeight: touch ? 48 : 0,
              ),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 页内分类条（WinUI 3 `SelectorBar` 的等效件）。
///
/// Fluent 语法里「切换同一页的内容视图」用 `SelectorBar`：一排文字项 + 选中项下方
/// 一条 2px accent 短横。**刻意不做成药丸 / 分段胶囊** —— 那是 Material 的
/// `SegmentedButton` 语法，`docs/agents/13` 的硬约束里明令不要。
///
/// 触摸可用：手势挂 `GestureDetector`，`MouseRegion` 只做 hover 增强（§3 硬约定）。
/// 窄面板**换行**而不是横向滚动（条目藏在滚动区外 = 点不到；侧栏内嵌模式的面板
/// 可能只有 300 多逻辑像素宽，4~5 个条目横排必溢出）。
class FluentSelectorBar extends StatelessWidget {
  const FluentSelectorBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
  });

  /// 条目文案（可带计数，如 `已完成（1）`）。
  final List<String> items;

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            children: [
              for (var i = 0; i < items.length; i++)
                FluentSelectorItem(
                  label: items[i],
                  selected: i == selectedIndex,
                  onTap: () => onChanged(i),
                ),
            ],
          ),
          // 整条底轨：1px 发丝线，横贯可用宽度（不随条目宽度收缩）。
          Container(height: 1, color: p.strokeDivider),
        ],
      ),
    );
  }
}

/// 分类条里的一项（也可单独用：如「全部课程」页按学期筛那一行）。
class FluentSelectorItem extends StatefulWidget {
  const FluentSelectorItem({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<FluentSelectorItem> createState() => _FluentSelectorItemState();
}

class _FluentSelectorItemState extends State<FluentSelectorItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final style = widget.selected ? FluentType.bodyStrong : FluentType.body;
    return FluentKeyboardAction(
      onActivate: widget.onTap,
      label: widget.label,
      selected: widget.selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
            excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: FluentMotion.fast,
            curve: FluentMotion.easyEase,
            // 上下各 12：文字 20 + 12×2 + 指示条 2 = 46，触摸友好；左右 12 是
            // SelectorBar 的规范内边距（再宽就会把 5 个条目挤出窄面板）。
            padding: const EdgeInsets.symmetric(horizontal: FluentSpacing.md),
            color: _hovered && !widget.selected
                ? p.controlSecondary
                : Colors.transparent,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: FluentSpacing.md),
                Text(
                  widget.label,
                  style: style.copyWith(
                    color: widget.selected ? p.textPrimary : p.textSecondary,
                  ),
                ),
                const SizedBox(height: FluentSpacing.md),
                SizedBox(
                  height: 2,
                  child: Center(
                    widthFactor: 1,
                    child: AnimatedContainer(
                      duration: FluentMotion.normal,
                      curve: FluentMotion.easyEase,
                      width: widget.selected ? 20 : 0,
                      height: 2,
                      color: p.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
    );
  }
}

/// Fluent「可点行」的**表面层**：hover / pressed 填充 + 4px 圆角 + 真实指针手势。
///
/// 与 [FluentListRow] 的分工：那个是**固定版式**（标题 / 说明 / 尾部值一行到底）；
/// 本件把版式交给调用方 —— 学习通那边的行要「标题 + 状态标签 + 两行元信息」这种
/// 自定义排布，硬塞进 `description` 一个字符串会丢信息。
/// `FluentListRow` 本身就是本件 + 一个固定的三栏 `Row`（避免两份 hover 逻辑）。
class FluentTappableRow extends StatefulWidget {
  const FluentTappableRow({
    super.key,
    required this.child,
    this.onTap,
    this.minHeight = 52,
    this.padding = const EdgeInsets.symmetric(
      horizontal: FluentSpacing.md,
      vertical: FluentSpacing.sm,
    ),
    this.margin = const EdgeInsets.symmetric(horizontal: FluentSpacing.xs),
  });

  final Widget child;
  final VoidCallback? onTap;
  final double minHeight;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  State<FluentTappableRow> createState() => _FluentTappableRowState();
}

class _FluentTappableRowState extends State<FluentTappableRow> {
  bool _hovered = false;
  bool _pressed = false;

  void _set({bool? hovered, bool? pressed}) {
    if (!mounted) return;
    setState(() {
      if (hovered != null) _hovered = hovered;
      if (pressed != null) _pressed = pressed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = fluent(context);
    final fill = widget.onTap == null ? Colors.transparent : _pressed
        ? p.controlTertiary
        : (_hovered ? p.controlSecondary : Colors.transparent);
    final row = AnimatedContainer(
      duration: FluentMotion.fast,
      curve: FluentMotion.easyEase,
      margin: widget.margin,
      padding: widget.padding,
      constraints: BoxConstraints(minHeight: widget.minHeight),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: FluentRadius.controlAll,
      ),
      child: widget.child,
    );
    if (widget.onTap == null) return row;
    return FluentKeyboardAction(
      onActivate: widget.onTap,
      child: MouseRegion(
        cursor: widget.onTap == null
            ? MouseCursor.defer
            : SystemMouseCursors.click,
        onEnter: (_) => _set(hovered: true),
        onExit: (_) => _set(hovered: false, pressed: false),
        child: widget.onTap == null
            ? row
            : GestureDetector(
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => _set(pressed: true),
                onTapUp: (_) => _set(pressed: false),
                onTapCancel: () => _set(pressed: false),
                onTap: widget.onTap,
                child: row,
              ),
        ),
    );
  }
}

/// Fluent 状态标签（WinUI `InfoBadge` 的等效件）：4px 圆角 + 语义色淡底 + 12/600。
///
/// 与旧写的「999 药丸」的区别是**硬约束**：Fluent 只有两档圆角（控件 4 / 浮层 8），
/// 药丸（`circular(999)`）不在其中。
class FluentTag extends StatelessWidget {
  const FluentTag({
    super.key,
    required this.text,
    required this.tone,
    this.background,
  });

  final String text;

  /// 前景色（同时也是默认淡底的来源）。
  final Color tone;

  /// 显式底色（不传 = [tone] 的 12% 淡染）。
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: FluentSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: background ?? tone.withValues(alpha: 0.12),
        borderRadius: FluentRadius.controlAll,
      ),
      child: Text(
        text,
        style: FluentType.caption.copyWith(
          fontWeight: FontWeight.w600,
          color: tone,
        ),
      ),
    );
  }
}
