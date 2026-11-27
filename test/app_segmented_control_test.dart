import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
      find.ancestor(of: find.text('A'), matching: find.bySubtype<InkWell>()).first,
    );
    final longOption = tester.getSize(
      find.ancestor(
        of: find.text('A much longer option'),
        matching: find.bySubtype<InkWell>(),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(longOption.width, greaterThan(shortOption.width));
    expect(tester.getSize(find.byType(AppSegmentedControl<int>)).width, lessThan(400));
  });

  testWidgets('keeps a two-character horizontal option visibly pill-shaped', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppSegmentedControl<int>(
          segments: const [ButtonSegment(value: 0, label: Text('全部'))],
          selected: const {0},
          onSelectionChanged: (_) {},
        ),
      ),
    ));

    final hitTarget = tester.getSize(
      find.ancestor(of: find.text('全部'), matching: find.bySubtype<InkWell>()),
    );
    final capsuleMaterial = tester.element(find.text('全部'))
        .findAncestorWidgetOfExactType<Material>()!;
    final capsule = tester.getSize(find.byWidget(capsuleMaterial));
    final rail = tester.getSize(find.byType(AppSegmentedControl<int>));
    expect(tester.takeException(), isNull);
    expect(hitTarget.width, greaterThanOrEqualTo(44));
    expect(hitTarget.height, greaterThanOrEqualTo(44));
    expect(capsule.width, greaterThan(capsule.height));
    expect(capsule.height, greaterThanOrEqualTo(32));
    expect(rail.height, greaterThan(capsule.height));
    expect(rail.height, lessThanOrEqualTo(54));
  });

  testWidgets('keeps options on one row and scrolls horizontally when constrained', (tester) async {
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
    expect(tester.getSize(find.byType(AppSegmentedControl<int>)).height, lessThan(70));
    final optionTops = [
      for (final label in ['仅显示已选课程', '显示课程与考试', '查看全部安排'])
        tester.getTopLeft(
          find.ancestor(of: find.text(label), matching: find.bySubtype<InkWell>()),
        ).dy,
    ];
    expect(optionTops.toSet(), hasLength(1));
    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(AppSegmentedControl<int>),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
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
    await tester.pumpAndSettle();

    final selectedLabel = find.text('仅显示已选课程');
    final optionPadding = tester.widget<Padding>(
      find.ancestor(of: selectedLabel, matching: find.byType(Padding)).first,
    );
    expect(
      optionPadding.padding,
      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    );
    final selectedInk = find.ancestor(of: selectedLabel, matching: find.bySubtype<InkWell>());
    final railRect = tester.getRect(find.byType(AppSegmentedControl<int>));
    final selectedRect = tester.getRect(selectedInk);
    expect(selectedRect.left, greaterThan(railRect.left));
    expect(selectedRect.top, greaterThan(railRect.top));
    expect(selectedRect.height, greaterThanOrEqualTo(44));
    expect(tester.getTopLeft(find.text('显示课程与考试')).dy, greaterThan(selectedRect.bottom));
    final capsule = tester.widget<Material>(
      find.byKey(const ValueKey('app-segmented-highlight')),
    );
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

  testWidgets('slides the selected capsule without changing layout', (tester) async {
    var selection = {0};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => AppSegmentedControl<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('本周')),
              ButtonSegment(value: 1, label: Text('本月')),
            ],
            selected: selection,
            onSelectionChanged: (next) => setState(() => selection = next),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final originalSize = tester.getSize(find.byType(AppSegmentedControl<int>));
    final highlight = find.byKey(const ValueKey('app-segmented-highlight'));
    final startRect = tester.getRect(highlight);
    await tester.tap(find.text('本月'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));

    final movingRect = tester.getRect(highlight);
    final destinationRect = tester.getRect(
      find.ancestor(of: find.text('本月'), matching: find.byType(Material)).first,
    );
    expect(movingRect.left, greaterThan(startRect.left));
    expect(movingRect.left, lessThan(destinationRect.left));
    expect(tester.getSize(find.byType(AppSegmentedControl<int>)), originalSize);

    await tester.pumpAndSettle();
    expect(tester.getRect(highlight), destinationRect);
  });

  testWidgets('paints hover and selection with the same capsule outline', (tester) async {
    const hoverColor = Color(0xFF00AA00);
    const selectedColor = Color(0xFF0000FF);
    const capture = ValueKey('capsule-capture');
    const option = ValueKey('capsule-option');
    var selection = <int>{};
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
        hoverColor: hoverColor,
        colorScheme: const ColorScheme.light(primary: selectedColor),
      ),
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(
            key: capture,
            child: StatefulBuilder(
              builder: (context, setState) => AppSegmentedControl<int>(
                segments: const [
                  ButtonSegment(value: 0, label: SizedBox(key: option, width: 36)),
                ],
                selected: selection,
                onSelectionChanged: (next) => setState(() => selection = next),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(capture));
    Future<Set<Offset>> solidPixels(Color color) async {
      final image = await boundary.toImage();
      try {
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final rgba = ((color.toARGB32() & 0xFFFFFF) << 8) | 0xFF;
        return {
          for (var y = 0; y < image.height; y++)
            for (var x = 0; x < image.width; x++)
              if (bytes.getUint32((y * image.width + x) * 4) == rgba)
                Offset(x.toDouble(), y.toDouble()),
        };
      } finally {
        image.dispose();
      }
    }

    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    addTearDown(mouse.removePointer);
    final center = tester.getCenter(find.byKey(option));
    await mouse.moveTo(center);
    await tester.pumpAndSettle();
    final hovered = await tester.runAsync(() => solidPixels(hoverColor));

    await tester.tapAt(center);
    await mouse.moveTo(const Offset(10, 10));
    await tester.pumpAndSettle();
    final selected = await tester.runAsync(() => solidPixels(selectedColor));

    expect(hovered, isNotEmpty);
    expect(selected, hovered);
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
