import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_notice.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_snapshot.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_text.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_work.dart';

/// Match a work card to a work already present in the same course snapshot.
ChaoxingWork? chaoxingNoticeAttachmentWork(
  ChaoxingSnapshot snapshot, ChaoxingNoticeAttachment attachment, ChaoxingNotice notice,
) {
  if (!attachment.isWorkLike) return null;
  final title = chaoxingCleanText(attachment.title);
  final courseId = attachment.courseId.isNotEmpty ? attachment.courseId : notice.courseId;
  if (title.isEmpty || courseId.isEmpty) return null;
  for (final work in snapshot.works) {
    if (work.courseId != courseId) continue;
    final workTitle = chaoxingCleanText(work.title);
    if (workTitle.isNotEmpty && (title.contains(workTitle) || workTitle.contains(title))) {
      return work;
    }
  }
  return null;
}

/// When there are no cards, a notice title can refer to a same-course work.
List<ChaoxingWork> chaoxingNoticeRelatedWorks(ChaoxingSnapshot snapshot, ChaoxingNotice notice) {
  if (notice.courseId.isEmpty) return const [];
  final title = chaoxingCleanText(notice.title);
  if (title.isEmpty) return const [];
  return [
    for (final work in snapshot.works)
      if (work.courseId == notice.courseId &&
          work.title.trim().isNotEmpty &&
          title.contains(work.title.trim()))
        work,
  ];
}
