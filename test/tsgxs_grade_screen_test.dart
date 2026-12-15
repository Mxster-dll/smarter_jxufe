import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/library_edu/data/providers/tsgxs_providers.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_prefs.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';
import 'package:smarter_jxufe/features/library_edu/presentation/tsgxs_home_screen.dart';
import 'package:smarter_jxufe/features/read_credit/data/providers/read_credit_providers.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

class _NormalPrefs extends TsgxsExamPrefsStore {
  @override
  TsgxsAnswerMode get mode => TsgxsAnswerMode.normal;
}

void main() {
  testWidgets('仅有考试记录时，首页不把历史分数显示为本次成绩', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tsgxsExamPrefsProvider.overrideWith((ref) => _NormalPrefs()),
        tsgxsChaptersProvider.overrideWith((ref) => const []),
        readCreditProgressProvider.overrideWith(
          (ref) => const ReadCreditProgressBundle(),
        ),
        tsgxsGradesProvider.overrideWith((ref) => TsgxsGradeReport(
          current: null,
          history: const [
            TsgxsGrade(examTime: '2026-01-01', elapsed: '4分钟', score: '95'),
          ],
        )),
      ],
      child: const MaterialApp(home: TsgxsHomeScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('暂无本次成绩'), findsOneWidget);
    expect(find.text('95'), findsNothing);
    await tester.tap(find.byTooltip('成绩明细'));
    await tester.pumpAndSettle();
    expect(find.text('暂无本次成绩'), findsOneWidget);
    expect(find.text('考试记录'), findsOneWidget);
    expect(find.text('95'), findsOneWidget);
  });
}
