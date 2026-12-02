import 'package:smarter_jxufe/core/cache/card_snapshot_store.dart';
import 'package:smarter_jxufe/features/data_center/domain/dzj_peer.dart';

/// Last positive counts for the three denominators used by the grades page.
/// Keep separate timestamps so a partial refresh cannot extend an older count.
class DzjRankCohortSnapshots {
  const DzjRankCohortSnapshots();

  static final _store = CardSnapshotStore<int>(
    boxName: 'dzjRankCohortSnapshots',
    version: 1,
    maxAge: const Duration(hours: 24),
    encode: (count) => {'count': count},
    decode: (json) {
      final count = json['count'];
      return count is int && count > 0 ? count : null;
    },
  );

  static const _relations = [DzjPeerDimension.classGroup, DzjPeerDimension.major];

  Future<void> saveRelations(String account, Map<String, int> counts) async {
    final now = DateTime.now();
    await Future.wait([
      for (final dimension in _relations)
        _save(account, dimension, counts[dimension.key], now),
    ]);
  }

  Future<void> saveGradeCollege(String account, int? count) =>
      _save(account, DzjPeerDimension.gradeCollege, count, DateTime.now());

  Future<void> _save(
    String account, DzjPeerDimension dimension, int? count, DateTime now,
  ) async {
    if (count == null || count <= 0) return;
    await _store.write('$account:${dimension.key}', count, now);
  }

  Future<({Map<String, int> peerCounts, int? gradeCollegeCount})> read(
    String account,
  ) async {
    final counts = await Future.wait([
      for (final dimension in [..._relations, DzjPeerDimension.gradeCollege])
        _store.read('$account:${dimension.key}'),
    ]);
    return (
      peerCounts: {
        for (final (i, dimension) in _relations.indexed)
          if (counts[i] case final snapshot?) dimension.key: snapshot.value,
      },
      gradeCollegeCount: counts.last?.value,
    );
  }
}
