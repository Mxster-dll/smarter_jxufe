/// 「找空闲教室」页面的 widget 测试（**全 provider 造假**，不碰网络与 Hive）。
///
/// 覆盖两件在真机上不好复现的事：
/// 1. 「我的校区」预填（store 异步加载 → 必须 `watch` + 拿到值才落闸）；
/// 2. 两个模式在页面上的接线（条件 → 结果卡、点某行跳到「按教室查空闲」）。
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/domain/entities/classroom.dart';
import 'package:smarter_jxufe/features/campus_address/data/my_campus_prefs.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/classroom_alias_store.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/providers/public_query_providers.dart';
import 'package:smarter_jxufe/features/ims/public_query/data/public_query_prefs.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_query.dart';
import 'package:smarter_jxufe/features/ims/public_query/domain/public_timetable.dart';
import 'package:smarter_jxufe/features/ims/public_query/presentation/classroom_free_screen.dart';
import 'package:smarter_jxufe/features/ims/schedule/data/providers/live_class_providers.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/class_time.dart';
import 'package:smarter_jxufe/features/ims/schedule/domain/period_time.dart';

/// 假的「我的校区」store：直接把偏好当已加载（不走 Hive）。
class _FakeCampusStore extends MyCampusStore {
  _FakeCampusStore(this._value);

  final MyCampus? _value;

  @override
  MyCampus? get campus => _value;
}

/// 假的「公共查询偏好」store：直接给出默认教学楼（不走 Hive）。
class _FakePrefsStore extends PublicQueryPrefsStore {
  _FakePrefsStore(this._building);

  final PublicQueryBuilding? _building;

  @override
  PublicQueryBuilding? get defaultBuilding => _building;

  @override
  Future<void> ensureLoaded() async {}
}

/// 假的「教室别名表」store：**不落盘**，只保留内存态。
///
/// ⚠ 本文件顶部那条纪律同样适用于它：widget 测试里绝不能真去 `Hive.openBox`
/// （Hive 的异步错误会冒到 zone 上把测试判失败）。被 override 的 provider 不会调
/// `ensureLoaded`，这里再把它压成空实现，表就只在内存里长。
class _FakeAliasStore extends ClassroomAliasStore {
  @override
  Future<void> ensureLoaded() async {}
}

const _terms = <PublicQueryTerm>[
  PublicQueryTerm(xn: 2026, xqM: 0, name: '2026-2027学年第一学期'),
  PublicQueryTerm(xn: 2025, xqM: 1, name: '2025-2026学年第二学期'),
];

const _campuses = <PublicQueryOption>[
  PublicQueryOption(code: '1', name: '蛟桥园校区'),
  PublicQueryOption(code: '3', name: '麦庐园校区'),
];

const _buildings = <PublicQueryOption>[
  PublicQueryOption(code: '32', name: '北区综合楼'),
  PublicQueryOption(code: '35', name: '白云楼'),
];

const _classrooms = <PublicQueryOption>[
  PublicQueryOption(code: '1000264', name: '麦一教1108[40][一般教室]'),
  PublicQueryOption(code: '1000265', name: '麦一教1109[60][公共实验室]'),
  PublicQueryOption(code: '1000266', name: '麦一教1110[30][公共实验室]'),
];

/// 一间有课的教室（周三 1-2 节，2-17 周）+ 一间整学期没课。
final _timetables = <PublicTimetable>[
  const PublicTimetable(
    fields: [
      (label: '校区', value: '麦庐园校区'),
      (label: '楼房', value: '一教楼'),
      (label: '教室类型', value: '一般教室'),
      (label: '教室', value: '麦一教1108(40)'),
    ],
    owner: '麦一教1108',
    cells: [
      PublicTimetableCell(
        weekday: 3,
        periodIndex: 1,
        startPeriod: 1,
        endPeriod: 2,
        text: '高等数学 4 张三 [2-17]周 1-2节',
        parts: ['高等数学', '4', '张三', '[2-17]周', '1-2节'],
        startWeek: 2,
        endWeek: 17,
        parity: WeekParity.every,
      ),
    ],
  ),
  const PublicTimetable(
    fields: [
      (label: '校区', value: '麦庐园校区'),
      (label: '楼房', value: '一教楼'),
      (label: '教室类型', value: '公共实验室'),
      (label: '教室', value: '麦一教1110(30)'),
    ],
    owner: '麦一教1110',
    cells: [],
  ),
];

/// 作息表固定成内置兜底表。
///
/// 节次自动选段要读它，而**真实仓库会去开 Hive / 联网** → widget 测试里必须 override，
/// 否则那条 Hive 错误会冒到 zone 上把测试判失败（与 `theme_dark_test` 同一类坑）。
const PeriodTable _periodTable = PeriodTable.builtin;

List<Override> _periodOverrides() => [
  currentPeriodTableProvider.overrideWith((ref) async => _periodTable),
  cachedPeriodTableProvider.overrideWith((ref) async => _periodTable),
];

