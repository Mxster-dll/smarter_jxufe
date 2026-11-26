import 'package:flutter/material.dart';

/// A softly inset, single-selection control for short mutually exclusive sets.
///
/// The rail shrink-wraps by default and fills the available width under tight
/// constraints. Keep labels short; on narrow screens they can wrap to two lines.
class AppSegmentedControl<T> extends StatelessWidget {
  const AppSegmentedControl({
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
    this.emptySelectionAllowed = false,
    this.axis = Axis.horizontal,
    super.key,
  });

  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>>? onSelectionChanged;
  final bool emptySelectionAllowed;
  final Axis axis;

  static const _capsule = StadiumBorder();

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final horizontal = axis == Axis.horizontal;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final options = [
      for (final segment in segments) _option(theme, duration, segment),
    ];
    final side = BorderSide(color: colors.outlineVariant);

    // Intrinsic sizing resolves a finite width in a horizontal scroll view or
    // a Row and lets the rail participate in AlertDialog's intrinsic layout.
    return IntrinsicWidth(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colors.surfaceContainerHigh,
          shape: horizontal
              ? StadiumBorder(side: side)
              : RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(31),
                  side: side,
                ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: horizontal
              ? IntrinsicHeight(
                  child: Row(
                    spacing: 6,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final option in options) Expanded(child: option)],
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: options,
                ),
        ),
      ),
    );
  }

  Widget _option(ThemeData theme, Duration duration, ButtonSegment<T> segment) {
    final colors = theme.colorScheme;
    final isSelected = selected.contains(segment.value);
    final changeSelection = segment.enabled ? onSelectionChanged : null;
    final isEnabled = changeSelection != null;
    final hasAccent = isSelected && isEnabled;
    final foreground = hasAccent ? colors.onPrimary : colors.onSurfaceVariant;
    final fill = !isSelected
        ? Colors.transparent
        : (hasAccent ? colors.primary : colors.surfaceContainerHighest);
    final child = Semantics(
      button: true,
      selected: isSelected,
      enabled: isEnabled,
      inMutuallyExclusiveGroup: true,
      child: AnimatedContainer(
        duration: duration,
        decoration: ShapeDecoration(
          shape: _capsule,
          shadows: hasAccent
              ? [
                  BoxShadow(
                    color: colors.primary.withValues(alpha: .18),
                    blurRadius: 7,
                    offset: const Offset(0, 2),
                  ),
                ]
              : const [],
        ),
        child: Material(
          animationDuration: duration,
          color: fill,
          shape: _capsule,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: changeSelection == null
                ? null
                : () {
                    if (!isSelected) {
                      changeSelection({segment.value});
                    } else if (emptySelectionAllowed) {
                      changeSelection(<T>{});
                    }
                  },
            customBorder: _capsule,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (segment.icon != null) ...[
                      IconTheme(
                        data: IconThemeData(color: foreground, size: 18),
                        child: segment.icon!,
                      ),
                      if (segment.label != null) const SizedBox(width: 4),
                    ],
                    if (segment.label != null)
                      Flexible(
                        child: DefaultTextStyle(
                          style: theme.textTheme.labelLarge!.copyWith(
                            color: foreground,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          child: segment.label!,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final tooltip = segment.tooltip;
    final option = tooltip == null ? child : Tooltip(message: tooltip, child: child);
    return isEnabled ? option : Opacity(opacity: .55, child: option);
  }
}
