import 'package:flutter/material.dart';

/// A softly inset, single-selection control for short mutually exclusive sets.
///
/// The rail sizes itself to its options instead of distributing them across the
/// available width. Horizontal options stay on one row and scroll when needed.
class AppSegmentedControl<T> extends StatefulWidget {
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

  @override
  State<AppSegmentedControl<T>> createState() => _AppSegmentedControlState<T>();
}

class _AppSegmentedControlState<T> extends State<AppSegmentedControl<T>> {
  final _railKey = GlobalKey();
  final Map<T, GlobalKey> _optionKeys = {};
  Map<T, Rect> _optionRects = {};
  bool _hasMeasured = false;

  static const _capsule = StadiumBorder();

  @override
  Widget build(BuildContext context) {
    final segments = widget.segments;
    if (segments.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final horizontal = widget.axis == Axis.horizontal;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    _optionKeys.removeWhere((value, _) => !segments.any((s) => s.value == value));
    final options = [
      for (final segment in segments)
        _option(theme, duration, segment, _keyFor(segment.value)),
    ];
    final side = BorderSide(color: colors.outlineVariant);
    final selectedRect = widget.selected.isEmpty
        ? null
        : _optionRects[widget.selected.first];
    _scheduleMeasure();

    // Intrinsic sizing keeps the rail content-sized when it fits, while the
    // horizontal viewport allows a single row to scroll when it does not.
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      heightFactor: 1,
      child: IntrinsicWidth(
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: colors.surfaceContainerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(31),
              side: side,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: SingleChildScrollView(
              scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
              child: Stack(
                key: _railKey,
                clipBehavior: Clip.none,
                children: [
                  if (selectedRect != null)
                    AnimatedPositioned.fromRect(
                      rect: selectedRect,
                      duration: _hasMeasured ? duration : Duration.zero,
                      curve: Curves.easeInOutCubic,
                      child: IgnorePointer(
                        child: Material(
                          key: const ValueKey('app-segmented-highlight'),
                          color: colors.primary,
                          shape: _capsule,
                          elevation: 2,
                        ),
                      ),
                    ),
                  horizontal
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: options,
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 6,
                          children: options,
                        ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  GlobalKey _keyFor(T value) => _optionKeys.putIfAbsent(value, GlobalKey.new);

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rail = _railKey.currentContext?.findRenderObject();
      if (rail is! RenderBox || !rail.hasSize) return;
      final origin = rail.localToGlobal(Offset.zero);
      final rects = <T, Rect>{};
      for (final entry in _optionKeys.entries) {
        final object = entry.value.currentContext?.findRenderObject();
        if (object is RenderBox && object.hasSize) {
          final topLeft = object.localToGlobal(Offset.zero) - origin;
          rects[entry.key] = topLeft & object.size;
        }
      }
      if (_rectsEqual(_optionRects, rects)) return;
      setState(() {
        _optionRects = rects;
        _hasMeasured = true;
      });
    });
  }

  bool _rectsEqual(Map<T, Rect> a, Map<T, Rect> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  Widget _option(
    ThemeData theme,
    Duration duration,
    ButtonSegment<T> segment,
    GlobalKey optionKey,
  ) {
    final colors = theme.colorScheme;
    final isSelected = widget.selected.contains(segment.value);
    final changeSelection = segment.enabled ? widget.onSelectionChanged : null;
    final isEnabled = changeSelection != null;
    final foreground = isSelected && isEnabled
        ? colors.onPrimary
        : colors.onSurfaceVariant;
    final child = Semantics(
      button: true,
      selected: isSelected,
      enabled: isEnabled,
      inMutuallyExclusiveGroup: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 44),
        child: Material(
          type: MaterialType.transparency,
          child: _CapsuleInkWell(
            capsuleKey: optionKey,
            onTap: changeSelection == null
                ? null
                : () {
                    if (!isSelected) {
                      changeSelection({segment.value});
                    } else if (widget.emptySelectionAllowed) {
                      changeSelection(<T>{});
                    }
                  },
            customBorder: _capsule,
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Material(
                key: optionKey,
                type: MaterialType.transparency,
                shape: _capsule,
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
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
                        AnimatedDefaultTextStyle(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          style: theme.textTheme.labelLarge!.copyWith(
                            color: foreground,
                            fontWeight:
                                isSelected ? FontWeight.w600 : FontWeight.w500,
                          ),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child: segment.label!,
                        ),
                    ],
                  ),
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

// Keep the larger hit target, but paint ink over the same capsule that the
// sliding selection measures.
class _CapsuleInkWell extends InkWell {
  const _CapsuleInkWell({
    required this.capsuleKey,
    required super.onTap,
    required super.customBorder,
    required super.child,
  });

  final GlobalKey capsuleKey;

  @override
  RectCallback getRectCallback(RenderBox referenceBox) => () {
        final capsule = capsuleKey.currentContext?.findRenderObject();
        if (capsule is! RenderBox || !capsule.attached || !capsule.hasSize) {
          return Rect.zero;
        }
        return capsule.localToGlobal(Offset.zero, ancestor: referenceBox) &
            capsule.size;
      };
}
