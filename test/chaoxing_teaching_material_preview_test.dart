import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/chaoxing/domain/chaoxing_course_progress.dart';
import 'package:smarter_jxufe/features/chaoxing/presentation/chaoxing_teaching_material_preview_screen.dart';

void main() {
  const chapter = ChaoxingChapter(index: '2', name: '进程管理');
  const section = ChaoxingChapterSection(
    code: '2.1',
    name: '进程与线程',
    pendingPoints: 1,
    knowledgeId: 'synthetic-knowledge-id',
  );

  testWidgets('原生预览自动加载并逐页显示，不把阅读区域交给浏览器', (tester) async {
    var loadCalls = 0;
    var exported = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ChaoxingTeachingMaterialPreviewScreen(
          courseName: 'Linux 操作系统',
          chapter: chapter,
          section: section,
          onLoadPages: () async {
            loadCalls++;
            return [
              Uint8List.fromList([1, 2, 3]),
              Uint8List.fromList([4, 5, 6]),
            ];
          },
          onExportPdf: (_) async => exported = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(loadCalls, 1);
    expect(find.text('课件预览'), findsOneWidget);
    expect(
      find.text('Linux 操作系统 · 2. 进程管理 · 2.1 进程与线程'),
      findsOneWidget,
    );
    expect(find.text('2 页'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
    expect(
      find.byKey(const Key('chaoxingTeachingMaterialRetry')),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('chaoxingExportTeachingMaterial')));
    await tester.pumpAndSettle();
    expect(exported, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('读取失败保留原生错误态并可重试', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ChaoxingTeachingMaterialPreviewScreen(
          courseName: 'Linux 操作系统',
          chapter: chapter,
          section: section,
          onLoadPages: () async {
            attempts++;
            if (attempts == 1) throw const FormatException('完整页序未读取到');
            return [
              Uint8List.fromList([1, 2, 3]),
            ];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('课件页面加载失败'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chaoxingTeachingMaterialRetry')));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('1 页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
