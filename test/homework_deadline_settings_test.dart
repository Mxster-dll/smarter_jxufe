import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';
import 'package:smarter_jxufe/features/settings/presentation/widgets/settings_cards_homework.dart';

void main() {
  testWidgets('设置卡提供阈值与阈值前后格式，并即时更新偏好', (tester) async {
    final store = HomeworkDeadlinePrefsStore(skipPersistence: true);
    await tester.pumpWidget(ProviderScope(
      overrides: [homeworkDeadlinePrefsProvider.overrideWith((ref) => store)],
      child: const MaterialApp(
        home: Scaffold(body: SettingsHomeworkDeadlineCard()),
      ),
    ));

    expect(find.text('超过阈值后'), findsOneWidget);
    expect(find.text('阈值前'), findsOneWidget);
    expect(find.text('阈值（天）'), findsOneWidget);
    expect(find.byKey(const Key('homeworkDeadlineBeforeFormat')), findsOneWidget);
    expect(find.byKey(const Key('homeworkDeadlineAfterFormat')), findsOneWidget);
    expect(store.value.thresholdDays, 3);
    expect(store.value.beforeThreshold, HomeworkDeadlineFormat.daysAndHours);
    expect(store.value.afterThreshold, HomeworkDeadlineFormat.days);

    await tester.tap(find.byKey(const Key('homeworkDeadlineBeforeFormat')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小时').last);
    await tester.pumpAndSettle();
    expect(store.value.beforeThreshold, HomeworkDeadlineFormat.hours);
  });
}
