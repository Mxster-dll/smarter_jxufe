import 'package:smarter_jxufe/features/net_fee/domain/net_fee_models.dart';

import 'home_widget_snapshot.dart';

/// Foreground widget projection. One failed source must not hide other cells.
Future<HomeWidgetSnapshot> homeWidgetDashboard({
  required Future<String?> Function() electricity,
  required Future<double?> Function() netBalance,
  required Future<String?> Function() weightedGrade,
  required Future<double?> Function() volunteerHours,
  required Future<int?> Function() todayCount,
  required DateTime Function() clock,
  String accent = '',
  void Function(String label, Object error)? onReadFailure,
}) async {
  final cells = <HomeWidgetCell>[];
  var resolved = false;

  Future<void> add<T>(
    String label,
    Future<T?> Function() read,
    String Function(T value) format,
  ) async {
    String? value;
    try {
      final raw = await read();
      if (raw != null) value = format(raw);
    } catch (error) {
      onReadFailure?.call(label, error);
    }
    if (value != null && value.isNotEmpty) resolved = true;
    cells.add(HomeWidgetCell(label: label, value: value ?? '—'));
  }

  await add('电费', electricity, (value) => homeWidgetShortValue(value, decimals: 1));
  await add('校园网', netBalance, fmtYuan);
  await add('加权', weightedGrade, homeWidgetShortValue);
  await add('志愿', volunteerHours, (value) =>
      '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}h');
  await add('今日', todayCount, (value) => value == 0 ? '无课' : '$value 节');

  const metric = HomeWidgetMetric.dashboard;
  final now = clock();
  return HomeWidgetSnapshot(
    metric: metric,
    label: metric.defaultLabel,
    value: '',
    unit: '',
    sub1: '',
    sub2: HomeWidgetSnapshot.updatedLabel(now),
    state: resolved ? HomeWidgetState.ok : HomeWidgetState.error,
    message: resolved ? '' : '暂无数据，打开 App 刷新',
    updatedAt: now.millisecondsSinceEpoch,
    accent: accent,
    cells: List.unmodifiable(cells),
  );
}
