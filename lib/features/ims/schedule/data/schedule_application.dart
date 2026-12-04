import 'package:smarter_jxufe/features/ims/schedule/data/schedule_cache_repository.dart';

typedef ScheduleCacheStudentIds = Future<List<String>> Function();

/// Account-scoped schedule reads shared by the GUI and CLI.
///
/// The cache key migration (school serial first, login account as a legacy
/// fallback) and refresh fallback policy live here so callers cannot drift.
class ScheduleApplication {
  const ScheduleApplication({
    required ScheduleCacheRepository repository,
    required ScheduleCacheStudentIds studentIds,
  }) : _repository = repository,
       _studentIds = studentIds;

  final ScheduleCacheRepository _repository;
  final ScheduleCacheStudentIds _studentIds;

  Future<CachedSchedule?> cached({
    required ({int xn, int xq}) term,
  }) async {
    for (final id in await _studentIds()) {
      final cached = await _repository.readCache(
        year: '${term.xn}',
        semester: '${term.xq}',
        studentId: id,
      );
      if (cached != null) return cached;
    }
    return null;
  }

  /// Reuse this account's timetable when present; only fetch on a cache miss.
  Future<CachedSchedule> cacheFirst({
    required ({int xn, int xq}) term,
  }) async => (await cached(term: term)) ?? await refresh(term: term);

  /// Refreshes the preferred school-serial cache; on failure, falls back to
  /// any cache that can be proven to belong to this account.
  Future<CachedSchedule> refresh({
    required ({int xn, int xq}) term,
    String? preferredStudentId,
  }) async {
    final preferred = preferredStudentId?.trim() ?? '';
    final ids = <String>{
      if (preferred.isNotEmpty) preferred,
      ...await _studentIds(),
    }.toList();
    if (ids.isEmpty) throw StateError('课表缓存缺少本人账号标识');
    try {
      return await _repository.load(
        year: '${term.xn}',
        semester: '${term.xq}',
        studentId: ids.first,
        refresh: true,
      );
    } catch (error) {
      for (final id in ids.skip(1)) {
        final cached = await _repository.readCache(
          year: '${term.xn}',
          semester: '${term.xq}',
          studentId: id,
        );
        if (cached != null) {
          return CachedSchedule(
            entries: cached.entries,
            fetchedAt: cached.fetchedAt,
            fromCache: true,
            refreshError: error.toString(),
          );
        }
      }
      rethrow;
    }
  }
}
