/// 教学计划宽表：按单元格的 row / column / rowSpan / columnSpan 绝对定位。
///
/// 为什么不用 `Table`：它不支持 rowspan；教务 S20109 的两层合并表头
/// （`colspan` + 行内合并）必须保留原布局。
///
/// 交互：
/// - 表头行在竖直方向冻结，正文单独纵向滚动；
/// - 整张表共用一条横向滚动位置（表头跟着左右移动）；
/// - 触摸 / 鼠标 / 触控板都可拖动，横向与纵向滚动条常显；
/// - 129 行 × 16+ 列一次性布局，不依赖 WebView 或第三方表格。
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/features/ims/teaching_plan/domain/teaching_plan_report.dart';

class TeachingPlanTable extends StatefulWidget {
  const TeachingPlanTable({super.key, required this.report});

  final TeachingPlanReport report;

  @override
  State<TeachingPlanTable> createState() => _TeachingPlanTableState();
}

class _TeachingPlanTableState extends State<TeachingPlanTable> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _vertical = ScrollController();

  _TeachingPlanLayout? _layout;
  TeachingPlanReport? _layoutReport;

  @override
  void didUpdateWidget(covariant TeachingPlanTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.report, widget.report)) {
      _layout = null;
      _layoutReport = null;
    }
  }

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    if (report.rows <= 0 || report.columns <= 0) {
      return const SizedBox.shrink();
    }
    if (!identical(_layoutReport, report) || _layout == null) {
      _layout = _TeachingPlanLayout.build(report);
      _layoutReport = report;
    }
    final layout = _layout!;

    return Semantics(
      container: true,
      label:
          '教学计划表，共 ${report.rows} 行、${report.columns} 列，'
          '表头固定在顶部，可左右和上下滑动',
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          scrollbars: false,
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
          },
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stickyHeader =
                layout.headerRows > 0 &&
                layout.headerHeight <= constraints.maxHeight * 0.45;
            final headerRows = stickyHeader ? layout.headerRows : 0;
            final headerHeight = stickyHeader ? layout.headerHeight : 0.0;
            final bodyViewportHeight = math.max(
              0.0,
              constraints.maxHeight - headerHeight,
            );
            // layout.bodyHeight 已经扣掉表头；不冻结表头时表头也属于正文，
            // 滚动范围必须把这段高度加回来，否则末行会被截断。
            final bodyContentHeight = stickyHeader
                ? layout.bodyHeight
                : layout.headerHeight + layout.bodyHeight;
            final needsHorizontal = layout.totalWidth > constraints.maxWidth;
            final needsVertical = bodyContentHeight > bodyViewportHeight;

            final body = Expanded(
              child: SingleChildScrollView(
                controller: _vertical,
                child: SizedBox(
                  width: layout.totalWidth,
                  height: bodyContentHeight + 10,
                  child: _buildGrid(
                    context,
                    layout: layout,
                    firstRow: headerRows,
                    lastRow: report.rows,
                  ),
                ),
              ),
            );

            return Scrollbar(
              controller: _vertical,
              thumbVisibility: needsVertical,
              thickness: 8,
              radius: const Radius.circular(4),
              notificationPredicate: (notification) =>
                  notification.metrics.axis == Axis.vertical,
              child: Scrollbar(
                controller: _horizontal,
                thumbVisibility: needsHorizontal,
                thickness: 8,
                radius: const Radius.circular(4),
                notificationPredicate: (notification) =>
                    notification.metrics.axis == Axis.horizontal,
                child: SingleChildScrollView(
                  controller: _horizontal,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: layout.totalWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (stickyHeader)
                          SizedBox(
                            height: headerHeight,
                            child: _buildGrid(
                              context,
                              layout: layout,
                              firstRow: 0,
                              lastRow: headerRows,
                            ),
                          ),
                        body,
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildGrid(
    BuildContext context, {
    required _TeachingPlanLayout layout,
    required int firstRow,
    required int lastRow,
  }) {
    final report = widget.report;
    final scheme = Theme.of(context).colorScheme;
    final headerFill = appCardAccentSoft(context);
    final bodyFill = appCardColor(context);
    final alternateFill = scheme.surfaceContainerLow;
    final borderColor = scheme.outlineVariant.withValues(
      alpha: scheme.brightness == Brightness.dark ? 0.9 : 0.6,
    );
    final headerEdge = scheme.primary.withValues(alpha: 0.38);
    final top = layout.rowPrefix[firstRow];

    final children = <Widget>[];
    for (final cell in report.cells) {
      if (cell.row < firstRow || cell.row >= lastRow) continue;
      final rowEnd = cell.row + cell.rowSpan;
      if (firstRow > 0 && rowEnd > lastRow) continue;
      final isHeader = cell.isHeader;
      final left = layout.columnPrefix[cell.column];
      final cellTop = layout.rowPrefix[cell.row] - top;
      final width =
          layout.columnPrefix[cell.column + cell.columnSpan] - left;
      final height = layout.rowPrefix[rowEnd] - layout.rowPrefix[cell.row];
      final headerBottom = cell.row + cell.rowSpan == layout.headerRows;

      children.add(
        Positioned(
          left: left,
          top: cellTop,
          width: width,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isHeader
                  ? headerFill
                  : (cell.row.isEven ? bodyFill : alternateFill),
              border: Border(
                top: cell.row == 0
                    ? BorderSide(color: isHeader ? headerEdge : borderColor)
                    : BorderSide.none,
                left: cell.column == 0
                    ? BorderSide(color: isHeader ? headerEdge : borderColor)
                    : BorderSide.none,
                right: BorderSide(color: borderColor),
                bottom: isHeader && headerBottom
                    ? BorderSide(color: headerEdge, width: 1.2)
                    : BorderSide(color: borderColor),
              ),
            ),
            child: ClipRect(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: cell.columnSpan > 1 ? 10 : 8,
                  vertical: 6,
                ),
                child: Align(
                  alignment: isHeader
                      ? Alignment.center
                      : Alignment.centerLeft,
                  child: Text(
                    cell.text,
                    textAlign: isHeader ? TextAlign.center : TextAlign.left,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      fontWeight: isHeader
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }
}

/// 表格几何：列宽 / 行高 / 表头行数。
///
/// 列宽按单元格文本的「视觉字数」估算，合并单元格按 colspan 均摊；
/// 行高先满足单行单元格，再把多行单元格缺的高度均摊到它跨的行。
class _TeachingPlanLayout {
  const _TeachingPlanLayout({
    required this.headerRows,
    required this.headerHeight,
    required this.bodyHeight,
    required this.totalWidth,
    required this.columnPrefix,
    required this.rowPrefix,
  });

  final int headerRows;
  final double headerHeight;
  final double bodyHeight;
  final double totalWidth;

  /// 长度 = columns + 1，`columnPrefix[i]` 是第 i 列的左边界。
  final List<double> columnPrefix;

  /// 长度 = rows + 1，`rowPrefix[i]` 是第 i 行的上边界。
  final List<double> rowPrefix;

  factory _TeachingPlanLayout.build(TeachingPlanReport report) {
    const minColumnWidth = 80.0;
    const maxColumnWidth = 260.0;
    const baseRowHeight = 40.0;

    final widths = List<double>.filled(report.columns, minColumnWidth);
    for (final cell in report.cells) {
      if (cell.column < 0 || cell.column >= report.columns) continue;
      final span = math.min(cell.columnSpan, report.columns - cell.column);
      if (span <= 0) continue;
      final desired = _visualUnits(cell.text) * 12.5 + (span > 1 ? 28 : 24);
      final perColumn = desired / span;
      for (var i = 0; i < span; i++) {
        final index = cell.column + i;
        if (perColumn > widths[index]) widths[index] = perColumn;
      }
    }
    for (var i = 0; i < widths.length; i++) {
      widths[i] = widths[i].clamp(minColumnWidth, maxColumnWidth).toDouble();
    }

    final heights = List<double>.filled(report.rows, baseRowHeight);
    for (final cell in report.cells) {
      if (cell.rowSpan != 1 || cell.row < 0 || cell.row >= report.rows) {
        continue;
      }
      final width = _spanWidth(widths, cell.column, cell.columnSpan);
      final needed = _requiredHeight(cell.text, width);
      if (needed > heights[cell.row]) heights[cell.row] = needed;
    }
    for (final cell in report.cells) {
      if (cell.rowSpan <= 1 || cell.row < 0 || cell.row >= report.rows) {
        continue;
      }
      final width = _spanWidth(widths, cell.column, cell.columnSpan);
      final needed = _requiredHeight(cell.text, width);
      final end = math.min(report.rows, cell.row + cell.rowSpan);
      var available = 0.0;
      for (var row = cell.row; row < end; row++) {
        available += heights[row];
      }
      if (needed > available && end > cell.row) {
        final extra = (needed - available) / (end - cell.row);
        for (var row = cell.row; row < end; row++) {
          heights[row] += extra;
        }
      }
    }

    final columnPrefix = <double>[0];
    for (final width in widths) {
      columnPrefix.add(columnPrefix.last + width);
    }
    final rowPrefix = <double>[0];
    for (final height in heights) {
      rowPrefix.add(rowPrefix.last + height);
    }

    final headerRows = _headerRowCount(report);
    final headerHeight = rowPrefix[math.min(headerRows, report.rows)];
    return _TeachingPlanLayout(
      headerRows: headerRows,
      headerHeight: headerHeight,
      bodyHeight: rowPrefix.last - headerHeight,
      totalWidth: columnPrefix.last,
      columnPrefix: columnPrefix,
      rowPrefix: rowPrefix,
    );
  }

  static double _spanWidth(List<double> widths, int column, int span) {
    final start = column.clamp(0, widths.length).toInt();
    final end = (column + span).clamp(0, widths.length).toInt();
    var total = 0.0;
    for (var i = start; i < end; i++) {
      total += widths[i];
    }
    return total;
  }

  static double _requiredHeight(String text, double width) {
    final innerWidth = math.max(32.0, width - 16);
    final units = _visualUnits(text);
    final perLine = math.max(1.0, innerWidth / 12.5);
    final lines = math.max(1, (units / perLine).ceil());
    return (lines * 17.0 + 12.0).clamp(40.0, 180.0).toDouble();
  }

  /// 从第 0 行起，连续「整行都由表头单元格覆盖」的行数。
  ///
  /// 跨到表头边界外的单元格会让边界回退到它的起始行，保证冻结区里的
  /// 单元格不会被切断。
  static int _headerRowCount(TeachingPlanReport report) {
    if (report.rows <= 0) return 0;
    final covering = <int, List<TeachingPlanCell>>{};
    for (final cell in report.cells) {
      if (cell.row < 0) continue;
      final end = math.min(report.rows, cell.row + cell.rowSpan);
      for (var row = cell.row; row < end; row++) {
        (covering[row] ??= <TeachingPlanCell>[]).add(cell);
      }
    }

    var count = 0;
    for (var row = 0; row < report.rows; row++) {
      final cells = covering[row];
      if (cells == null || cells.isEmpty) break;
      if (!cells.every((cell) => cell.isHeader)) break;
      count = row + 1;
    }
    // 回退可能制造新的相交（例如先退到第 2 行，又让一个从第 1 行跨到
    // 第 3 行的单元格跨界），所以反复处理全部相交单元格直到不再变化。
    var moved = true;
    while (moved) {
      moved = false;
      for (final cell in report.cells) {
        if (cell.row < count && cell.row + cell.rowSpan > count) {
          count = cell.row;
          moved = true;
        }
      }
    }
    return count;
  }
}

/// 近似显示宽度：中文 / 全角 1 个字宽，ASCII 约 0.58 个字宽。
double _visualUnits(String text) {
  var units = 0.0;
  for (final rune in text.runes) {
    if (rune == 0x20 || rune == 0x09) {
      units += 0.35;
    } else if (rune < 0x2E80) {
      units += 0.58;
    } else {
      units += 1.0;
    }
  }
  return units;
}
