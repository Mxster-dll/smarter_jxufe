import 'schedule_entry.dart';

/// 一次课表读取的结果（含缓存元信息与降级错误）。
class CachedSchedule {
  /// 课表条目（可能来自缓存，也可能是刚拉取的）。
  final List<ScheduleEntry> entries;

  /// 该数据的落库时间；仅当来自缓存时有值。
  final DateTime? fetchedAt;

  /// 是否来自本地缓存（true = 未联网或联网失败后降级）。
  final bool fromCache;

  /// 联网刷新失败时的错误信息（此时 [entries] 是缓存内容）。
  final String? refreshError;

  const CachedSchedule({
    required this.entries,
    this.fetchedAt,
    this.fromCache = false,
    this.refreshError,
  });

  bool get isEmpty => entries.isEmpty;
}
