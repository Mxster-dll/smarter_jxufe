/// 「团队人数」输入件守卫（`lib/shared/widgets/team_size_picker.dart`）。
///
/// 用户 2026-10-11：「我希望设置人数时给出一些常见选项，2、3、10人」——
/// 三处设置人数的地方（材料库表单 / 竞赛奖励弹层 / 推免加分项弹层）**共用这一件**，
/// 所以它的口径（常用档位、上下界、Key 前缀）只在这里钉一次。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/shared/domain/team_size.dart';
import 'package:smarter_jxufe/shared/widgets/team_size_picker.dart';

void main() {
  /// 挂一个可交互的宿主（记住当前值）。
  Future<List<int>> pumpPicker(
    WidgetTester tester, {
    int initial = 3,
    int minSize = kMinTeamSize,
    String keyPrefix = 't',
  }) async {
    final seen = <int>[];
    var value = initial;
    await tester.pumpWidget(
      MaterialApp(
        theme: appLightTheme,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => TeamSizePicker(
              value: value,
              keyPrefix: keyPrefix,
              minSize: minSize,
              onChanged: (v) => setState(() {
                value = v;
                seen.add(v);
              }),
            ),
          ),
        ),
      ),
    );
    return seen;
  }

  String valueText(WidgetTester tester, [String prefix = 't']) =>
      tester.widget<Text>(find.byKey(Key('${prefix}Value'))).data!;

  test('常用档位只有一份 = kCommonTeamSizes（2 / 3 / 10）', () {
    expect(kCommonTeamSizes, [2, 3, 10]);
  });

  testWidgets('三枚常用档位都在，点一下就落到那一档', (tester) async {
    final seen = await pumpPicker(tester, initial: 2);
    for (final n in kCommonTeamSizes) {
      expect(find.byKey(Key('tQuick-$n')), findsOneWidget);
    }
    expect(valueText(tester), '2 人');

    await tester.tap(find.byKey(const Key('tQuick-10')));
    await tester.pumpAndSettle();
    expect(valueText(tester), '10 人');
    expect(seen, [10]);

    await tester.tap(find.byKey(const Key('tQuick-2')));
    await tester.pumpAndSettle();
    expect(valueText(tester), '2 人');
    expect(seen, [10, 2]);
  });

  testWidgets('常用人数只有当前档位带有选中语义', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpPicker(tester, initial: 3);

    bool? isSelected(int n) => tester
        .getSemantics(find.bySemanticsLabel('$n'))
        .flagsCollection
        .isSelected
        .toBoolOrNull();

    expect(isSelected(3), isTrue);
    expect(isSelected(2), isFalse);
    expect(isSelected(10), isFalse);

    await tester.tap(find.byKey(const Key('tQuick-10')));
    await tester.pumpAndSettle();
    expect(isSelected(10), isTrue);
    expect(isSelected(3), isFalse);
    semantics.dispose();
  });

  testWidgets('步进器照旧：+ / - 各走一格，到上界 / 下界即禁用', (tester) async {
    await pumpPicker(tester, initial: kMaxTeamSize, minSize: kMinTeamSize);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('tPlus')))
          .onPressed,
      isNull,
      reason: '到 kMaxTeamSize 上界 → + 禁用',
    );
    await tester.tap(find.byKey(const Key('tMinus')));
    await tester.pumpAndSettle();
    expect(valueText(tester), '${kMaxTeamSize - 1} 人');
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('tPlus')))
          .onPressed,
      isNotNull,
    );

    // 下界 = 1（两个弹层的口径）：1 人时 - 禁用。
    await pumpPicker(tester, initial: 1, minSize: kMinTeamSize);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('tMinus')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('材料库表单的下界 = 2：- 在 2 人时禁用，且「2」这档不被过滤掉', (tester) async {
    // 材料库那处传 minSize: 2（1 人就是个人赛，不给选出来的机会）。
    await pumpPicker(tester, initial: 2, minSize: 2);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('tMinus')))
          .onPressed,
      isNull,
      reason: '2 人已是最小',
    );
    expect(find.byKey(const Key('tQuick-2')), findsOneWidget);
  });

  testWidgets('Key 前缀可换（三处调用各自的既有 Key 名）', (tester) async {
    await pumpPicker(tester, initial: 3, keyPrefix: 'materialTeamSize');
    expect(find.byKey(const Key('materialTeamSizeValue')), findsOneWidget);
    expect(find.byKey(const Key('materialTeamSizeQuick-3')), findsOneWidget);
    await pumpPicker(tester, initial: 3, keyPrefix: 'awardTeamSize');
    expect(find.byKey(const Key('awardTeamSizeValue')), findsOneWidget);
    await pumpPicker(tester, initial: 3, keyPrefix: 'recTeamSize');
    expect(find.byKey(const Key('recTeamSizeValue')), findsOneWidget);
  });

  test('源码守卫：三处设置人数都必须用共用件，不许再手拼那对 IconButton', () {
    const callSites = [
      'lib/features/materials/presentation/widgets/material_edit_dialog.dart',
      'lib/features/competition_award/presentation/award_record_sheet.dart',
      'lib/features/recommendation/presentation/recommendation_screen.dart',
    ];
    for (final path in callSites) {
      final src = File(path).readAsStringSync();
      expect(src.contains('TeamSizePicker('), isTrue, reason: path);
      expect(
        src.contains('TeamSizePlus'),
        isFalse,
        reason: '$path 仍在自己拼人数步进器（Key 应由共用件按前缀生成）',
      );
    }
    // 常用档位只有一个出处。
    final shared = File('lib/shared/domain/team_size.dart').readAsStringSync();
    expect(shared.contains('kCommonTeamSizes'), isTrue);
    for (final path in callSites) {
      expect(
        File(path).readAsStringSync().contains('kCommonTeamSizes'),
        isFalse,
        reason: '$path 不该自己列一份常用人数',
      );
    }
  });
}
