import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/design/app_states.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/course_selection_application.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';
import 'package:smarter_jxufe/features/ims/course_selection/data/providers/course_selection_providers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_extra_row.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_parsers.dart';
import 'package:smarter_jxufe/features/ims/course_selection/presentation/selection_extra_screens.dart';

void main() {
  testWidgets('timetable keeps the original credits and availability text', (
    tester,
  ) async {
    final row = SelectionExtraRow.fromCells({
      'kc': '[DEMO101] 示例课程',
      'xf': '2.50',
      'xkrs': '28',
      'qdrs': '2（待审核）',
    }, timetable: true);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        selectionTimetableProvider.overrideWith(
          (ref, channel) async => (rows: [row], total: 1),
        ),
      ],
      child: const MaterialApp(
        home: SelectionTimetableScreen(channel: SelectionChannel.plan),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('示例课程'), findsOneWidget);
    expect(find.text('2.50 学分 · 已选 28 · 可选 2（待审核）'), findsOneWidget);
  });

  testWidgets('expansion shows capacity text and review opinion', (tester) async {
    final row = SelectionExtraRow.fromCells({
      'kc': '[DEMO101] 示例课程',
      'xkrssx': '暂未公布',
      'xkrs': '28',
      'hfyj': '待复核',
    }, timetable: false);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        selectionExpandProvider.overrideWith(
          (ref, channel) async => (rows: [row], total: 1),
        ),
      ],
      child: const MaterialApp(
        home: SelectionExpandScreen(channel: SelectionChannel.plan),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('限选 暂未公布 · 已选 28'), findsOneWidget);
    expect(find.text('审核意见：待复核'), findsOneWidget);
    expect(find.textContaining('提交申请请在教务系统「申请扩容」页操作。'), findsOneWidget);
  });

  testWidgets('an unavailable expansion list does not present an empty result', (
    tester,
  ) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        selectionExpandProvider.overrideWith((ref, channel) async {
          throw const SelectionQueryUnavailable.noStudentId();
        }),
      ],
      child: const MaterialApp(
        home: SelectionExpandScreen(channel: SelectionChannel.plan),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('未找到本账号的教务学号，请先同步学籍信息。'), findsOneWidget);
    expect(find.text('没有可申请扩容的教学班'), findsNothing);
  });

  testWidgets('an invalid cancelled report shows a friendly error, not an empty list', (
    tester,
  ) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        cancelledCoursesProvider.overrideWith((ref) async =>
            parseCancelledCourses('<p>private-maintenance</p>').courses),
      ],
      child: const MaterialApp(home: SelectionCancelledScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(AppErrorState), findsOneWidget);
    expect(find.text('未能读取被取消课程的教务报表，请稍后重试。'), findsOneWidget);
    expect(find.text('没有被取消的选课'), findsNothing);
    expect(find.textContaining('private-maintenance'), findsNothing);
  });
}
