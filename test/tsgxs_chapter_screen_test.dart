import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/features/library_edu/data/providers/tsgxs_providers.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_api_remote_datasource.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_prefs.dart';
import 'package:smarter_jxufe/features/library_edu/data/tsgxs_progress_store.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_exam.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';
import 'package:smarter_jxufe/features/library_edu/presentation/tsgxs_chapter_screen.dart';

class _VisitedStore extends Fake implements TsgxsVisitedStore {
  @override
  Set<String> load() => {};
}

class _ExamPrefs extends TsgxsExamPrefsStore {
  _ExamPrefs(this.mode);

  @override
  final TsgxsAnswerMode mode;
}

void main() {
  const chapter = TsgxsChapter(
    id: 'chapter',
    title: '本馆概况',
    isVisitAll: false,
    examinations: 1,
    nodes: [
      TsgxsNode(id: 'clue', name: '示例线索', imageUrl: ''),
      TsgxsNode(id: 'unnamed-clue', imageUrl: ''),
    ],
  );

  Future<void> showMap(
    WidgetTester tester,
    TsgxsAnswerMode mode, {
    bool locked = false,
    VoidCallback? onReadExam,
  }) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tsgxsExamPrefsProvider.overrideWith((ref) => _ExamPrefs(mode)),
        tsgxsVisitedStoreProvider.overrideWith((ref) => _VisitedStore()),
        tsgxsChaptersProvider.overrideWith((ref) => [chapter]),
        tsgxsChapterProvider(chapter.id).overrideWith((ref) {
          if (locked) throw const TsgxsAccessDeniedException('尚未解锁');
          return chapter;
        }),
        tsgxsExamStatusProvider(chapter.id).overrideWith((ref) {
          onReadExam?.call();
          return const TsgxsExamStatus(
            state: TsgxsExamState.blocked,
            message: '线索未学完',
          );
        }),
      ],
      child: MaterialApp(home: TsgxsChapterScreen(chapterId: chapter.id)),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('公共模式显示线索，未学完时只提示', (tester) async {
    await showMap(tester, TsgxsAnswerMode.normal);
    expect(find.text('示例线索'), findsOneWidget);
    expect(find.text('线索 2'), findsOneWidget);
    expect(find.text('通过此章节'), findsNothing);
    await tester.tap(find.text('开始闯关'));
    await tester.pumpAndSettle();
    expect(find.text('还不能开始答题'), findsOneWidget);
  });

  testWidgets('后门模式显示通过入口而非线索卡片', (tester) async {
    await showMap(tester, TsgxsAnswerMode.backdoor);
    expect(find.text('示例线索'), findsNothing);
    expect(find.text('线索 2'), findsNothing);
    expect(find.text('通过此章节'), findsOneWidget);
  });

  testWidgets('未解锁时没有章节入口，也不读取考试状态', (tester) async {
    var examReads = 0;
    await showMap(tester, TsgxsAnswerMode.backdoor,
        locked: true, onReadExam: () => examReads++);
    expect(find.text('本章尚未解锁'), findsOneWidget);
    expect(find.text('通过此章节'), findsNothing);
    expect(find.text('开始闯关'), findsNothing);
    expect(examReads, 0);
  });
}
