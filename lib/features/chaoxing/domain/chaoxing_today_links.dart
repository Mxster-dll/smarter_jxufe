import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_query.dart';

/// The ongoing-sign shortcut opens courses, not a separate sign tab.
enum ChaoxingTodayDestination { todoWorks, unreadNotices, courses }

enum ChaoxingTodayMetric {
  todo('待做', ChaoxingTodayDestination.todoWorks),
  unread('未读', ChaoxingTodayDestination.unreadNotices),
  ongoing('进行中', ChaoxingTodayDestination.courses),
  courses('课程', ChaoxingTodayDestination.courses);

  const ChaoxingTodayMetric(this.label, this.destination);

  final String label;
  final ChaoxingTodayDestination destination;

  int? count(ChaoxingToday today) => switch (this) {
    todo => today.todoCount,
    unread => today.noticesAvailable ? today.cachedUnreadNoticeCount : null,
    ongoing => today.openSignCount,
    courses => today.courseCount,
  };
}