Future<void> _pumpPage(
  WidgetTester tester, {
  MyCampus? myCampus = MyCampus.mailu,
  List<PublicQueryOption> classrooms = _classrooms,
  PublicQueryBuilding? defaultBuilding,
  DateTime? now,
  ThemeData? theme,
  Size physicalSize = const Size(1100, 2600),
  double dpr = 1,
  Key? boundaryKey,
  _FakeAliasStore? aliasStore,
  PublicQueryResult? report,
}) async {
  tester.view.physicalSize = physicalSize;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final Widget page = ClassroomFreeScreen(now: now ?? DateTime(2026, 9, 16));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ..._periodOverrides(),
        myCampusStoreProvider.overrideWith((ref) => _FakeCampusStore(myCampus)),
        publicQueryPrefsStoreProvider.overrideWith(
          (ref) => _FakePrefsStore(defaultBuilding),
        ),
        // ⚠ 必须 override：真实 store 的 `ensureLoaded()` 会去 `Hive.openBox`，
        //   而 widget 测试里 Hive 未初始化 → 那个**异步** HiveError 会在测试结束后
        //   冒到 zone 上把用例判失败（本文件顶部记的同一类坑，见 `home_grid_prefs.dart`
        //   的「widget 测试会静默挂死」那条）。所以连默认值也给假的。
        classroomAliasStoreProvider.overrideWith(
          (ref) => aliasStore ?? _FakeAliasStore(),
        ),
        publicQueryTermsProvider.overrideWith((ref) async => _terms),
        publicQueryCampusesProvider.overrideWith((ref) async => _campuses),
        publicQueryBuildingsProvider.overrideWith(
          (ref, campusCode) async => _buildings,
        ),
        publicQueryClassroomsProvider.overrideWith(
          (ref, key) async => classrooms,
        ),
        publicQueryReportProvider.overrideWith(
          (ref, request) async =>
              report ?? PublicQueryResult(html: '', timetables: _timetables),
        ),
      ],
      child: MaterialApp(
        theme: theme ?? ThemeData.light(),
        home: boundaryKey == null
            ? page
            : RepaintBoundary(key: boundaryKey, child: page),
      ),
    ),
  );
  // 首帧（provider 还在飞）→ 放几帧让 fake future 落地。
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

/// 一次像素采样：`RepaintBoundary.toImage` → rawRgba。
class _Pixels {
  _Pixels(this.width, this.height, this.bytes);

  final int width;
  final int height;
  final ByteData bytes;

  Color at(int x, int y) {
    final i = (y * width + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }
}

/// 把 [boundaryKey] 那块真实栅格化出来（要真异步 → 必须 `runAsync`）。
Future<_Pixels> _capturePixels(
  WidgetTester tester,
  Key boundaryKey, {
  double ratio = 1,
}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(boundaryKey),
  );
  late _Pixels pixels;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    pixels = _Pixels(image.width, image.height, data!);
    image.dispose();
  });
  return pixels;
}

bool _near(Color a, Color b, {int tolerance = 8}) =>
    (a.r - b.r).abs() * 255 <= tolerance &&
    (a.g - b.g).abs() * 255 <= tolerance &&
    (a.b - b.b).abs() * 255 <= tolerance;

/// 扫描一个圆角矩形件里**与文字无关**的那些列：贯穿整个高度的异色列 = 那条细线。
///
/// 两个判据合起来才干净：
/// 1. 只看离每个格子的中心 [glyphMargin] 之外的列 —— 格子中央那串白色数字（含抗锯齿
///    边缘）本身就在像素上占满整个高度，容易被误判成「贯穿的异色列」；
/// 2. 这些列必须**上到下整列同色**（异色行数 ≥ 满高的 [fullHeightRatio] 才算）——
///    接缝是两格各画一块底留下的色差，必然是贯穿的；而文字影响只出现在字形附近。
List<String> _scanSolidRect(
  _Pixels pixels,
  Rect rect,
  Color fill, {
  required double ratio,
  required List<Rect> glyphRects,
  double inset = 10,
  double glyphMargin = 14,
  double fullHeightRatio = 0.9,
}) {
  final x0 = ((rect.left + inset) * ratio).round();
  final x1 = ((rect.right - inset) * ratio).round();
  final y0 = ((rect.top + 1) * ratio).round();
  final y1 = ((rect.bottom - 1) * ratio).round();
  final rows = y1 - y0 + 1;
  final bad = <String>[];
  var scanned = 0;
  for (var x = x0; x <= x1; x++) {
    final logicalX = x / ratio;
    final nearGlyph = glyphRects.any(
      (r) => (logicalX - r.center.dx).abs() < glyphMargin,
    );
    if (nearGlyph) continue;
    scanned++;
    var off = 0;
    var firstOff = -1;
    for (var y = y0; y <= y1; y++) {
      if (_near(pixels.at(x, y), fill)) continue;
      off++;
      if (firstOff < 0) firstOff = y;
    }
    if (off >= rows * fullHeightRatio) {
      bad.add(
        'x=$x（逻辑 ${logicalX.toStringAsFixed(1)}）有 $off/$rows 行不是底色：'
        '#${pixels.at(x, firstOff).toARGB32().toRadixString(16)}'
        ' ≠ #${fill.toARGB32().toRadixString(16)}',
      );
    }
  }
  expect(
    scanned,
    greaterThan(8),
    reason: '排除字形附近的列之后还得剩够多的列可比（否则这条测试等于没扫）',
  );
  return bad;
}

