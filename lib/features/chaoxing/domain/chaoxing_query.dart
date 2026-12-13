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

typedef ChaoxingWorkScanCoverage = ({
  int currentTermScopeCount,
  int pendingCount,
  int failedCount,
  int skippedCount,
  String summary,
  String description,
});

ChaoxingWorkScanCoverage _workScanCoverage(ChaoxingSnapshot snapshot) {
  final total = snapshot.courses.length;
  final skipped = snapshot.skippedCourseKeys.length;
  // 扫描范围包含本轮尚未扫描或失败的当下学期课程，不是成功总数。
  final scope = (total - skipped).clamp(0, total);
  final failed = snapshot.failedCourseKeys.length;
  final pending = snapshot.pendingCourseKeys.length;
  return (
    currentTermScopeCount: scope,
    pendingCount: pending,
    failedCount: failed,
    skippedCount: skipped,
    summary: [
      '当下学期扫描范围 $scope 门',
      if (pending > 0) '本轮尚未扫描 $pending 门',
      if (failed > 0) '作业清单读取失败 $failed 门',
      if (skipped > 0) '往期课程未扫描 $skipped 门',
    ].join(' · '),
    description: '作业数据只在本轮覆盖范围内确认；往期课程不会自动扫描。'
        '未扫描、失败和可信空结果相互区分，不会把未知覆盖说成没有作业。',
  );
}

