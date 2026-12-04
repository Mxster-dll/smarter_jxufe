import 'package:smarter_jxufe/features/ims/grades/domain/weighted_grade.dart';

import 'home_widget_snapshot.dart';

typedef HomeWidgetElectricity = ({String roomNo, String balance, String unit});

Future<HomeWidgetSnapshot> homeWidgetElectricity({
  required Future<HomeWidgetElectricity?> Function() read,
  required DateTime Function() clock,
  String accent = '',
  void Function(String label, Object error)? onReadFailure,
}) => _singleValue(
  HomeWidgetMetric.electricity,
  read: read,
  display: (value) => (
    value: value.balance,
    short: homeWidgetShortValue(value.balance, decimals: 1),
    unit: value.unit,
    detail: value.roomNo.isEmpty ? '' : '房间 ${value.roomNo}',
  ),
  emptyMessage: '未绑定宿舍',
  errorMessage: '电费获取失败',
  clock: clock,
  accent: accent,
  onReadFailure: onReadFailure,
);

Future<HomeWidgetSnapshot> homeWidgetGrades({
  required Future<WeightedGrade?> Function() read,
  required DateTime Function() clock,
  String accent = '',
  void Function(String label, Object error)? onReadFailure,
}) => _singleValue(
  HomeWidgetMetric.grades,
  read: read,
  display: (value) => (
    value: value.grade,
    short: homeWidgetShortValue(value.grade),
    unit: '分',
    detail: value.majorRank > 0 ? '专业排名 第 ${value.majorRank} 名' : '未上榜',
  ),
  emptyMessage: '暂无成绩',
  errorMessage: '成绩获取失败',
  clock: clock,
  accent: accent,
  onReadFailure: onReadFailure,
);

/// A resolved null is an empty card; a failed read must never look empty.
Future<HomeWidgetSnapshot> _singleValue<T>(
  HomeWidgetMetric metric, {
  required Future<T?> Function() read,
  required ({String value, String short, String unit, String detail}) Function(T) display,
  required String emptyMessage,
  required String errorMessage,
  required DateTime Function() clock,
  required String accent,
  void Function(String label, Object error)? onReadFailure,
}) async {
  ({String value, String short, String unit, String detail})? fields;
  var state = HomeWidgetState.empty;
  var message = emptyMessage;
  try {
    final value = await read();
    if (value != null) {
      fields = display(value);
      state = HomeWidgetState.ok;
      message = '';
    }
  } catch (error) {
    onReadFailure?.call(metric.defaultLabel, error);
    state = HomeWidgetState.error;
    message = errorMessage;
  }
  final now = clock();
  return HomeWidgetSnapshot(
    metric: metric,
    label: metric.defaultLabel,
    value: fields?.value ?? '',
    valueShort: fields?.short ?? '',
    unit: fields?.unit ?? '',
    sub1: fields?.detail ?? '',
    sub2: HomeWidgetSnapshot.updatedLabel(now),
    state: state,
    message: message,
    updatedAt: now.millisecondsSinceEpoch,
    accent: accent,
  );
}
