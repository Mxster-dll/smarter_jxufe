import 'ge_chaoxing_sync.dart';
import 'ge_models.dart';

/// 新建平时分项的默认值，GUI 与 CLI 共用。id 不随显示文案变化。
class GePartPreset {
  final String id;
  final String label;
  final String name;
  final GePartMode mode;
  final int target;
  final double cap;
  final String source;

  const GePartPreset({
    required this.id,
    required this.label,
    required this.name,
    required this.mode,
    required this.target,
    required this.cap,
    this.source = '',
  });

  int get current => gePartInitialCount(mode, target);
}

/// 顺序同时用于 GUI 类型选择和 CLI 预设目录。
const List<GePartPreset> gePartPresets = [
  GePartPreset(
    id: 'homework',
    label: '作业',
    name: '作业',
    mode: GePartMode.score,
    target: 100,
    cap: 10,
    source: gePartSourceChaoxing,
  ),
  GePartPreset(
    id: 'attendance',
    label: '考勤',
    name: '考勤',
    mode: GePartMode.down,
    target: 16,
    cap: 5,
  ),
  GePartPreset(
    id: 'participation',
    label: '课堂表现',
    name: '课堂表现',
    mode: GePartMode.up,
    target: 10,
    cap: 5,
  ),
  GePartPreset(
    id: 'midterm',
    label: '期中测验',
    name: '期中测验',
    mode: GePartMode.score,
    target: 100,
    cap: 20,
  ),
  GePartPreset(
    id: 'lab-report',
    label: '实验报告',
    name: '实验报告',
    mode: GePartMode.score,
    target: 100,
    cap: 10,
  ),
  GePartPreset(
    id: 'custom',
    label: '自定义',
    name: '',
    mode: GePartMode.up,
    target: 20,
    cap: 5,
  ),
];
