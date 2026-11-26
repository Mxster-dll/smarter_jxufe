import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_segmented_control.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_standard.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_standard_original_screen.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_standard_sheet.dart';

void main() {
  test(
    'bundled official document contains all original sections and tables',
    () {
      final document =
          jsonDecode(
                File(TiceStandardOriginalScreen.assetPath).readAsStringSync(),
              )
              as Map<String, dynamic>;
      final blocks = (document['blocks'] as List).cast<Map<String, dynamic>>();
      final paragraphs = blocks
          .where((block) => block['type'] == 'paragraph')
          .map((block) => block['text'] as String)
          .toList();
      final tables = blocks.where((block) => block['type'] == 'table').toList();
      expect(tables, hasLength(33));
      expect(paragraphs, contains('一、说明'));
      expect(paragraphs, contains('二、单项指标与权重'));
      expect(paragraphs, contains('三、评分表'));
      expect(paragraphs, contains('（二）加分指标评分表'));
      expect(paragraphs, contains('附表7'));
      final tableText = tables
          .expand(
            (table) => (table['rows'] as List).expand((row) => row as List),
          )
          .map((value) => '$value')
          .join(' ');
      expect(tableText, contains('50米×8往返跑'));
      expect(tableText, contains('1000米跑'));
      expect(tableText, contains('800米跑'));
      for (final table in tables) {
        final rows = (table['rows'] as List).cast<List>();
        expect(rows.every((row) => row.length == rows.first.length), isTrue);
      }
      expect(document['source'], startsWith('https://www.csh.moe.edu.cn/'));
      expect(document['sha256'], isA<String>());
    },
  );

  testWidgets(
    'renders original text, tables and native score-page navigation',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const document = <String, dynamic>{
        'title': '国家学生体质健康标准（2014年修订）',
        'source': 'https://www.csh.moe.edu.cn/official',
        'blocks': [
          {'type': 'paragraph', 'text': '一、说明'},
          {'type': 'paragraph', 'text': '本标准适用于普通高等学校学生。'},
          {'type': 'paragraph', 'text': '二、单项指标与权重'},
          {
            'type': 'table',
            'rows': [
              ['项目', '权重'],
              ['体重指数（BMI）', '15'],
            ],
          },
          {'type': 'paragraph', 'text': '三、评分表'},
          {
            'type': 'table',
            'rows': [
              ['得分', '男生标准'],
              ['100', '示例'],
            ],
          },
          {'type': 'paragraph', 'text': '附表7'},
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: TiceStandardOriginalScreen(
            sex: TiceSex.female,
            level: TiceYearLevel.upper,
            documentLoader: () async => jsonEncode(document),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('国家学生体质健康标准（2014年修订）'), findsOneWidget);
      expect(find.text('一、说明'), findsOneWidget);
      expect(find.text('本标准适用于普通高等学校学生。'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ticeOriginalSection_1')));
      await tester.pumpAndSettle();
      expect(find.text('体重指数（BMI）'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ticeOriginalSection_2')));
      await tester.pumpAndSettle();
      expect(find.text('示例'), findsOneWidget);
      expect(
        find.byKey(const Key('ticeOriginalOpenStandardTable')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('ticeOriginalOpenStandardTable')));
      await tester.pumpAndSettle();
      expect(find.byType(TiceStandardScreen), findsOneWidget);
      final switcher = tester.widget<AppSegmentedControl<TiceSex>>(
        find.byKey(const Key('ticeStandardSexSwitch')),
      );
      expect(switcher.selected, {TiceSex.female});
      expect(find.text('大三大四'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(TiceStandardOriginalScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
