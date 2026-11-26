import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/design/app_segmented_control.dart';

void main() {
  const layoutChoices = [
    ButtonSegment(value: 0, label: Text('仅显示已选课程')),
    ButtonSegment(
      value: 1,
      label: Text('显示课程与考试'),
      icon: Icon(Icons.event_note),
    ),
    ButtonSegment(value: 2, label: Text('查看全部安排')),
  ];

  testWidgets('shrink-wraps within a horizontally unbounded parent', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: AppSegmentedControl<int>(
            segments: layoutChoices,
            selected: const {0},
            onSelectionChanged: (_) {},
          ),
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
    final size = tester.getSize(find.byType(AppSegmentedControl<int>));
    expect(size.width, lessThan(800));
    expect(size.height, lessThan(120));
  });

  testWidgets('sizes each horizontal option to its content', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: AppSegmentedControl<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('A')),
              ButtonSegment(value: 1, label: Text('A much longer option')),
            ],
            selected: const {0},
            onSelectionChanged: (_) {},
          ),
        ),
      ),
    ));

    final shortOption = tester.getSize(
      find.ancestor(of: find.text('A'), matching: find.byType(InkWell)).first,
    );
    final longOption = tester.getSize(
      find.ancestor(
        of: find.text('A much longer option'),
        matching: find.byType(InkWell),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(longOption.width, greaterThan(shortOption.width));
    expect(tester.getSize(find.byType(AppSegmentedControl<int>)).width, lessThan(400));
  });

  testWidgets('wraps horizontal options and grows in height when constrained', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 180,
            child: AppSegmentedControl<int>(
              segments: layoutChoices,
              selected: const {0},
              onSelectionChanged: (_) {},
            ),
          ),
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppSegmentedControl<int>)).width, 180);
    expect(tester.getSize(find.byType(AppSegmentedControl<int>)).height, greaterThan(70));
  });

  testWidgets('keeps the visible rail content-sized in a tight parent', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          child: AppSegmentedControl<int>(
            segments: const [ButtonSegment(value: 0, label: Text('Day'))],
            selected: const {0},
            onSelectionChanged: (_) {},
          ),
        ),
      ),
    ));

    final rail = find.descendant(
      of: find.byType(AppSegmentedControl<int>),
      matching: find.byWidgetPredicate(
        (widget) => widget is DecoratedBox && widget.decoration is ShapeDecoration,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(rail.first).width, lessThan(320));
  });

  testWidgets('keeps air around the capsule and uses the dark theme accent', (tester) async {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.teal,
      brightness: Brightness.dark,
    );
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(colorScheme: scheme),
      home: Scaffold(
        body: Center(
          child: AppSegmentedControl<int>(
            axis: Axis.vertical,
            segments: layoutChoices.take(2).toList(),
            selected: const {0},
            onSelectionChanged: (_) {},
          ),
        ),
      ),
    ));

    final selectedLabel = find.text('仅显示已选课程');
    final selectedInk = find.ancestor(of: selectedLabel, matching: find.byType(InkWell));
    final railRect = tester.getRect(find.byType(AppSegmentedControl<int>));
    final selectedRect = tester.getRect(selectedInk);
    expect(selectedRect.left, greaterThan(railRect.left));
    expect(selectedRect.top, greaterThan(railRect.top));
    expect(selectedRect.height, greaterThanOrEqualTo(48));
    expect(tester.getTopLeft(find.text('显示课程与考试')).dy, greaterThan(selectedRect.bottom));
    final capsule = tester.element(selectedLabel).findAncestorWidgetOfExactType<Material>()!;
    expect(capsule.shape, isA<StadiumBorder>());
    expect(capsule.color, scheme.primary);
    expect(DefaultTextStyle.of(tester.element(selectedLabel)).style.color, scheme.onPrimary);
  });

  testWidgets('fits narrow intrinsic dialogs with enlarged text', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: AlertDialog(
                content: AppSegmentedControl<int>(
                  segments: layoutChoices,
                  selected: const {0},
                  onSelectionChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppSegmentedControl<int>)).width,
        lessThan(320));
    expect(find.text('显示课程与考试'), findsOneWidget);
  });

  testWidgets('exposes selection and permits toggling to no selection', (tester) async {
    final semantics = tester.ensureSemantics();
    var selection = {0};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => AppSegmentedControl<int>(
            segments: const [ButtonSegment(value: 0, label: Text('全部'))],
            selected: selection,
            emptySelectionAllowed: true,
            onSelectionChanged: (next) => setState(() => selection = next),
          ),
        ),
      ),
    ));

    final option = find.bySemanticsLabel('全部');
    expect(tester.getSemantics(option), matchesSemantics(
      label: '全部', isButton: true, isInMutuallyExclusiveGroup: true,
      hasEnabledState: true, isEnabled: true, hasSelectedState: true,
      isSelected: true, isFocusable: true, hasFocusAction: true,
      hasTapAction: true,
    ));
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(selection, isEmpty);
    semantics.dispose();
  });

  testWidgets('switches one selection and skips disabled choices', (tester) async {
    final changes = <Set<int>>[];
    var selection = {0};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => AppSegmentedControl<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('本周')),
              ButtonSegment(value: 1, label: Text('本月')),
              ButtonSegment(value: 2, label: Text('本学期'), enabled: false),
            ],
            selected: selection,
            onSelectionChanged: (next) {
              changes.add(next);
              setState(() => selection = next);
            },
          ),
        ),
      ),
    ));

    await tester.tap(find.text('本周'));
    await tester.tap(find.text('本学期'));
    expect(changes, isEmpty);

    await tester.tap(find.text('本月'));
    await tester.pumpAndSettle();
    expect(changes, [{1}]);
    expect(selection, {1});
  });
}