typedef ChaoxingToday = ({
  int openSignCount,
  int signCount,
  int absentSignCount,
  int todoCount,
  int finishedWorkCount,
  int cachedUnreadNoticeCount,
  int courseCount,
  ChaoxingWorkScanCoverage workScanCoverage,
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
  final unread = chaoxingFilteredNotices(snapshot.notices, filter: ChaoxingNoticeFilter.unread);
  return (
    openSignCount: signs.length,
    signCount: snapshot.signs.length,
    absentSignCount: snapshot.absentSignCount,
    todoCount: open.length,
    finishedWorkCount: finished.length,
    cachedUnreadNoticeCount: unread.length,
    courseCount: snapshot.courses.length,
    workScanCoverage: _workScanCoverage(snapshot),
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

typedef ChaoxingSignExplanation = ({String reason, String text});
typedef ChaoxingSignWarning = ({String reason, String title, String message});
typedef ChaoxingSignHistoryGroup = ({
  String courseTitle,
  String summary,
  List<ChaoxingSign> signs,
});

/// Both frontends read and explain the same snapshot without requesting more data.
({
  int totalCount,
  int unknownCount,
  List<ChaoxingSign> signs,
  List<ChaoxingSign> ongoingSigns,
  List<ChaoxingSignHistoryGroup> historyGroups,
  List<String> failedKeys,
  List<String> pendingKeys,
  List<String> skippedKeys,
  ChaoxingSignExplanation? empty,
  ChaoxingSignWarning? coverageWarning,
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
  List<String> scopedKeys(List<String> keys) => [
    for (final key in keys)
      if (course == null || key == course.key) key,
  ];
  final failedKeys = scopedKeys(snapshot.failedSignCourseKeys);
  final pendingKeys = scopedKeys(snapshot.pendingCourseKeys);
  final skippedKeys = scopedKeys(snapshot.skippedCourseKeys);
  final signs = filterChaoxingSigns(scoped,
    query: query, filter: filter, now: now, courseNames: courseNames);
  final ongoingSigns = <ChaoxingSign>[];
  final historyByCourse = <String, List<ChaoxingSign>>{};
  for (final sign in signs) {
    if (sign.isOpenAt(now)) {
      ongoingSigns.add(sign);
    } else {
      historyByCourse.putIfAbsent(sign.courseId, () => []).add(sign);
    }
  }

  final ChaoxingSignWarning? coverageWarning;
  if (failedKeys.isNotEmpty) {
    final failedCourseNames = failedKeys
        .map((key) => courseNames[key.split('/').first] ?? '')
        .where((name) => name.isNotEmpty).toSet();
    final failedCourseNote = failedCourseNames.isEmpty
        ? '' : '受影响课程：${failedCourseNames.join('、')}。';
    coverageWarning = (
      reason: 'failed',
      title: course == null ? '部分签到记录未更新' : '本课签到记录未更新',
      message: course != null ? '本课签到清单本轮没取到，已有记录沿用上次数据。'
          : '${failedKeys.length} 门课的签到清单本轮没取到，'
            '已有记录沿用上次数据。$failedCourseNote',
    );
  } else if (course != null && (skippedKeys.isNotEmpty || pendingKeys.isNotEmpty)) {
    final skipped = skippedKeys.isNotEmpty;
    coverageWarning = (
      reason: skipped ? 'skipped' : 'pending',
      title: '本课签到覆盖范围',
      message: skipped ? '本课属于往期课程，本轮未扫描签到；可手动更新本课记录。'
          : '本课本轮尚未扫描到，已有记录可能不完整；可手动更新本课记录。',
    );
  } else {
    coverageWarning = null;
  }

  final ChaoxingSignExplanation? empty;
  if (signs.isNotEmpty) {
    empty = null;
  } else if (scoped.isNotEmpty) {
    empty = (reason: 'filtered_out', text: '没有符合搜索或筛选条件的签到记录。');
  } else if (failedKeys.isNotEmpty) {
    empty = (
      reason: 'unavailable',
      text: course != null ? '本课签到清单暂不可用，保留上次数据供查看。'
          : '签到清单暂不可用：${failedKeys.length} 门课失败，保留上次数据供查看。',
    );
  } else if (course == null) {
    empty = (reason: 'unconfirmed', text: '还没有签到记录；部分课程可能尚未扫描到。');
  } else if (coverageWarning != null || snapshot.fetchedAt == null) {
    empty = (reason: 'unconfirmed', text: '本课签到尚未确认，暂未获取到记录。');
  } else {
    empty = (reason: 'no_records', text: '本课没有签到记录。');
  }

  return (
    totalCount: scoped.length,
    unknownCount: scoped.where((sign) => ChaoxingSignFilter.unknown.matches(sign, now)).length,
    signs: signs,
    ongoingSigns: ongoingSigns,
    historyGroups: [
      for (final entry in historyByCourse.entries) (
        courseTitle: _chaoxingSignHistoryTitle(
          course, courseNames[entry.key] ?? entry.value.first.courseName,
        ),
        summary: chaoxingSignCourseSummary(entry.value),
        signs: entry.value,
      ),
    ],
    failedKeys: failedKeys,
    pendingKeys: pendingKeys,
    skippedKeys: skippedKeys,
    empty: empty,
    coverageWarning: coverageWarning,
  );
}

String _chaoxingSignHistoryTitle(ChaoxingCourse? course, String name) =>
    course != null ? '历史签到' : name.isEmpty ? '（未知课程）' : name;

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
  ChaoxingWorkScanStatus workScanStatus,
  String signCoverage,
  bool noticesAvailable,
});

extension ChaoxingCourseOverviewDisplay on ChaoxingCourseOverview {
  String? get workEmptyMessage => works.isNotEmpty ? null
      : scanNote.isEmpty ? '这门课没有作业记录。' : scanNote;

  String get noticeSummary =>
      noticesAvailable ? '${notices.length} 条' : '本轮通知没取到';

  String? get noticeEmptyMessage => notices.isNotEmpty ? null
      : noticesAvailable ? '当前收件箱没有这门课的通知' : '通知暂不可用';
}

/// The course overview is a projection of the existing account snapshot.
/// Works and notices are course-wide; signs belong to a teaching class.
ChaoxingCourseOverview chaoxingCourseOverview(
  ChaoxingSnapshot snapshot,
  ChaoxingCourse course,
) {
  final works = chaoxingOrderedCourseWorks(snapshot.works, course);
  final workScanStatus = chaoxingWorkScanStatus(snapshot, course.key);
  final scanNote = workScanStatus.note;
  final signCoverage = snapshot.failedSignCourseKeys.contains(course.key)
      ? '本轮没取到，显示上次记录'
      : scanNote.isNotEmpty ? '本轮扫描不完整，记录可能有遗漏' : '';
  return (
    works: works,
    openWorkCount: works.where((work) => work.status.isOpen).length,
    signs: snapshot.signs.where((sign) => sign.belongsToCourse(course)).toList(),
    notices: chaoxingNoticesOfCourse(snapshot.notices, course),
    scanNote: scanNote,
    workScanStatus: workScanStatus,
    signCoverage: signCoverage,
    noticesAvailable: snapshot.noticesAvailable,
  );
}

/// The notice tag identifies a course, not a specific teaching class.
List<ChaoxingNotice> chaoxingNoticesOfCourse(
  Iterable<ChaoxingNotice> notices,
  ChaoxingCourse course,
) => notices.where((notice) => notice.courseId == course.courseId).toList();

/// Course 作业 tab order, shared by snapshot and live course reads.
List<ChaoxingWork> chaoxingOrderedCourseWorks(
  Iterable<ChaoxingWork> works,
  ChaoxingCourse course,
) => works.where((work) => work.courseId == course.courseId).toList()
  ..sort((a, b) {
    if (a.status.isOpen != b.status.isOpen) return a.status.isOpen ? -1 : 1;
    final aDue = a.dueAt, bDue = b.dueAt;
    final byDue = aDue == null ? (bDue == null ? 0 : 1)
        : bDue == null ? -1 : aDue.compareTo(bDue);
    return byDue != 0 ? byDue : a.key.compareTo(b.key);
  });

bool chaoxingMatchesQuery(String query, Iterable<String> values) {
  final terms = query.toLowerCase().trim().split(RegExp(r'\s+'));
  final text = values.join(' ').toLowerCase();
  return terms.every(text.contains);
}

/// The live learning space and the saved list have different empty-state copy.
({String summary, ({String reason, String text})? empty}) chaoxingCourseListDisplay({
  required int matched,
  required int total,
  required bool unknownTerm,
  required String query,
  required bool live,
}) {
  final empty = switch (matched) {
    > 0 => null,
    _ when unknownTerm => (reason: 'unknown_term',
      text: live ? '当前课程列表中没有该学期的课程' : '快照中没有该学期的课程'),
    _ when query.trim().isNotEmpty =>
      (reason: 'no_matches', text: '没有匹配的课程，试试其他关键词'),
    _ => (reason: 'no_courses', text: '没有读到课程'),
  };
  return (summary: '显示 $matched / $total 门课程', empty: empty);
}

/// Courses visible in the GUI course list, filtered by exact term and shared search.
/// Terms actually present in the list, newest first. No inferred terms.
List<String> chaoxingCourseTerms(Iterable<ChaoxingCourse> courses) => {
  for (final course in courses)
    if (course.termLabel.isNotEmpty) course.termLabel,
}.toList()..sort((a, b) => b.compareTo(a));

List<ChaoxingCourse> chaoxingFilteredCourses(
  Iterable<ChaoxingCourse> courses, {
  String? term,
  String query = '',
}) => courses.where((course) =>
  (term == null || course.termLabel == term) &&
  chaoxingMatchesQuery(query, [course.displayName, course.termLabel])
).toList();

List<ChaoxingNotice> chaoxingFilteredNotices(
  Iterable<ChaoxingNotice> notices, {
  ChaoxingNoticeFilter filter = ChaoxingNoticeFilter.all,
  String query = '',
}) => notices.where((notice) {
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
