import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';

/// Text projection of the shared selection-result presentation model.
String selectionResultHuman(
  SelectionResult result, {
  SelectionDropWindowState? dropWindow,
  SelectionResultScope? scope,
}) => [
  if (scope != null) scope.label,
  if (result.termLabel.isNotEmpty) result.termLabel,
  for (final metric in result.displayMetrics)
    '${metric.label}：${metric.value}',
  ...result.displayCategoryLabels,
  ?dropWindow?.notice,
  if (result.courses.isEmpty)
    scope?.emptyMessage ?? SelectionResult.emptyMessage
  else ...[
    result.coursesTitle,
    for (final course in result.courses) ...[
      course.name,
      if (course.displaySubtitle.isNotEmpty) '  ${course.displaySubtitle}',
      if (course.timePlace.isNotEmpty) '  ${course.timePlace}',
      if (course.displayClassLabel case final label?) '  $label',
      if (dropWindow != null)
        '  ${dropWindow.showsDropMenu(course) ? '退选入口可用；提交前仍会重新核对' : '退选入口不可用'}',
    ],
  ],
].join('\n');
