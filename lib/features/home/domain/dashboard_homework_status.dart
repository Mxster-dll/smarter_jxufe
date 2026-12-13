import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';

/// A snapshot may contain usable homework even before a scan completes.
enum DashboardHomeworkStatus {
  throttled('作业数据暂不完整'),
  failedCourses('部分课程作业未取到'),
  pendingCourses('部分课程尚未扫描'),
  notUpdated('作业尚未更新');

  const DashboardHomeworkStatus(this.text);

  final String text;

  static String emptyMessage(DashboardHomeworkStatus? warning) => warning == null
      ? '本学期暂无待交作业'
      : '${warning.text}，进入学习通查看';

  static DashboardHomeworkStatus? fromSnapshot(ChaoxingSnapshot? snapshot) {
    if (snapshot == null) return notUpdated;
    if (snapshot.throttled) return throttled;
    if (snapshot.failedCourseKeys.isNotEmpty) return failedCourses;
    if (snapshot.pendingCourseKeys.isNotEmpty) return pendingCourses;
    return snapshot.fetchedAt == null ? notUpdated : null;
  }
}
