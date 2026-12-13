import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

/// Match a work card to a work already present in the same course snapshot.
ChaoxingWork? chaoxingNoticeAttachmentWork(
  ChaoxingSnapshot snapshot, ChaoxingNoticeAttachment attachment, ChaoxingNotice notice,
) {
  if (!attachment.kind.contains('作业') || attachment.kind.contains('考试')) return null;
  final courseId = attachment.courseId.isNotEmpty ? attachment.courseId : notice.courseId;
  if (courseId.isEmpty || (notice.courseId.isNotEmpty && notice.courseId != courseId)) return null;
  final course = snapshot.courses.where((course) => course.courseId == courseId).singleOrNull;
  if (course == null || course.classId.trim().isEmpty ||
      (attachment.classId.isNotEmpty && course.classId != attachment.classId)) {
    return null;
  }
  final works = snapshot.works.where((work) => work.courseId == courseId && work.workId.isNotEmpty);
  if (attachment.examOrWorkId.isNotEmpty) {
    return works.where((work) => work.workId == attachment.examOrWorkId).singleOrNull;
  }
  // Older snapshots lack IDs. Never let list order decide between similar titles.
  final title = chaoxingCleanText(attachment.title);
  if (title.isEmpty) return null;
  final exact = works.where((work) => chaoxingCleanText(work.title) == title);
  if (exact.isNotEmpty) return exact.singleOrNull;
  return works.where((work) {
    final name = chaoxingCleanText(work.title);
    return name.isNotEmpty && (title.contains(name) || name.contains(title));
  }).singleOrNull;
}

/// When there are no cards, a notice title can refer to a same-course work.
List<ChaoxingWork> chaoxingNoticeRelatedWorks(ChaoxingSnapshot snapshot, ChaoxingNotice notice) {
  if (notice.courseId.isEmpty) return const [];
  final title = chaoxingCleanText(notice.title);
  if (title.isEmpty) return const [];
  return [
    for (final work in snapshot.works)
      if (work.courseId == notice.courseId &&
          chaoxingCleanText(work.title).isNotEmpty &&
          title.contains(chaoxingCleanText(work.title)))
        work,
  ];
}
