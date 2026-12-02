/// 学习通本地列表查询：筛选只读快照，不触发网络请求。
library;

import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_sign.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

enum ChaoxingWorkFilter {
  all('全部'),
  todo('待做'),
  pendingReview('待批阅'),
  done('已完成');

  const ChaoxingWorkFilter(this.label);
  final String label;
}

enum ChaoxingNoticeFilter { all, unread, pinned }

typedef ChaoxingToday = ({
  int openSignCount,
  int signCount,
  int absentSignCount,
  int todoCount,
  int finishedWorkCount,
  int cachedUnreadNoticeCount,
  int courseCount,
  bool noticesAvailable,
  List<ChaoxingSign> openSigns,
  List<ChaoxingWork> openWorks,
  List<ChaoxingWork> finishedWorks,
  List<ChaoxingNotice> unreadNotices,
  List<ChaoxingNotice> noticeWorkHints,
});

/// 「今天」工作台从同一账号快照派生；预览条数不影响总数。
ChaoxingToday chaoxingToday(ChaoxingSnapshot snapshot, DateTime now) {
  final signs = snapshot.openSignsAt(now);
  final open = snapshot.openWorks;
  final finished = snapshot.finishedWorks;
  final unread = chaoxingFilteredNotices(snapshot, filter: ChaoxingNoticeFilter.unread);
  return (
    openSignCount: signs.length,
    signCount: snapshot.signs.length,
    absentSignCount: snapshot.absentSignCount,
    todoCount: open.length,
    finishedWorkCount: finished.length,
    cachedUnreadNoticeCount: unread.length,
    courseCount: snapshot.courses.length,
    noticesAvailable: snapshot.noticesAvailable,
    openSigns: signs.take(2).toList(growable: false),
    openWorks: open.take(3).toList(growable: false),
    finishedWorks: finished.take(3).toList(growable: false),
    unreadNotices: unread.take(3).toList(growable: false),
    noticeWorkHints: chaoxingNoticeWorkHints(snapshot).take(2).toList(growable: false),
  );
}

/// 「已知」要求取到且认出状态，读过详情但解析未知仍属于待确认。
enum ChaoxingSignFilter {
  all('全部'),
  unknown('状态未知'),
  known('状态已知'),
  ongoing('进行中');

  const ChaoxingSignFilter(this.label);
  final String label;

  bool matches(ChaoxingSign sign, DateTime now) => switch (this) {
    all => true,
    unknown => !sign.statusLoaded || !sign.status.isKnown,
    known => sign.statusLoaded && sign.status.isKnown,
    ongoing => sign.isOpenAt(now),
  };
}

/// Both frontends read and filter the same snapshot without requesting more data.
({
  int totalCount,
  int unknownCount,
  List<ChaoxingSign> signs,
  List<String> failedKeys,
  Map<String, String> courseNames,
}) chaoxingSignList(
  ChaoxingSnapshot snapshot, {
  ChaoxingCourse? course,
  required String query,
  required ChaoxingSignFilter filter,
  required DateTime now,
}) {
  final scoped = course == null ? snapshot.signs : [
    for (final sign in snapshot.signs)
      if (sign.belongsToCourse(course)) sign,
  ];
  final courseNames = {
    for (final c in snapshot.courses) c.courseId: c.name,
    if (course != null) course.courseId: course.name,
  };
  return (
    totalCount: scoped.length,
    unknownCount: scoped.where((sign) => ChaoxingSignFilter.unknown.matches(sign, now)).length,
    signs: filterChaoxingSigns(scoped,
      query: query, filter: filter, now: now, courseNames: courseNames),
    failedKeys: [
      for (final key in snapshot.failedSignCourseKeys)
        if (course == null || key == course.key) key,
    ],
    courseNames: courseNames,
  );
}

List<ChaoxingSign> filterChaoxingSigns(
  Iterable<ChaoxingSign> signs, {
  required String query,
  required ChaoxingSignFilter filter,
  required DateTime now,
  Map<String, String> courseNames = const {},
}) {
  final result = signs.where((sign) => filter.matches(sign, now) &&
      chaoxingMatchesQuery(query, [
        sign.typeName,
        sign.courseName,
        courseNames[sign.courseId] ?? '',
        sign.statusLoaded && sign.status.isKnown ? sign.status.label : '状态未知',
      ])).toList();
  result.sort((a, b) {
    final aOpen = a.isOpenAt(now), bOpen = b.isOpenAt(now);
    if (aOpen != bOpen) return aOpen ? -1 : 1;
    final aStart = a.startAt, bStart = b.startAt;
    if (aStart == null && bStart == null) return a.key.compareTo(b.key);
    if (aStart == null) return 1;
    if (bStart == null) return -1;
    return bStart.compareTo(aStart);
  });
  return result;
}

typedef ChaoxingCourseOverview = ({
  List<ChaoxingWork> works,
  int openWorkCount,
  List<ChaoxingSign> signs,
  List<ChaoxingNotice> notices,
  String scanNote,
  String signCoverage,
  bool noticesAvailable,
});

/// The course overview is a projection of the existing account snapshot.
/// Works and notices are course-wide; signs belong to a teaching class.
ChaoxingCourseOverview chaoxingCourseOverview(
  ChaoxingSnapshot snapshot,
  ChaoxingCourse course,
) {
  final works = snapshot.works.where((work) => work.courseId == course.courseId).toList();
  final scanNote = chaoxingCourseScanNote(snapshot, course.key);
  final signCoverage = snapshot.failedSignCourseKeys.contains(course.key)
      ? '本轮没取到，显示上次记录'
      : scanNote.isNotEmpty ? '本轮扫描不完整，记录可能有遗漏' : '';
  return (
    works: works,
    openWorkCount: works.where((work) => work.status.isOpen).length,
    signs: snapshot.signs.where((sign) => sign.belongsToCourse(course)).toList(),
    notices: snapshot.notices.where((notice) => notice.courseId == course.courseId).toList(),
    scanNote: scanNote,
    signCoverage: signCoverage,
    noticesAvailable: snapshot.noticesAvailable,
  );
}

bool chaoxingMatchesQuery(String query, Iterable<String> values) {
  final terms = query.toLowerCase().trim().split(RegExp(r'\s+'));
  final text = values.join(' ').toLowerCase();
  return terms.every(text.contains);
}

/// Courses visible in the GUI course list, filtered by exact term and shared search.
List<ChaoxingCourse> chaoxingFilteredCourses(
  Iterable<ChaoxingCourse> courses, {
  String? term,
  String query = '',
}) => courses.where((course) =>
  (term == null || course.termLabel == term) &&
  chaoxingMatchesQuery(query, [course.displayName, course.termLabel])
).toList();

List<ChaoxingNotice> chaoxingFilteredNotices(
  ChaoxingSnapshot snapshot, {
  ChaoxingNoticeFilter filter = ChaoxingNoticeFilter.all,
  String query = '',
}) => snapshot.notices.where((notice) {
  final matchesFilter = switch (filter) {
    ChaoxingNoticeFilter.all => true,
    ChaoxingNoticeFilter.unread => !notice.read,
    ChaoxingNoticeFilter.pinned => notice.top,
  };
  return matchesFilter && chaoxingMatchesQuery(
    query, [notice.title, notice.sender, notice.content],
  );
}).toList();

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
