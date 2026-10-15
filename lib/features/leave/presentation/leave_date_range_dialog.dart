import 'package:flutter/material.dart';

class LeaveDateRangeSelection {
  const LeaveDateRangeSelection({
    required this.start,
    required this.end,
    required this.waitingForEnd,
  });

  final DateTime start;
  final DateTime end;
  final bool waitingForEnd;
}

LeaveDateRangeSelection selectLeaveRangeDay({
  required DateTime start,
  required DateTime end,
  required bool waitingForEnd,
  required DateTime tapped,
}) {
  final day = DateTime(tapped.year, tapped.month, tapped.day);
  if (!waitingForEnd || day.isBefore(start)) {
    return LeaveDateRangeSelection(start: day, end: day, waitingForEnd: true);
  }
  return LeaveDateRangeSelection(start: start, end: day, waitingForEnd: false);
}

Future<DateTimeRange?> showLeaveDateRangeDialog({
  required BuildContext context,
  required DateTimeRange initialRange,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  return showDialog<DateTimeRange>(
    context: context,
    builder: (context) => _LeaveDateRangeDialog(
      initialRange: initialRange,
      firstDate: firstDate,
      lastDate: lastDate,
    ),
  );
}

class _LeaveDateRangeDialog extends StatefulWidget {
  const _LeaveDateRangeDialog({
    required this.initialRange,
    required this.firstDate,
    required this.lastDate,
  });

  final DateTimeRange initialRange;
  final DateTime firstDate;
  final DateTime lastDate;

  @override
  State<_LeaveDateRangeDialog> createState() => _LeaveDateRangeDialogState();
}

class _LeaveDateRangeDialogState extends State<_LeaveDateRangeDialog> {
  late DateTime _month = DateTime(
    widget.initialRange.start.year,
    widget.initialRange.start.month,
  );
  late DateTime _start = _day(widget.initialRange.start);
  late DateTime _end = _day(widget.initialRange.end);
  bool _waitingForEnd = false;

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  void _select(DateTime day) {
    if (day.isBefore(_day(widget.firstDate)) ||
        day.isAfter(_day(widget.lastDate))) {
      return;
    }
    final next = selectLeaveRangeDay(
      start: _start,
      end: _end,
      waitingForEnd: _waitingForEnd,
      tapped: day,
    );
    setState(() {
      _start = next.start;
      _end = next.end;
      _waitingForEnd = next.waitingForEnd;
    });
  }

  void _moveMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    final firstMonth = DateTime(widget.firstDate.year, widget.firstDate.month);
    final lastMonth = DateTime(widget.lastDate.year, widget.lastDate.month);
    if (next.isBefore(firstMonth) || next.isAfter(lastMonth)) return;
    setState(() => _month = next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('选择请假日期'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '上个月',
                  onPressed: () => _moveMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${_month.year} 年 ${_month.month} 月',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: '下个月',
                  onPressed: () => _moveMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final label in ['一', '二', '三', '四', '五', '六', '日'])
                  Expanded(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            _MonthGrid(
              month: _month,
              start: _start,
              end: _end,
              firstDate: widget.firstDate,
              lastDate: widget.lastDate,
              onSelected: _select,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.date_range_outlined,
                  size: 18,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_format(_start)} 至 ${_format(_end)} · ${_end.difference(_start).inDays + 1} 天',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _waitingForEnd ? '已选择开始日期；再点一天设置结束日期' : '点一天重新开始选择',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('leaveDateRangeConfirm'),
          onPressed: () => Navigator.of(
            context,
          ).pop(DateTimeRange(start: _start, end: _end)),
          child: const Text('确定'),
        ),
      ],
    );
  }

  String _format(DateTime value) =>
      '${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.start,
    required this.end,
    required this.firstDate,
    required this.lastDate,
    required this.onSelected,
  });

  final DateTime month;
  final DateTime start;
  final DateTime end;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    final firstOfMonth = DateTime(month.year, month.month);
    final leading = firstOfMonth.weekday - 1;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final cells = leading + days;
    final rows = (cells / 7).ceil();
    return Column(
      children: [
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: _dayCell(
                    context,
                    row * 7 + column - leading + 1,
                    days,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _dayCell(BuildContext context, int number, int days) {
    if (number < 1 || number > days) return const SizedBox(height: 44);
    final date = DateTime(month.year, month.month, number);
    final disabled =
        date.isBefore(_day(firstDate)) || date.isAfter(_day(lastDate));
    final selected = !date.isBefore(start) && !date.isAfter(end);
    final isStart = date == start;
    final isEnd = date == end;
    final roundLeft = isStart || date.weekday == DateTime.monday;
    final roundRight = isEnd || date.weekday == DateTime.sunday;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '${date.year}年${date.month}月${date.day}日',
      child: InkWell(
        onTap: disabled ? null : () => onSelected(date),
        borderRadius: BorderRadius.horizontal(
          left: roundLeft ? const Radius.circular(8) : Radius.zero,
          right: roundRight ? const Radius.circular(8) : Radius.zero,
        ),
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? scheme.primary : null,
            borderRadius: BorderRadius.horizontal(
              left: roundLeft ? const Radius.circular(8) : Radius.zero,
              right: roundRight ? const Radius.circular(8) : Radius.zero,
            ),
          ),
          child: Text(
            '$number',
            style: TextStyle(
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: disabled
                  ? scheme.outlineVariant
                  : selected
                  ? scheme.onPrimary
                  : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);
}
