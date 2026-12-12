import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/data_center/data/datasource/dzj_api_support.dart';
import 'package:smarter_jxufe/features/data_center/data/models/data_center_models.dart';
import 'package:smarter_jxufe/features/data_center/domain/borrow_statistics.dart';
import 'package:smarter_jxufe/features/data_center/presentation/widgets/data_center_overview_cards.dart';

void main() {
  testWidgets('借阅来源失败时显示卡片错误', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => dcBorrowCard(
            context,
            const DataCenterOverview(borrowCountsAvailable: false),
          ),
        ),
      ),
    ));

    expect(find.text('借阅统计读取失败'), findsOneWidget);
    expect(find.text('0 本'), findsNothing);
  });

  test('借阅统计按周、月、年排列，并区分零值与缺项', () {
    expect(
      projectBorrowStatistics({'本年': 5, '本周': 0, '其他': 12}),
      [
        (label: '本周', count: 0, displayCount: 0),
        (label: '本月', count: null, displayCount: 0),
        (label: '本年', count: 5, displayCount: 5),
      ],
    );
  });

  test('成功返回空表时仍保留三个没有记录的周期', () {
    expect(
      projectBorrowStatistics({}),
      [
        (label: '本周', count: null, displayCount: 0),
        (label: '本月', count: null, displayCount: 0),
        (label: '本年', count: null, displayCount: 0),
      ],
    );
  });

  test('校方返回的无效计数不视作明确的零', () {
    expect(dzjChartRowsToMap({
      'data': [
        ['product', '借书数量'],
        ['本周', '0'],
        ['本月', null],
        ['本年', 3],
      ],
    }), {'本周': 0, '本年': 3});
  });
}
