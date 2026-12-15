import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:smarter_jxufe/features/platform_guid/data/platform_guid_store.dart';
import 'package:smarter_jxufe/features/platform_guid/data/providers/guid_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/calendar_prefs.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/calendar_prefs_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/school_calendar_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/school_time_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/providers/wxcal_providers.dart';
import 'package:smarter_jxufe/features/school_calendar/data/wxcal_repository.dart';
import 'package:smarter_jxufe/features/school_calendar/data/anti_corruption/school_calendar_html_parser.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/calendar_day_mark.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_calendar.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_source.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/school_calendar_screen.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/widgets/calendar_month_card.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/widgets/school_year_timeline.dart';
import 'package:smarter_jxufe/shared/widgets/academic_year_picker.dart';

/// 校历页「假/班」角标的**真实渲染**测试。
///
/// 用抓取自教务的 2026-2027 第一学期真实 HTML（`test/fixtures/_cal_261_xq0.html`）
/// 与真实小程序官方安排快照渲染整页，断言：
/// 1. 三种角标风格都不产生布局异常（溢出在 widget 测试里会直接失败）；
/// 2. 角标数量与逐日核对结果一致（等价于网页原型的 DOM 核对）。
void main() {
  final calendar = SchoolCalendarHtmlParser().parse(
    File('test/fixtures/_cal_261_xq0.html').readAsStringSync(),
    xn: 2026,
    xq: 0,
  );

  /// 真实抓取的教务校历页 → 领域对象（学年时间卡的输入）。
  SchoolCalendar realCal(String path, int xn, int xq) =>
      SchoolCalendarHtmlParser().parse(
        File(path).readAsStringSync(),
        xn: xn,
        xq: xq,
      );

  /// 261 学期的官方安排（内置快照里的最后一条）。
  final terms = <WxSemesterArrangement>[
    for (final t in wxcalOfflineToDomain())
      if (t.term == '252' || t.term == '261') t,
  ];

  /// 2026 级本科生视角（与网页原型核对时一致）。
  const viewer = CalendarViewer(enrollYear: 2026, trainLevel: '本科');

  Widget app({
    CalendarViewer who = viewer,
    CalendarDisplayPrefs? prefs,
    Future<SchoolCalendar> Function()? calendarLoader,
    Future<WxArrangementSnapshot> Function()? arrangementsLoader,
    String? guid,
  }) =>
      ProviderScope(
        overrides: [
          schoolCalendarProvider((
            xn: 2026,
            xq: 0,
          )).overrideWith((ref) => calendarLoader?.call() ?? Future.value(calendar)),
          // 学年时间卡（§36）：用真实抓取的教务页拼时间表，别走真网络。
          // 2026 学年三页现在都有（xq1/xq2 = 2027-01-20~07-05 / 07-06~07-31，2026-10-11 实抓）。
          schoolTimeTableProvider(2026).overrideWith(
            (ref) async => SchoolTimeTable.fromCalendars([
              realCal('test/fixtures/_cal_xq0.html', 2025, 0),
              realCal('test/fixtures/_cal_xq1.html', 2025, 1),
              realCal('test/fixtures/_cal_xq2.html', 2025, 2),
              realCal('test/fixtures/_cal_261_xq0.html', 2026, 0),
              realCal('test/fixtures/_cal_261_xq1.html', 2026, 1),
              realCal('test/fixtures/_cal_261_xq2.html', 2026, 2),
            ]),
          ),
          wxArrangementsProvider.overrideWith(
            (ref) async => arrangementsLoader?.call() ??
                WxArrangementSnapshot(terms, WxArrangementSourceReason.guidMissing),
          ),
          platformGuidProvider.overrideWith((ref) async => guid),
          calendarViewerProvider.overrideWith((ref) async => who),
          // initial 给定的 store 不读也不写 Hive，测试无需初始化存储。
          calendarPrefsStoreProvider.overrideWith(
            (ref) => CalendarPrefsStore(initial: prefs),
          ),
        ],
        child: const MaterialApp(home: SchoolCalendarScreen()),
      );

  Future<void> pumpTall(WidgetTester tester, Widget widget) async {
    // 拉高视口：让整页（时间线 + 日历卡 + 官方安排 + 图例）全部构建。
    tester.view.physicalSize = const Size(1100, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();
  }

  for (final live in [false, true]) {
    testWidgets('官方安排只在取得数据后标明实际来源（isLive=$live）', (tester) async {
      final pending = Completer<WxArrangementSnapshot>();
      tester.view.physicalSize = const Size(1100, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(
        arrangementsLoader: () => pending.future,
        guid: '00000000-0000-4000-8000-000000000001',
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('官方安排'), findsOneWidget);
      expect(find.text('加载学期安排…'), findsOneWidget);
      expect(find.text('内置'), findsNothing);
      expect(find.text('实时'), findsNothing);
      expect(find.byTooltip('数据源设置'), findsOneWidget);

      final reason = live ? WxArrangementSourceReason.live : WxArrangementSourceReason.liveFailed;
      pending.complete(WxArrangementSnapshot(terms, reason));
      await tester.pumpAndSettle();
      expect(find.text(live ? '实时' : '内置'), findsOneWidget);
      expect(find.text(live ? '内置' : '实时'), findsNothing);
      await tester.tap(find.byTooltip('数据源设置'));
      await tester.pumpAndSettle();
      expect(find.text(wxCalendarSourceGuide.description), findsOneWidget);
      expect(find.text(reason.message), findsOneWidget);
    });
  }

  testWidgets('校历数据源拒绝无效平台 GUID，且保留现有配置', (tester) async {
    const guid = '00000000-0000-4000-8000-000000000001';
    final dir = Directory.systemTemp.createTempSync('calendar-guid-test-');
    addTearDown(() async {
      await Hive.close();
      dir.deleteSync(recursive: true);
    });
    final box = (await tester.runAsync(() async {
      Hive.init(dir.path);
      final box = await openPlatformGuidBox();
      await writePlatformGuid(box, guid);
      return box;
    }))!;

    await pumpTall(tester, app());
    await tester.tap(find.byTooltip('数据源设置'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not-a-guid');
    await tester.runAsync(() async {
      await tester.tap(find.text('保存'));
    });
    await tester.pumpAndSettle();

    expect(find.text('无法识别有效的平台 GUID'), findsOneWidget);
    expect(find.text('校历数据源'), findsOneWidget);
    expect(find.text('已保存平台标识，正在刷新校历'), findsNothing);
    expect(readPlatformGuid(box), guid);
  });

  int count(String text) => find.text(text).evaluate().length;

  /// 只在**日历卡内部**数某个角标（图例在卡外，别混进来）。
  int cardCount(String text) => find
      .descendant(of: find.byType(CalendarMonthCard), matching: find.text(text))
      .evaluate()
      .length;

  /// 翻到下一个月（点卡片头部右侧箭头）；已是最后一个月返回 false。
  Future<bool> nextMonth(WidgetTester tester) async {
    final before = tester
        .widget<CalendarMonthCard>(find.byType(CalendarMonthCard))
        .index;
    if (before >=
        tester
                .widget<CalendarMonthCard>(find.byType(CalendarMonthCard))
                .months
                .length -
            1) {
      return false;
    }
    await tester.tap(find.byTooltip('下一个月'));
    await tester.pumpAndSettle();
    return true;
  }

  /// 翻到第一个月（2026-09）。
  Future<void> goToFirstMonth(WidgetTester tester) async {
    while (tester
            .widget<CalendarMonthCard>(find.byType(CalendarMonthCard))
            .index >
        0) {
      await tester.tap(find.byTooltip('上一个月'));
      await tester.pumpAndSettle();
    }
  }

  Future<void> goToMonth(WidgetTester tester, int year, int month) async {
    final card = tester.widget<CalendarMonthCard>(find.byType(CalendarMonthCard));
    final target = card.months.indexWhere(
      (item) => item.year == year && item.month == month,
    );
    expect(target, greaterThanOrEqualTo(0), reason: 'fixture 包含 $year-$month');
    while (tester
            .widget<CalendarMonthCard>(find.byType(CalendarMonthCard))
            .index <
        target) {
      await tester.tap(find.byTooltip('下一个月'));
      await tester.pumpAndSettle();
    }
    while (tester
            .widget<CalendarMonthCard>(find.byType(CalendarMonthCard))
            .index >
        target) {
      await tester.tap(find.byTooltip('上一个月'));
      await tester.pumpAndSettle();
    }
  }

  /// 从第一个月翻到最后，累加某个角标在**所有月份**里的数量（每次都先回到第一张）。
  ///
  /// 2026-10-11 起日历是「一张卡可切换」（用户：「换成只有一张可以切换的，而不是显示
  /// 每一个月各一张卡片」），所以原先「五张卡同时可见」的统计要改成逐月翻页累加。
  Future<int> walkBadges(WidgetTester tester, String badge) async {
    await goToFirstMonth(tester);
    var total = cardCount(badge);
    while (await nextMonth(tester)) {
      total += cardCount(badge);
    }
    return total;
  }

  testWidgets('初次取校历期间学年和学段选择器先显示', (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final pending = Completer<SchoolCalendar>();

    await tester.pumpWidget(
      app(calendarLoader: () => pending.future),
    );
    await tester.pump();

    expect(find.byType(AcademicYearPicker), findsOneWidget);
    for (final label in ['一学期', '二学期', '二阶段']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    expect(find.text('校历'), findsOneWidget);
    pending.complete(calendar);
  });

  testWidgets('同学期下拉刷新期间继续显示已加载日历', (tester) async {
    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final pendingRefresh = Completer<SchoolCalendar>();
    var calls = 0;

    await pumpTall(
      tester,
      app(
        calendarLoader: () => ++calls == 1
            ? Future.value(calendar)
            : pendingRefresh.future,
      ),
    );
    String visibleMonth() {
      final month = tester
          .widget<CalendarMonthCard>(find.byType(CalendarMonthCard))
          .months[tester
              .widget<CalendarMonthCard>(find.byType(CalendarMonthCard))
              .index];
      return '${month.year}年${month.month}月';
    }

    final monthLabel = visibleMonth();
    expect(find.text(monthLabel), findsOneWidget);

    unawaited(tester
        .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
        .show());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(calls, 2);
    expect(find.text(monthLabel), findsOneWidget);
    expect(find.text('正在更新…'), findsOneWidget);

    pendingRefresh.complete(calendar);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(monthLabel), findsOneWidget);
  });

  testWidgets('顶部 = 通用学年选择器；卡片顺序 = 时间线 → 日历视图 → 官方安排', (tester) async {
    // 用户 2026-10-11：「校历页顶部使用我们的通用学年选择器」+「把校历页的日历视图放到
    // 时间线下方，把文本的『官方安排』卡片放到日历视图下方」。
    await pumpTall(tester, app());
    await goToMonth(tester, 2026, 10);

    expect(
      find.byType(AcademicYearPicker),
      findsOneWidget,
      reason: '顶部必须是共享件 AcademicYearPicker，不是手拼的「◀ 学年 ▶」',
    );
    expect(find.byTooltip('上一学年'), findsNothing);
    expect(find.byTooltip('下一学年'), findsNothing);

    // 顺序按 y 坐标比（ListView 里三张卡都在同一个滚动视图内）
    final timelineY = tester.getTopLeft(find.byType(SchoolYearTimeline)).dy;
    // 日历卡默认落在「今天」那个月（2026-10）
    final monthY = tester.getTopLeft(find.text('2026年10月')).dy;
    final officialY = tester.getTopLeft(find.text('官方安排')).dy;
    expect(timelineY, lessThan(monthY), reason: '时间线在最上面');
    expect(monthY, lessThan(officialY), reason: '日历视图（月历卡）在官方安排之上');
    // ⚠ 2026-10-11 起**只有一张**月历卡（用户要求可切换，不再一月一张）
    expect(find.byType(CalendarMonthCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('★ 日历 = 一张卡 + ‹ › 切换 + 「今天」回到当月', (tester) async {
    await pumpTall(tester, app());

    CalendarMonthCard card() =>
        tester.widget<CalendarMonthCard>(find.byType(CalendarMonthCard));

    final today = DateTime.now();
    final expectedIndex = card().months.indexWhere(
      (month) => month.year == today.year && month.month == today.month,
    );
    final resolvedIndex = expectedIndex < 0 ? 0 : expectedIndex;
    final expectedMonth = card().months[resolvedIndex];
    expect(card().index, resolvedIndex, reason: '默认当前月未收录时退回首月');
    expect(
      find.text('${expectedMonth.year}年${expectedMonth.month}月'),
      findsOneWidget,
    );
    await goToMonth(tester, 2026, 10);
    expect(find.text('2026年10月'), findsOneWidget);
    // 翻页只换这一张卡的内容，不新增卡
    await tester.tap(find.byTooltip('下一个月'));
    await tester.pumpAndSettle();
    expect(find.text('2026年11月'), findsOneWidget);
    expect(find.byType(CalendarMonthCard), findsOneWidget);
    // 离开当前默认月份后，「今天」按钮应回到启动时选定的月份。
    await tester.tap(find.byTooltip('上一个月'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('今天'));
    await tester.pumpAndSettle();
    expect(
      find.text('${expectedMonth.year}年${expectedMonth.month}月'),
      findsOneWidget,
    );
    expect(find.text('今天'), findsNothing, reason: '已回到当月就不再显示该按钮');
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实日历的样子：固定 6 行 + 上下月补位 + 教学周列', (tester) async {
    await pumpTall(tester, app());
    await goToMonth(tester, 2026, 10);

    // 2026-10 的 1 号是周四 → 前三格是上个月（9/28、9/29、9/30）的淡色补位
    expect(find.text('2026年10月'), findsOneWidget);
    expect(find.text('28'), findsWidgets, reason: '上月末补位');
    expect(find.text('30'), findsWidgets);
    expect(find.text('31'), findsWidgets, reason: '本月最后一天 + 下月初补位都可能出现');
    expect(find.text('周'), findsOneWidget, reason: '行首周次列的表头');
    expect(tester.takeException(), isNull);
  });

  test('源码守卫：校历页顶部用共享学年选择器（不许再手拼箭头 + 年份文字）', () {
    final src = File(
      'lib/features/school_calendar/presentation/school_calendar_screen.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    expect(src.contains('AcademicYearPicker('), isTrue);
    // 旧的「◀ 学年 ▶」写法：两个 chevron 图标按钮 + 学年文字
    expect(
      src.contains('Icons.chevron_left'),
      isFalse,
      reason: '顶部学年切换已改用共享选择器（用法口径见 AGENTS.md §3 / §33.1）',
    );
    expect(src.contains('Icons.chevron_right'), isFalse);
    // 年份范围不许在页面里再写一份
    expect(src.contains('2018'), isFalse);
    expect(src.contains('2030'), isFalse);
    // 窄屏走紧凑档（断点走共享常量，不许写三位数字面量）
    expect(src.contains('Breakpoints.narrow'), isTrue);
  });

  testWidgets('学年时间线卡：一根轴 = 已公布的段 + 大事点（简化版）', (tester) async {
    await pumpTall(tester, app());

    expect(count('学年时间'), 1);
    // 轴头照旧写学年窗口（今天在教学周里时后面会跟一句「 · 今天第 N 教学周」，
    // 2026-10-11 简化时把周次从「今天」胶囊挪到了这一行 → 用前缀匹配）
    expect(
      find.textContaining('2026-2027学年 · 2026-09-07 起（下学年校历未公布）'),
      findsOneWidget,
    );
    // ⚠ 2026-10-09 起这一张改成**一根单轴时间线**：段名与起止画在轴上（CustomPaint），
    // 不再是 Text 行 → 断言走 Semantics（无障碍标签同源，也是这段文字的唯一出口）。
    expect(find.byType(SchoolYearTimeline), findsOneWidget);
    final label = tester
        .getSemantics(find.byType(SchoolYearTimeline))
        .label;
    expect(label, contains('第一学期 09-07 ~ 01-15'));
    // 五个时间段**全部来自三页的「关键日期」汇总**（用户 2026-10-11 四轮口径）
    expect(label, contains('寒假 01-16 ~ 01-19'));
    expect(label, contains('第二学期 01-20 ~ 07-05'));
    expect(label, contains('第二阶段 07-06 ~ 07-31'));
    expect(label, contains('暑假 08-01 ~ 09-30'));
    // 旧「关键日期」卡已删（它的非日期备注行仍在页尾「备注」卡里）
    expect(count('关键日期'), 0, reason: '旧卡标题已撤');
    // 用户 2026-10-11：「用时间点的方式在上面显示大事」——大事= 小程序官方安排里
    // 跨天的那些（fixture 的 261 学期有军训 / 国庆 / 运动会 / 期中考试…）
    expect(
      label,
      contains('新生军训'),
      reason: '跨天大事进无障碍标签；单日的只报个数',
    );
    expect(label, contains('件单日安排'));
    // ⚠ 2026-10-11 三轮（用户：「学年初此学年的五个阶段时间就都公布了，先把三个学期放好，
    // 然后剩下的时间就是寒暑假」）：2026 学年三页教务都给全了 → 轴上 5 段**全是真实日期**，
    // 寒假 = 第一学期末+1 ~ 第二学期首−1 = 01-16~01-19（4 天是教务自己那两个日期夹出来的）。
    expect(label, contains('第二学期 01-20 ~ 07-05'));
    expect(label, contains('第二阶段 07-06 ~ 07-31'));
    expect(label, contains('寒假 01-16 ~ 01-19'));
    expect(tester.takeException(), isNull);
  });

  test('fixture 覆盖 2026-09 ~ 2027-01 五个月', () {
    expect(calendar.months.map((m) => m.label), [
      '2026-09',
      '2026-10',
      '2026-11',
      '2026-12',
      '2027-01',
    ]);
    // 教务标注确实被解析出来了（否则角标兜底失效）
    // 2026-09-01 是周二 → 该行周一格为空，9/1 落在第 2 格（index 1）。
    final sep = calendar.months.first;
    expect(sep.rows.first.days[1], 1);
    expect(sep.rows.first.kindAt(1), CalendarDayKind.nonday); // 9/1 暑假
  });

  testWidgets('默认风格（数字下方小字）渲染的角标数量正确', (tester) async {
    await pumpTall(tester, app());

    // 日历只有一张卡 → 逐月翻页累加（总数与旧的「五张卡同屏」口径一致）。
    // 图例（卡外）另有 假 / 班 / 运 各 1 个，单独断言。
    expect(await walkBadges(tester, '假'), 33, reason: '暑假6 + 中秋3 + 国庆7 + 元旦1 + 寒假16');
    expect(count('假') - cardCount('假'), 1, reason: '图例里那个「假」');
    expect(await walkBadges(tester, '军'), 15, reason: '新生军训 9/7~9/21（本人 2026 级）');
    expect(await walkBadges(tester, '教'), 3, reason: '新生入学、专业教育 9/22~9/24');
    expect(await walkBadges(tester, '班'), 1, reason: '补第4周周五的课 10/10');
    expect(await walkBadges(tester, '运'), 3, reason: '运动会 10/29~10/31');
    expect(await walkBadges(tester, '考'), 14, reason: '期中考试 2 + 本科生期末考核 12（研究生考核已过滤）');
    expect(tester.takeException(), isNull);
  });

  testWidgets('学籍缺失时不显示军训，也不做人群过滤', (tester) async {
    await pumpTall(tester, app(who: CalendarViewer.unknown));

    expect(await walkBadges(tester, '军'), 0);
    // 不过滤时「考」= 期中考试 2（11/7~8）+ 本科生期末 12（1/4~15）
    // + 研究生独有 5（12/29、12/30、12/31、1/2、1/3；1/1 元旦优先，1/4~8 与本科重叠）
    expect(await walkBadges(tester, '考'), 19);
    expect(tester.takeException(), isNull);
  });

  testWidgets('右上角角标风格同样完整渲染（行高不变）', (tester) async {
    await pumpTall(
      tester,
      app(
        prefs: const CalendarDisplayPrefs(
          badgeStyle: CalendarBadgeStyle.cornerTag,
        ),
      ),
    );

    expect(await walkBadges(tester, '假'), 33);
    expect(await walkBadges(tester, '班'), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('整格淡色底风格同样完整渲染', (tester) async {
    await pumpTall(
      tester,
      app(
        prefs: const CalendarDisplayPrefs(
          badgeStyle: CalendarBadgeStyle.filledCell,
        ),
      ),
    );

    expect(await walkBadges(tester, '假'), 33);
    expect(await walkBadges(tester, '班'), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置：关掉人群过滤后研究生考核周也显示「考」', (tester) async {
    await pumpTall(
      tester,
      app(prefs: const CalendarDisplayPrefs(filterByCategory: false)),
    );

    expect(await walkBadges(tester, '考'), 19); // 口径同上：研究生考核周也显示
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置：勾上「非新生也显示军训」后 2025 级也能看到军训', (tester) async {
    await pumpTall(
      tester,
      app(
        who: const CalendarViewer(enrollYear: 2025, trainLevel: '本科'),
        prefs: const CalendarDisplayPrefs(alwaysShowMilitary: true),
      ),
    );

    expect(await walkBadges(tester, '军'), 15);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击带角标的日期弹出当日安排详情', (tester) async {
    await pumpTall(tester, app());
    await goToMonth(tester, 2026, 9);

    // 2026-09-01 是周二 → 第一个「假」对应暑假（由 252 学期推导）。
    await tester.tap(
      find
          .descendant(
            of: find.byType(CalendarMonthCard),
            matching: find.text('假'),
          )
          .first,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('官方放假'), findsWidgets);
    expect(find.textContaining('暑假'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
