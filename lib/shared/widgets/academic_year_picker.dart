import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 学年选择器的年份范围（**唯一出处**，用户 2026-10-11：「校历页顶部使用我们的通用学年选择器」
/// + 「把学年选择器的使用写入项目 agent.md」）。
///
/// 口径 = 校历 / 学期数据的可信边界：**不早于 2018、不晚于 2030**（教务系统里能查到的
/// 学期码范围）。页面**不要再各写一份** `2018` / `2030`（收敛前：成绩页硬编码两个字面量、
/// 课表页在 `ScheduleTitleBar.firstYear/lastYear` 里另存了一份）；需要按学籍裁剪时用
/// `schoolTermPickerRange(...)`（domain）算出「入学年份 ~ 当前学年」，再**夹进**这个范围。
const int kAcademicYearMin = 2018;
const int kAcademicYearMax = 2030;

/// 横向滑动学年选择器。
///
/// 组件尺寸等于高亮框尺寸（默认 122×44，[compact] 时约 100×34），年份溢出到组件外。
/// [hovered] 由父级注入，控制是否展开完整交互。
///
/// 用法（全应用统一，**别自己拼「◀ 2026-2027 ▶」**）：
/// ```dart
/// AcademicYearPicker(
///   compact: narrow,                       // 窄屏（< Breakpoints.narrow）传 true
///   initialYear: _xn,                      // 选中学年 = 起始年（2026 → 2026-2027）
///   onChanged: (y) => setState(() => _xn = y),
/// )
/// ```
/// [startYear] / [endYear] **默认就是上面那两个常量，通常不用传**（成绩页曾各写一份）。
class AcademicYearPicker extends StatefulWidget {
  final int startYear;
  final int endYear;
  final int initialYear;
  final ValueChanged<int>? onChanged;
  final ValueChanged<bool>? onHoverChanged;

  /// 紧凑形态（手机端标题栏等窄空间）：字号与高度一并收紧。
  final bool compact;

  const AcademicYearPicker({
    super.key,
    this.startYear = kAcademicYearMin,
    this.endYear = kAcademicYearMax,
    this.initialYear = 2025,
    this.onChanged,
    this.onHoverChanged,
    this.compact = false,
  });

  @override
  State<AcademicYearPicker> createState() => _AcademicYearPickerState();
}

class _AcademicYearPickerState extends State<AcademicYearPicker> {
  double get _yearW => widget.compact ? 46.0 : 56.0;
  double get _dashW => widget.compact ? 8.0 : 10.0;
  double get _height => widget.compact ? 34.0 : 44.0;
  double get _highlightFontSize => widget.compact ? 15.0 : 18.0;
  double get _dimFontSize => widget.compact ? 11.5 : 13.0;

  double get _step => _yearW + _dashW;
  double get _highlightW => _yearW * 2 + _dashW;

  double _offset = 0.0;
  double _dragStartX = 0.0;
  double _dragStartOffset = 0.0;
  int _selected = 0;
  bool _hovered = false;
  bool _dragging = false;
  bool _mouseLeft = false;

  /// 补间代次：拖动开始或发起新补间时自增，使在途的旧补间自动作废。
  int _animToken = 0;

  bool get _expanded => _hovered || _dragging;

