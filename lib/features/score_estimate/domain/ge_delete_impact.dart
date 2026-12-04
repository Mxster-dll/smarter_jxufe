import 'ge_deadline.dart';
import 'ge_memo.dart';
import 'ge_models.dart';

enum GeDeleteKind { course, deadline, memoImage }

/// Shared confirmation content, independent of dialogs and command output.
class GeDeleteImpact {
  const GeDeleteImpact._(this.title, this.message);

  factory GeDeleteImpact.course(GeCourse course) => GeDeleteImpact._(
    '删除课程',
    '「${course.name}」及其平时分项、截止事项和备忘录记录会被删除，无法恢复。'
        '应用私有目录中的备忘录图片文件会尽力清理。',
  );

  factory GeDeleteImpact.deadline(GeDeadline deadline) => GeDeleteImpact._(
    '删除截止日期',
    '确定删除「${deadline.displayTitle}」吗？GUI 重新排期时会撤销对应的系统提醒。',
  );

  factory GeDeleteImpact.memoImage(GeMemoImage image) => GeDeleteImpact._(
    '删除这张图片？',
    '「${image.fileName}」会从备忘录移除，无法恢复。应用私有目录中的图片文件会尽力清理。',
  );

  final String title;
  final String message;
}