/// 横向拖动选节：从第 [from] 节拖到第 [to] 节。
///
/// ⚠ 必须**分多步**移动：越过 touch slop 的那一次移动只会触发 `onHorizontalDragStart`，
/// 它本身不作为 update 送达（`DragStartBehavior.start`）—— 一步到位的话拖动只等于
/// 「按了一下」，一格都选不中。真实手指拖动本来也是密密麻麻的 move 事件。
Future<void> _dragPeriods(
  WidgetTester tester, {
  required int from,
  required int to,
  int steps = 8,
}) async {
  final start = tester.getCenter(find.byKey(Key('classroomFreePeriod-$from')));
  final end = tester.getCenter(find.byKey(Key('classroomFreePeriod-$to')));
  final gesture = await tester.startGesture(start);
  await _glide(tester, gesture, start, end, steps: steps);
  await gesture.up();
  await tester.pumpAndSettle();
}

/// 让一根已经按下去了的手指从 [from] 滑到 [to]（分 [steps] 步）。
Future<void> _glide(
  WidgetTester tester,
  TestGesture gesture,
  Offset from,
  Offset to, {
  int steps = 8,
}) async {
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(Offset.lerp(from, to, i / steps)!);
    await tester.pump();
  }
}

void main() {
  testWidgets('「我的校区」预填：进页面就带上麦庐园校区，并出结果', (tester) async {
    await _pumpPage(tester);
    // 「查询范围」的校区下拉已经选中麦庐园（不再是「请选择校区」的占位）。
    expect(find.text('麦庐园校区'), findsOneWidget);
    expect(find.text('先选一个校区'), findsNothing);
    // 默认条件：第 N 周 + 周三 + 1-2 节。麦一教1108 周三 1-2 有课 → 只剩没课的教室。
    expect(find.byKey(const Key('classroomFreeSummary')), findsOneWidget);
    expect(find.byKey(const Key('classroomFreeRow-麦一教1110')), findsOneWidget);
    expect(find.byKey(const Key('classroomFreeRow-麦一教1108')), findsNothing);
  });

  testWidgets('没设「我的校区」→ 保持「请选择校区」并给提示', (tester) async {
    await _pumpPage(tester, myCampus: null);
    expect(find.text('请选择校区'), findsOneWidget);
    expect(find.text('先选一个校区'), findsOneWidget);
    expect(find.byKey(const Key('classroomFreeSummary')), findsNothing);
  });

  testWidgets('无法识别的报表不会在两种模式中报告空闲', (tester) async {
    await _pumpPage(
      tester,
      report: const PublicQueryResult(html: '<html></html>', timetables: []),
    );
    expect(find.textContaining('不能确认空闲时段'), findsOneWidget);
    expect(find.byKey(const Key('classroomFreeSummary')), findsNothing);

    await tester.tap(find.text('按教室查空闲'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('classroomFreePickRoom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('classroomFreeRoomOption-1000264')));
    await tester.pumpAndSettle();

    expect(find.textContaining('不能确认空闲时段'), findsOneWidget);
    expect(find.byKey(const Key('classroomRoomHeader')), findsNothing);
    expect(find.byKey(const Key('classroomFreeRetry')), findsOneWidget);
  });

  testWidgets('点结果行 → 切到「按教室查空闲」并带上这间教室', (tester) async {
    await _pumpPage(tester);
    await tester.tap(find.byKey(const Key('classroomFreeRow-麦一教1110')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // 模式 B 的选区出现，且教室名已填。
    expect(find.byKey(const Key('classroomFreePickRoom')), findsOneWidget);
    final label = tester
        .widget<Text>(find.byKey(const Key('classroomFreeRoomLabel')))
        .data;
    expect(label, contains('麦一教1110'));
    expect(find.byKey(const Key('classroomRoomHeader')), findsOneWidget);
  });

  testWidgets('按教室模式：弹层选教室 → 出整学期固定空闲', (tester) async {
    await _pumpPage(tester);
    // 手工切到模式 B（分段按钮第二段）。
    await tester.tap(find.text('按教室查空闲'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('classroomFreePickRoom')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('classroomFreeRoomOption-1000264')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester
          .widget<Text>(find.byKey(const Key('classroomFreeRoomLabel')))
          .data,
      contains('麦一教1108'),
    );
    // 麦一教1108 只占周三 1-2（2-17 周）→ 周三 1-2 不该进「每周都空」。
    expect(find.byKey(const Key('classroomRoomCommon')), findsOneWidget);
    expect(find.text('周三 1-2 节'), findsNothing);
    expect(find.text('周一 1-5 节'), findsOneWidget);
  });

  testWidgets('选楼房后只列报表内教室，不加入仅目录可见的其他教室', (tester) async {
    await _pumpPage(tester);
    const directoryOnly = Key('classroomFreeRow-麦一教1109');
    const inReport = Key('classroomFreeRow-麦一教1110');
    expect(find.byKey(directoryOnly), findsOneWidget);
    await tester.tap(find.byKey(const Key('classroomFreeBuilding')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('白云楼').last);
    await tester.pumpAndSettle();
    expect(find.text('白云楼'), findsOneWidget);
    expect(find.byKey(inReport), findsOneWidget);
    expect(find.byKey(directoryOnly), findsNothing);
    // 模式 A 的提示文案要说明「只列该楼有排课记录的教室」。
    expect(find.textContaining('只列**该楼有排课记录**的教室'), findsOneWidget);
  });

  testWidgets('报表里的教室名与教室清单对不上 → 给出可操作的提示（不发空码请求）', (tester) async {
    // 教室清单里没有「麦一教1110」（只有 1108/1109）→ 跳到模式 B 后查不到 code。
    await _pumpPage(tester, classrooms: _classrooms.sublist(0, 2));
    await tester.tap(find.byKey(const Key('classroomFreeRow-麦一教1110')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // 标题点名是哪一间，并说清是「清单里没有」而不是「这间教室不存在」。
    expect(find.text('认不出「麦一教1110」是哪一间'), findsOneWidget);
    // ⚠ 光有说明不算「可操作」：必须给一个指认的入口（登记别名表的唯一入口）。
    expect(find.byKey(const Key('classroomFreeRegisterAlias')), findsOneWidget);
    expect(find.byKey(const Key('classroomRoomHeader')), findsNothing);
  });

  // ---------------- 别名登记（2026-10-11 第三轮 · 用户「认错了，我来改」） ----------------
  //
  // 口径：**只有从「认不出」那张卡进来才算登记**。平时点「选择教室」照旧只换不登记 ——
  // 否则用户只是想换一间时，App 会把他顺手选的那间静默记成「原来那间的更正」。
  group('教室别名登记', () {
    /// 走到「认不出」那张卡上（清单里没有 麦一教1110，但报表里有）。
    Future<void> gotoUnrecognized(
      WidgetTester tester,
      _FakeAliasStore store,
    ) async {
      await _pumpPage(
        tester,
        classrooms: _classrooms.sublist(0, 2),
        aliasStore: store,
      );
      await tester.tap(find.byKey(const Key('classroomFreeRow-麦一教1110')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('★ 指认一次 → 写表 + 当场生效（不必用户再点一次）', (tester) async {
      final store = _FakeAliasStore();
      await gotoUnrecognized(tester, store);
      expect(store.table.isEmpty, isTrue, reason: '前提：一开始表是空的');

      await tester.tap(find.byKey(const Key('classroomFreeRegisterAlias')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('classroomFreeRoomOption-1000264')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // ① 表里记住了：课表里的名字 → 选中的那间。
      expect(store.table.resolve('麦一教1110')?.code, '1000264');
      // ② 当场生效：认不出的卡没了，结果区出来了。
      expect(find.byKey(const Key('classroomFreeRegisterAlias')), findsNothing);
      expect(find.byKey(const Key('classroomRoomHeader')), findsOneWidget);
      // ③ 给了回执 + 后悔药。
      expect(find.textContaining('已记住'), findsOneWidget);
      expect(find.text('撤销'), findsOneWidget);
    });

    testWidgets('撤销只恢复本次登记的键，保留后来登记的无关教室', (tester) async {
      final store = _FakeAliasStore();
      await gotoUnrecognized(tester, store);
      await tester.tap(find.byKey(const Key('classroomFreeRegisterAlias')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('classroomFreeRoomOption-1000264')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.table.isEmpty, isFalse);
      await store.remember(
        room: const ClassroomInfo(code: 'independent-room', name: '示例教室202'),
        alias: '另一间教室',
      );

      // ⚠ 不能 `tap(find.text('撤销'))`：视口是 1100×2600，而 SnackBar 排在 y≈2617
      //   —— 命中测试落空（实测警告：offset would not hit test）。所以
      //   **渲染**用存在性断言（上一条用例已覆盖），**行为**直接调它注册的回调。
      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.action?.label, '撤销');
      bar.action!.onPressed();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.table.resolve('麦一教1110'), isNull);
      expect(store.table.resolve('麦一教1108'), isNull);
      expect(store.table.resolve('另一间教室')?.code, 'independent-room');
    });

    testWidgets('★ 平时点「选择教室」只换不登记（表不许被污染）', (tester) async {
      // 这条守的是本次改动最容易搞错的地方：两个入口必须**不同语义**。
      final store = _FakeAliasStore();
      await _pumpPage(tester, aliasStore: store);
      await tester.tap(find.text('按教室查空闲'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('classroomFreePickRoom')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('classroomFreeRoomOption-1000264')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(store.table.isEmpty, isTrue, reason: '「换一间」不该往别名表里写任何东西');
      expect(find.textContaining('已记住'), findsNothing);
    });

    testWidgets('清单还没取到时不给指认按钮（否则等于让用户对着空清单指）', (tester) async {
      await _pumpPage(tester, classrooms: const []);
      await tester.tap(find.byKey(const Key('classroomFreeRow-麦一教1110')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('classroomFreeRegisterAlias')), findsNothing);
      // 但仍要如实说清「是还没取到」，不是「这间不存在」。
      expect(find.textContaining('清单还没取到'), findsOneWidget);
    });

    testWidgets('已登记过的对照：重进页面就认得出（不必再指认一次）', (tester) async {
      final store = _FakeAliasStore();
      // 预置一条「麦一教1110 就是 1000264」。
      await store.remember(
        room: const ClassroomInfo(code: '1000264', name: '麦一教1108'),
        alias: '麦一教1110',
      );
      await _pumpPage(
        tester,
        classrooms: _classrooms.sublist(0, 2),
        aliasStore: store,
      );
      await tester.tap(find.byKey(const Key('classroomFreeRow-麦一教1110')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('classroomFreeRegisterAlias')), findsNothing);
      expect(find.byKey(const Key('classroomRoomHeader')), findsOneWidget);
    });
  });

  testWidgets('整校区报表被服务端回「凭证已失效」页 → 给出「先选楼房」的可执行提示', (tester) async {
    // 实测：不选楼房 = 整校区 1.7 MB 报表，服务端有时直接回那张 alert 页
    // （登录没过期，同一会话查班级/课程课表都正常）→ 文案必须说清楚并给下一步。
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._periodOverrides(),
          myCampusStoreProvider.overrideWith((ref) => _FakeCampusStore(MyCampus.mailu)),
          publicQueryPrefsStoreProvider.overrideWith(
            (ref) => _FakePrefsStore(null),
          ),
          publicQueryTermsProvider.overrideWith((ref) async => _terms),
          publicQueryCampusesProvider.overrideWith((ref) async => _campuses),
          publicQueryBuildingsProvider.overrideWith((ref, c) async => _buildings),
          publicQueryClassroomsProvider.overrideWith((ref, k) async => _classrooms),
          publicQueryReportProvider.overrideWith(
            (ref, request) async =>
                throw StateError('凭证已失效，请重新登录！'),
          ),
        ],
        child: MaterialApp(
        home: ClassroomFreeScreen(now: DateTime(2026, 9, 16)),
      ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('classroomFreeError')), findsOneWidget);
    expect(find.textContaining('先在上面「楼房」里选一栋教学楼再查'), findsOneWidget);
    expect(find.byKey(const Key('classroomFreeRetry')), findsOneWidget);
  });

  Finder periodFinder(int period) => find.byKey(Key('classroomFreePeriod-$period'));

  FilterChip periodChip(WidgetTester tester, int period) =>
      tester.widget<FilterChip>(periodFinder(period));

  /// 某一格星期胶囊的文字色。
  Color? weekdayLabelColor(WidgetTester tester, int day) => tester
      .widget<FilterChip>(find.byKey(Key('classroomFreeWeekday-$day')))
      .labelStyle
      ?.color;

  /// 某一格节次胶囊的文字色。
  Color? periodLabelColor(WidgetTester tester, int period) => tester
      .widget<FilterChip>(find.byKey(Key('classroomFreePeriod-$period')))
      .labelStyle
      ?.color;

  testWidgets('默认星期 = 今天（注入 2026-09-16 = 周三），节次按现在自动选段', (
    tester,
  ) async {
    await _pumpPage(tester);
    final wed = tester.widget<FilterChip>(
      find.byKey(const Key('classroomFreeWeekday-3')),
    );
    final mon = tester.widget<FilterChip>(
      find.byKey(const Key('classroomFreeWeekday-1')),
    );
    expect(wed.selected, isTrue, reason: '用户 2026-09-19：时间自动选到今天');
    expect(mon.selected, isFalse);
    // 注入的 now = 2026-09-16 00:00（还没到第一节课）→ 自动选第 1 段（1-5 节）。
    for (var p = 1; p <= 5; p++) {
      expect(periodChip(tester, p).selected, isTrue, reason: '第 $p 节');
    }
    expect(periodChip(tester, 6).selected, isFalse);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('classroomFreeSummary')))
          .data,
      contains('1-5 节'),
    );
    expect(
      find.byKey(const Key('classroomFreePeriodAutoHint')),
      findsOneWidget,
      reason: '自动选段要有说明，用户才知道为什么是这几节',
    );
  });

  testWidgets('按现在时间自动选段：09:40 → 3-5 节（下节课起到午休前）', (tester) async {
    await _pumpPage(tester, now: DateTime(2026, 9, 16, 9, 40));
    expect(periodChip(tester, 1).selected, isFalse);
    expect(periodChip(tester, 2).selected, isFalse, reason: '第 2 节 09:35 已下课');
    for (var p = 3; p <= 5; p++) {
      expect(periodChip(tester, p).selected, isTrue, reason: '第 $p 节');
    }
    expect(periodChip(tester, 6).selected, isFalse, reason: '14:00 是新的一段');
    expect(
      tester
          .widget<Text>(find.byKey(const Key('classroomFreeSummary')))
          .data,
      contains('3-5 节'),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('classroomFreePeriodAutoHint')))
          .data,
      allOf(
        contains('第 3 节 09:55 开始'),
        contains('下一段从第 6 节（14:00）开始'),
      ),
    );
  });

  testWidgets('手动勾过之后不再被自动覆盖，点「按现在时间」才回到自动', (tester) async {
    await _pumpPage(tester, now: DateTime(2026, 9, 16, 9, 40));
    await tester.tap(find.byKey(const Key('classroomFreePeriod-6')));
    await tester.pump();
    expect(periodChip(tester, 6).selected, isTrue);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('classroomFreeSummary')))
          .data,
      contains('3-6 节'),
      reason: '自动的 3-5 + 手勾的 6 连成一段',
    );
    expect(
      find.byKey(const Key('classroomFreePeriodAutoHint')),
      findsNothing,
      reason: '手选之后不再显示自动选段说明',
    );
    await tester.tap(find.byKey(const Key('classroomFreePeriodAuto')));
    await tester.pump();
    expect(periodChip(tester, 6).selected, isFalse);
    expect(periodChip(tester, 3).selected, isTrue);
    expect(find.byKey(const Key('classroomFreePeriodAutoHint')), findsOneWidget);
  });

  testWidgets('星期与节次都能多选：摘要按选中节次写全', (tester) async {
    await _pumpPage(tester);
    // 自动是 1-5；再勾第 6 节 → 连成 1-6。
    await tester.tap(find.byKey(const Key('classroomFreePeriod-6')));
    await tester.pump();
    expect(periodChip(tester, 6).selected, isTrue);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('classroomFreeSummary')))
          .data,
      contains('1-6 节'),
    );
    // 取消第 1 节 → 只剩 2-6。
    await tester.tap(find.byKey(const Key('classroomFreePeriod-1')));
    await tester.pump();
    expect(
      tester
          .widget<Text>(find.byKey(const Key('classroomFreeSummary')))
          .data,
      contains('2-6 节'),
    );
    // 星期也能多选：把周五也勾上（摘要里的星期列表要跟着变）。
    await tester.tap(find.byKey(const Key('classroomFreeWeekday-5')));
    await tester.pump();
    expect(periodChip(tester, 2).selected, isTrue);
  });

  testWidgets('节次一个都不选 → 给提示而不是算了空结果', (tester) async {
    await _pumpPage(tester);
    for (var p = 1; p <= 5; p++) {
      await tester.tap(find.byKey(Key('classroomFreePeriod-$p')));
      await tester.pump();
    }
    expect(find.text('至少选一个节次'), findsOneWidget);
    expect(find.byKey(const Key('classroomFreeSummary')), findsNothing);
  });

  testWidgets('节次红底由共享画层绘制，未选中时保留描边', (tester) async {
    await _pumpPage(tester);
    final ctx = tester.element(periodFinder(3));
    expect(Theme.of(ctx).canvasColor, Colors.transparent);
    for (final p in [3, 6]) {
      expect(periodChip(tester, p).selectedColor, Colors.transparent);
      expect(periodChip(tester, p).backgroundColor, Colors.transparent);
    }
    expect(periodLabelColor(tester, 3), AppColors.onErrorFill(ctx));
    expect(periodLabelColor(tester, 6), AppColors.textMuted(ctx));
    expect(periodChip(tester, 3).side, BorderSide.none);
    expect(periodChip(tester, 6).side, BorderSide.none);
  });
  testWidgets('星期胶囊选中后也是同一块红实心件（原来只有紫字，深色下像没选中）', (
    tester,
  ) async {
    // 用户 2026-09-20 四轮：「我希望按钮选中后也要显示 c62828，而不是黑色」。
    await _pumpPage(tester); // 注入 2026-09-16（周三）→ 默认只选周三
    final ctx = tester.element(find.byKey(const Key('classroomFreeWeekday-3')));
    final red = AppColors.errorFill(ctx);
    final onRed = AppColors.onErrorFill(ctx);

    final wed = tester.widget<Container>(
      find.byKey(const Key('classroomFreeWeekdayFill-3')),
    );
    final fill = (wed.decoration! as BoxDecoration).color!;
    expect(fill, red);
    expect(fill.a, 1.0, reason: '实心，不是半透明淡底');
    expect(weekdayLabelColor(tester, 3), onRed, reason: '红底白字');

    // 未选中的星期：没有底色容器，文字也不是白的。
    expect(find.byKey(const Key('classroomFreeWeekdayFill-1')), findsNothing);
    expect(weekdayLabelColor(tester, 1), isNot(onRed));
    expect(
      tester
          .widget<FilterChip>(find.byKey(const Key('classroomFreeWeekday-7')))
          .selectedColor,
      Colors.transparent,
      reason: '红底由那张 `_chipFill` 出；胶囊自己透明 + canvasColor 也是红',
    );

    // 点周一 → 它也变红；再点周三 → 红底消失。
    await tester.tap(find.byKey(const Key('classroomFreeWeekday-1')));
    await tester.pump();
    expect(
      find.byKey(const Key('classroomFreeWeekdayFill-1')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('classroomFreeWeekday-3')));
    await tester.pump();
    expect(find.byKey(const Key('classroomFreeWeekdayFill-3')), findsNothing);
  });

  testWidgets('选中的格子不显示对勾，且格子尺寸与选中态无关', (tester) async {
    await _pumpPage(tester);
    // 自动选中的是 1-5 节。
    expect(
      periodChip(tester, 3).showCheckmark,
      isFalse,
      reason: '用户 2026-09-19 三轮：对勾会额外占宽，格子宽度会跳变',
    );
    expect(periodChip(tester, 8).showCheckmark, isFalse);
    expect(
      tester
          .widget<FilterChip>(find.byKey(const Key('classroomFreeWeekday-3')))
          .showCheckmark,
      isFalse,
      reason: '星期格同一个问题（同一张卡、同一种交互）',
    );
    // 尺寸不变式：点一下（选中 → 未选中）前后，格子自身尺寸必须一模一样。
    final before = tester.getSize(find.byKey(const Key('classroomFreePeriod-3')));
    await tester.tap(find.byKey(const Key('classroomFreePeriod-3')));
    await tester.pump();
    expect(tester.getSize(find.byKey(const Key('classroomFreePeriod-3'))), before);
  });

  const shotKey = Key('classroomFreeShot');
  testWidgets('液态分断和连接：细颈、首帧连续，并且独立格子不挪位', (tester) async {
    await _pumpPage(tester, physicalSize: const Size(800, 1300),
        boundaryKey: shotKey);
    await tester.pumpAndSettle();
    final red = AppColors.errorFill(tester.element(periodFinder(3)));
    final rects = [for (var p = 1; p <= 12; p++) tester.getRect(periodFinder(p))];
    final left = rects[1];
    final middle = rects[2];
    final right = rects[3];
    const ratio = 1.5;
    Future<({int left, int right, bool tip})> sample() async {
      final pixels = await _capturePixels(tester, shotKey, ratio: ratio);
      int neck(double x) {
        var height = 0;
        for (var y = (middle.top * ratio).ceil(); y < middle.bottom * ratio; y++) {
          if (_near(pixels.at((x * ratio).floor(), y), red)) height++;
        }
        return height;
      }
      return (
        left: [
          for (var x = left.right + 1; x <= middle.center.dx - 8; x++) neck(x),
        ].reduce((a, b) => a < b ? a : b),
        right: [
          for (var x = middle.center.dx + 8; x <= right.left - 1; x++) neck(x),
        ].reduce((a, b) => a < b ? a : b),
        tip: _near(pixels.at(((left.right + 1) * ratio).floor(),
            (middle.center.dy * ratio).floor()), red),
      );
    }

    final full = await sample();
    expect(full.left, greaterThan(middle.height * ratio - 3));
    expect(full.right, full.left);
    await tester.tap(periodFinder(3));
    await tester.pump();
    expect(await sample(), full);
    expect(periodChip(tester, 3).selected, isFalse);
    expect(periodChip(tester, 2).selected, isTrue);
    expect(periodChip(tester, 4).selected, isTrue);

    var sawNeck = false;
    var sawRecoil = false;
    final frames = <({int left, int right, bool tip})>[];
    for (var frame = 0; frame < 22; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final shape = await sample();
      frames.add(shape);
      sawNeck |= shape.left > 1 && shape.left < full.left / 2;
      sawRecoil |= sawNeck && shape.left == 0 && shape.tip;
    }
    expect(sawNeck, isTrue, reason: '分断前收成细颈：$frames');
    expect(sawRecoil, isTrue, reason: '分断后仍可见回缩的液瓣：$frames');
    final split = await sample();
    expect(split, (left: 0, right: 0, tip: false));

    await tester.tap(periodFinder(3));
    await tester.pump();
    expect(await sample(), split);
    expect(periodChip(tester, 3).selected, isTrue);
    sawNeck = false;
    frames.clear();
    for (var frame = 0; frame < 22; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final shape = await sample();
      frames.add(shape);
      sawNeck |= shape.left > 1 && shape.left < full.left / 2;
      expect([for (var p = 1; p <= 12; p++) tester.getRect(periodFinder(p))], rects);
    }
    expect(sawNeck, isTrue, reason: '连接时先接成细颈：$frames');
    expect(await sample(), full);

    await tester.tap(periodFinder(3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final reversing = await sample();
    expect(reversing.left, inExclusiveRange(0, full.left));
    expect(reversing.right, inExclusiveRange(0, full.right));
    await tester.tap(periodFinder(3));
    await tester.pump();
    expect(await sample(), reversing, reason: '快速反向从当前轮廓继续');
    await tester.pumpAndSettle();
    expect(await sample(), full);
  });

  testWidgets('窄屏换行时只在同一行连接', (tester) async {
    await _pumpPage(tester, physicalSize: const Size(240, 1800),
        myCampus: null, boundaryKey: shotKey);
    await tester.pumpAndSettle();
    final rects = [for (var p = 1; p <= 5; p++) tester.getRect(periodFinder(p))];
    final rowEnd = rects.indexWhere((rect) => rect.top != rects.first.top) - 1;
    expect(rowEnd, greaterThan(0));
    final red = AppColors.errorFill(tester.element(periodFinder(1)));
    final pixels = await _capturePixels(tester, shotKey);
    final end = rects[rowEnd];
    final next = rects[rowEnd + 1];
    final seam = (rects[rowEnd - 1].right + end.left) / 2;
    expect(_near(pixels.at(seam.floor(), end.center.dy.floor()), red), isTrue);
    expect(_near(pixels.at(end.right.floor() + 1, end.center.dy.floor()), red), isFalse);
    expect(_near(pixels.at(next.left.ceil() - 2, next.center.dy.floor()), red), isFalse);
  });

  testWidgets('拖动选择：从第 7 节横拖到第 10 节 → 7-10 连成一段', (tester) async {
    // 用户 2026-09-20 八轮：「我希望支持拖动选择」—— 按下那格是锚点，拖到哪就选到哪，
    // 中间那几节**哪怕原来没选中也一起选上**（连续区间口径）。
    await _pumpPage(tester); // 00:00 → 自动选中 1-5
    await _dragPeriods(tester, from: 7, to: 10);
    for (final p in const [7, 8, 9, 10]) {
      expect(periodChip(tester, p).selected, isTrue, reason: '第 $p 节');
    }
    expect(periodChip(tester, 6).selected, isFalse, reason: '锚点左边不受影响');
    expect(
      periodChip(tester, 5).selected,
      isTrue,
      reason: '原有那一段（1-5）不该被拖动清掉',
    );
    expect(
      find.byKey(const Key('classroomFreePeriodAutoHint')),
      findsNothing,
      reason: '拖动也算「手动动过」，自动选段的提示要收起',
    );
  });

  testWidgets('在已选中的格上起手拖动 = 取消整段（笔刷口径）', (tester) async {
    // 起手格原来选着 → 本次拖动是「取消」：中途那些原来没选中的格子当然还是没选中，
    // 于是整段被拖干净；起手格左边（第 3 节）不受影响。
    await _pumpPage(tester); // 自动选中 1-5
    await _dragPeriods(tester, from: 4, to: 9);
    expect(periodChip(tester, 3).selected, isTrue);
    for (final p in const [4, 5, 6, 7, 8, 9]) {
      expect(periodChip(tester, p).selected, isFalse, reason: '第 $p 节已拖掉');
    }
  });

  testWidgets('拖过头再拖回来 = 原样撤销（每次都从起手快照重算）', (tester) async {
    await _pumpPage(tester); // 自动选中 1-5
    final start = tester.getCenter(
      find.byKey(const Key('classroomFreePeriod-7')),
    );
    final far = tester.getCenter(find.byKey(const Key('classroomFreePeriod-11')));
    final back = tester.getCenter(find.byKey(const Key('classroomFreePeriod-8')));
    final gesture = await tester.startGesture(start);
    await _glide(tester, gesture, start, far);
    expect(periodChip(tester, 11).selected, isTrue);
    await _glide(tester, gesture, far, back);
    expect(periodChip(tester, 11).selected, isFalse, reason: '拖回来就撤销');
    expect(periodChip(tester, 8).selected, isTrue, reason: '停在 8 → 选到 8');
    await gesture.up();
    await tester.pumpAndSettle();
    expect(periodChip(tester, 7).selected, isTrue);
    expect(periodChip(tester, 9).selected, isFalse);
  });

  testWidgets('连续选中段在像素上就是一整块矩形：浅色 / 深色两档都没有异色细线', (tester) async {
    // 用户 2026-09-20 八轮：「被连续选中的按钮视觉上要是一个矩形，但是现有的实现会导致
    // 中间有细线影响效果」。这条测试**直接看像素**：整段内部（跳过白字那些列）从上到下
    // 必须是同一个底色 —— 只要哪一列冒出别的颜色，就是那条细线。
    // 1.5 倍 dpr + 非整宽：把格子边界压在像素中间，最容易逼出接缝。
    for (final (label, theme) in <(String, ThemeData)>[
      ('浅色', appLightTheme),
      ('深色', appDarkTheme),
    ]) {
      await _pumpPage(
        tester,
        theme: theme,
        physicalSize: const Size(1501, 2601),
        dpr: 1.5,
        boundaryKey: shotKey,
      );
      // ⚠ 必须等转场跑完：`toImage` 抓的是 RepaintBoundary 自己的坐标空间（不含路由
      // 转场的位移），而 `tester.getRect` 给的是含位移的全局坐标 —— 转场没结束就对不上，
      // 会扫到别的行的像素（曾因此把白卡片当成「整段不是红的」）。
      await tester.pumpAndSettle();
      final fill = AppColors.errorFill(tester.element(periodFinder(1)));
      final pixels = await _capturePixels(tester, shotKey, ratio: 1.5);
      final cellRects = [
        for (final p in const [1, 2, 3, 4, 5])
          tester.getRect(find.byKey(Key('classroomFreePeriod-$p'))),
      ];
      expect(
        _scanSolidRect(
          pixels,
          cellRects.first.expandToInclude(cellRects.last),
          fill,
          ratio: 1.5,
          glyphRects: cellRects,
        ),
        isEmpty,
        reason: '$label：整段内部必须处处同色（出现别的颜色就是细线）',
      );

      // 星期格（单格选中）同一口径：胶囊不画底之后，深色下也不许把整块红盖成黑按钮。
      final wed = find.byKey(const Key('classroomFreeWeekdayFill-3'));
      expect(wed, findsOneWidget, reason: '$label：默认选周三');
      final wedFill =
          (tester.widget<Container>(wed).decoration! as BoxDecoration).color!;
      final wedRect = tester.getRect(wed);
      expect(
        _scanSolidRect(
          pixels,
          wedRect,
          wedFill,
          ratio: 1.5,
          glyphRects: [wedRect],
        ),
        isEmpty,
        reason: '$label：星期格那块红必须是实心同色',
      );
    }
  });

  testWidgets('设置页的「默认教学楼」预填（当前校区里有这栋楼才选）', (tester) async {
    await _pumpPage(
      tester,
      defaultBuilding: const PublicQueryBuilding(
        campusCode: '3',
        campusName: '麦庐园校区',
        buildingCode: '35',
        buildingName: '白云楼',
      ),
    );
    expect(find.text('白云楼'), findsOneWidget);
    expect(find.text('不限（整个校区）'), findsNothing);
  });

  testWidgets('默认教学楼属于另一校区，即使楼房码相同也不预选', (tester) async {
    await _pumpPage(
      tester,
      defaultBuilding: const PublicQueryBuilding(
        campusCode: '1',
        campusName: '蛟桥园校区',
        buildingCode: '35',
        buildingName: '另一校区的楼',
      ),
    );
    expect(find.text('白云楼'), findsNothing);
    expect(find.text('不限（整个校区）'), findsOneWidget);
  });
}