  // endYear is the right half of the last selectable pair.
  int get _lastStartYear => widget.endYear > widget.startYear
      ? widget.endYear - 1 : widget.startYear;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialYear.clamp(widget.startYear, _lastStartYear);
    _offset = _offsetOf(_selected);
  }

  @override
  void didUpdateWidget(covariant AcademicYearPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rangeChanged =
        widget.startYear != oldWidget.startYear ||
        widget.endYear != oldWidget.endYear;
    final yearChanged = widget.initialYear != oldWidget.initialYear;
    if (!rangeChanged && !yearChanged) return;
    // 父级的学期是异步定下的（学籍 / 校历加载完成后才纠正），
    // 只读 initState 会让 picker 一直停在旧的默认学年 → 这里同步纠正。
    _animToken++; // 作废在途补间，避免它把 _offset 拉回旧年份
    _selected = (yearChanged ? widget.initialYear : _selected).clamp(
      widget.startYear,
      _lastStartYear,
    );
    _offset = _offsetOf(_selected);
  }

  double _offsetOf(int y) => (y - widget.startYear) * _step;

  int _yearAt(double offset) {
    final i = (offset / _step).round();
    return (widget.startYear + i).clamp(widget.startYear, _lastStartYear);
  }

  double get _maxOffset => _offsetOf(_lastStartYear);

  void _updateSelected() {
    final y = _yearAt(_offset);
    if (y != _selected) {
      setState(() => _selected = y);
    }
  }

  void _snap() {
    final y = _yearAt(_offset.clamp(0.0, _maxOffset));
    _selected = y;
    widget.onChanged?.call(y);
    _animateTo(_offsetOf(y));
  }

  void _animateTo(double target) {
    const d = Duration(milliseconds: 200);
    const steps = 10;
    final start = _offset;
    final delta = target - start;
    final token = ++_animToken;
    int tick = 0;
    Future.doWhile(() async {
      await Future.delayed(d ~/ steps);
      if (!mounted || token != _animToken) return false;
      tick++;
      setState(() => _offset = start + delta * (tick / steps));
      return tick < steps;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final n = widget.endYear - widget.startYear + 1;

    return Listener(
      onPointerSignal: _hovered && !_dragging
          ? (e) {
              if (e is PointerScrollEvent) {
                final dir = e.scrollDelta.dy > 0 ? 1 : -1;
                final targetYear = (_selected + dir).clamp(
                  widget.startYear,
                  _lastStartYear,
                );
                if (targetYear != _selected) {
                  _selected = targetYear;
                  widget.onChanged?.call(targetYear);
                  _animateTo(_offsetOf(targetYear));
                }
              }
            }
          : null,
      // 拖拽回调不受 _expanded 门控：触摸端没有 MouseRegion 的 hover，
      // 若门控在 _hovered 上，横向拖拽识别器压根不会注册 → 移动端划不动。
      // 手指按下横划先触发 dragStart，_dragging 置位后 _expanded 自然为 true
      // （静止无 hover 时 _expanded 仍为 false，收起态外观不变）。
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (d) {
          _animToken++; // 取消上一次 snap 补间，避免与本次拖动争抢 _offset
          _dragStartX = d.localPosition.dx;
          _dragStartOffset = _offset;
          _dragging = true;
        },
        onHorizontalDragUpdate: (d) {
          setState(() {
            _offset = _dragStartOffset - (d.localPosition.dx - _dragStartX);
            _updateSelected();
          });
        },
        onHorizontalDragEnd: (_) {
          _dragging = false;
          _snap();
          if (_mouseLeft) {
            Future.delayed(const Duration(milliseconds: 500), () {
              if (mounted && _mouseLeft && !_dragging) {
                setState(() => _hovered = false);
                widget.onHoverChanged?.call(false);
              }
            });
          }
        },
        onHorizontalDragCancel: () {
          _dragging = false;
          _animateTo(_offsetOf(_selected));
        },
        child: SizedBox(
          width: _highlightW + 4,
          height: _height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // 年份 + 连字符列表（溢出组件外）
              Positioned(
                left: -_offset + 2,
                top: 0,
                bottom: 0,
                child: Row(
                  children: [
                    for (int i = 0; i < n; i++) ...[
                      SizedBox(
                        width: _yearW,
                        child: _yearItem(
                          widget.startYear + i,
                          t,
                          highlight:
                              widget.startYear + i == _selected ||
                              widget.startYear + i == _selected + 1,
                          dimmed: !_expanded,
                        ),
                      ),
                      if (i < n - 1)
                        SizedBox(
                          width: _dashW,
                          child: _dashItem(
                            t,
                            highlight: widget.startYear + i == _selected,
                            dimmed: !_expanded,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              // 高亮框 + hover 检测
              MouseRegion(
                onEnter: (_) {
                  _mouseLeft = false;
                  setState(() => _hovered = true);
                  widget.onHoverChanged?.call(true);
                },
                onExit: (_) {
                  _mouseLeft = true;
                  if (!_dragging) {
                    setState(() => _hovered = false);
                    widget.onHoverChanged?.call(false);
                  }
                },
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: _expanded ? 1.0 : 0.0,
                  child: IgnorePointer(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: t.colorScheme.error.withValues(alpha: 0.5),
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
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

  Widget _yearItem(
    int y,
    ThemeData t, {
    required bool highlight,
    bool dimmed = false,
  }) {
    final visible = highlight || !dimmed;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: visible ? 1.0 : 0.0,
      child: Center(
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 150),
          style: TextStyle(
            fontSize: highlight ? _highlightFontSize : _dimFontSize,
            fontWeight: highlight ? FontWeight.bold : FontWeight.normal,
            color: highlight
                ? t.colorScheme.error
                : t.colorScheme.onSurface.withValues(alpha: 0.3),
          ),
          child: Text('$y'),
        ),
      ),
    );
  }

  Widget _dashItem(
    ThemeData t, {
    required bool highlight,
    bool dimmed = false,
  }) {
    final visible = highlight || !dimmed;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: visible ? 1.0 : 0.0,
      child: Center(
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 150),
          style: TextStyle(
            fontSize: highlight ? _highlightFontSize : _dimFontSize,
            fontWeight: highlight ? FontWeight.bold : FontWeight.normal,
            color: highlight
                ? t.colorScheme.error
                : t.colorScheme.onSurface.withValues(alpha: 0.3),
          ),
          child: const Text('-'),
        ),
      ),
    );
  }
}
