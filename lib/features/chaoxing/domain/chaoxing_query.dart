/// 学习通本地列表查询：筛选只读快照，不触发网络请求。
library;

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

enum ChaoxingWorkFilter {
  all('全部'),
  todo('待做'),
  pendingReview('待批阅'),
  done('已完成');

  const ChaoxingWorkFilter(this.label);
  final String label;
}

bool chaoxingMatchesQuery(String query, Iterable<String> values) {
  final terms = query.toLowerCase().trim().split(RegExp(r'\s+'));
  final text = values.join(' ').toLowerCase();
  return terms.every(text.contains);
}

List<ChaoxingWork> chaoxingFilteredWorks(
  ChaoxingSnapshot snapshot, {
  ChaoxingWorkFilter filter = ChaoxingWorkFilter.all,
  String query = '',
}) {
  final pending = snapshot.works.where(
    (w) => w.status == ChaoxingWorkStatus.pendingReview,
  );
  final unknown = snapshot.works.where(
    (w) => w.status == ChaoxingWorkStatus.unknown,
  );
  final works = switch (filter) {
    ChaoxingWorkFilter.all => [
      ...snapshot.openWorks, ...pending, ...snapshot.finishedWorks, ...unknown,
    ],
    ChaoxingWorkFilter.todo => snapshot.openWorks,
    ChaoxingWorkFilter.pendingReview => pending.toList(),
    ChaoxingWorkFilter.done => snapshot.finishedWorks,
  };
  return works.where((w) => chaoxingMatchesQuery(
    query, [w.title, w.courseName],
  )).toList();
}
