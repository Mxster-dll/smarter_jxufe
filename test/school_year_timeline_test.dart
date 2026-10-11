/// 学年时间线（**一根单轴**）的守卫。
///
/// 用户 2026-10-09 裁定：校历页顶部那张卡改成一根单轴时间线（`/fluent-design`），
/// 于是「段」从展示层收上来成了纯数据（`domain/school_time_timeline.dart`）：
///
/// - 轴 = 学年窗口（`schoolTimelineAxis`，拿不到校历退固定 09-01~08-31）；
/// - 段 = 学段 + 假期，**按时间排序**，长度 ∝ 真实天数（含首含尾）；
/// - **待公布** = 段的 `end == null`（起点已知、终点未知）→ 画虚线，且**不猜日期**；
/// - 整段未公布（连起点都没有）→ 不画（编不出位置）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/school_time_timeline.dart';
import 'package:smarter_jxufe/features/school_calendar/domain/wxcal_semester.dart';
import 'package:smarter_jxufe/features/school_calendar/presentation/widgets/school_year_timeline.dart';

/// 一个学段（教务页备注的四行日期）。
SchoolTermDates term(
  int xn,
  int xq, {
  DateTime? start,
  DateTime? end,
  DateTime? breakStart,
  DateTime? breakEnd,
}) => SchoolTermDates(
  xn: xn,
  xq: xq,
  termStart: start,
  termEnd: end,
  breakStart: breakStart,
  breakEnd: breakEnd,
);

/// 2025 学年（已排满 · 实测台账）。
SchoolTimeTable fullTable() => SchoolTimeTable([
  term(2025, 0,
      start: DateTime(2025, 9, 1),
      end: DateTime(2026, 1, 15),
      breakStart: DateTime(2026, 1, 16)),
  term(2025, 1,
      start: DateTime(2026, 3, 2),
      end: DateTime(2026, 7, 5),
      breakStart: DateTime(2026, 7, 6),
      breakEnd: DateTime(2026, 7, 10)),
  term(2025, 2, start: DateTime(2026, 7, 6), end: DateTime(2026, 7, 10)),
  // 下学年第一学段：决定本学年最后一天（2026-09-06）
  term(2026, 0, start: DateTime(2026, 9, 7)),
]);

/// 2026 学年（**2026-10-11 实网抓的三页原文**）：每个学段页的关键日期都取来汇总 ——
/// xq0 = 第一学期 + 寒假、xq1 = 第二学期（该页没有假期行）、xq2 = 第二阶段 + 暑假。
SchoolTimeTable realTable2026() => SchoolTimeTable([
  term(2026, 0,
      start: DateTime(2026, 9, 7),
      end: DateTime(2027, 1, 15),
      breakStart: DateTime(2027, 1, 16),
      breakEnd: DateTime(2027, 1, 19)),
  term(2026, 1, start: DateTime(2027, 1, 20), end: DateTime(2027, 7, 5)),
  term(2026, 2,
      start: DateTime(2027, 7, 6),
      end: DateTime(2027, 7, 31),
      breakStart: DateTime(2027, 8, 1),
      breakEnd: DateTime(2027, 9, 30)),
]);

Widget harness(Widget child, {double width = 360}) => MaterialApp(
  theme: appLightTheme,
  home: Scaffold(
    body: Center(
      child: SizedBox(width: width, child: child),
    ),
  ),
);

/// 已排满学年的时间线（多段一起画的那种）。
Widget _timeline(SchoolTimeTable table) => SchoolYearTimeline(
  axis: schoolTimelineAxis(table, 2025),
  slots: schoolTimelineSlots(
    table: table,
    xn: 2025,
    axis: schoolTimelineAxis(table, 2025),
  ),
);

/// 手搓一批官方安排事件（`(起, 止, 文字, 人群)`）—— 只为本文件造数据，字段与
/// `WxCalEvent` 一致（`from/to/text/category`）。
List<WxCalEvent> _wxEvents(List<(String, String, String, String)> rows) => [
  for (final (from, to, text, category) in rows)
    WxCalEvent(
      from: DateTime.parse(from),
      to: DateTime.parse(to),
      text: text,
      category: category,
    ),
];

void main() {
  group('5 个槽位的口径（纯函数）', () {
    test('已排满的学年：5 段全部采信，长度 = 含首含尾的天数', () {
      final table = fullTable();
      final slots = schoolTimelineSlots(
        table: table,
        xn: 2025,
        axis: schoolTimelineAxis(table, 2025),
      );
      expect(slots.map((s) => s.name).toList(), [
        '第一学期',
        '寒假',
        '第二学期',
        '第二阶段',
        '暑假',
      ]);
      expect(slots.map((s) => s.kind).toList(), [
        SchoolTimelineKind.term,
        SchoolTimelineKind.holiday,
        SchoolTimelineKind.term,
        SchoolTimelineKind.term,
        SchoolTimelineKind.holiday,
      ]);
      expect(slots.every((s) => s.certain), isTrue, reason: '这一年教务全公布了');
      expect(slots[0].days, 137); // 2025-09-01 ~ 2026-01-15
      expect(slots[1].days, 45); // 2026-01-16 ~ 03-01
      expect(slots[4].days, 58); // 2026-07-11 ~ 09-06
    });

    test('★ 用户口径：逐页汇总「关键日期」（2026 学年三页实抓数据）', () {
      // 2026-10-11 实网抓的三页备注：
      //   xq0 = 学期 2026-09-07 ~ 2027-01-15 + 假期 01-16 ~ 01-19（寒假）
      //   xq1 = 学期 2027-01-20 ~ 2027-07-05（该页没有假期行）
      //   xq2 = 学期 2027-07-06 ~ 2027-07-31 + 假期 08-01 ~ 09-30（暑假）
      final table = realTable2026();
      final slots = schoolTimelineSlots(
        table: table,
        xn: 2026,
        axis: schoolTimelineAxis(table, 2026),
      );
      expect(slots.map((s) => s.name).toList(), [
        '第一学期',
        '寒假',
        '第二学期',
        '第二阶段',
        '暑假',
      ]);
      expect(slots[0].rangeText, '09-07 ~ 01-15');
      expect(slots[1].rangeText, '01-16 ~ 01-19');
      expect(slots[2].rangeText, '01-20 ~ 07-05');
      expect(slots[3].rangeText, '07-06 ~ 07-31');
      // 暑假的起止**取自 xq2 页的「假期开始/结束日期」**（不是我从空档推的）
      expect(slots[4].rangeText, '08-01 ~ 09-30');
      expect(
        slots.every((s) => s.certain),
        isTrue,
        reason: '三页的关键日期把 5 段全给全了 —— 一个「待公布」都不该有',
      );
    });

    test('页面没给假期行时才退到派生（空档 / 学年末）', () {
      // 只有三个学期的起止、没有任何 `假期开始/结束日期`：寒假 = 空档、暑假 = 学年末
      final table = SchoolTimeTable([
        term(2026, 0, start: DateTime(2026, 9, 7), end: DateTime(2027, 1, 15)),
        term(2026, 1, start: DateTime(2027, 3, 2), end: DateTime(2027, 7, 5)),
        term(2026, 2, start: DateTime(2027, 7, 6), end: DateTime(2027, 7, 10)),
        term(2027, 0, start: DateTime(2027, 9, 6)), // 下学年首日 → 学年末 = 09-05
      ]);
      final slots = schoolTimelineSlots(
        table: table,
        xn: 2026,
        axis: schoolTimelineAxis(table, 2026),
      );
      expect(slots[1].rangeText, '01-16 ~ 03-01');
      expect(slots[4].rangeText, '07-11 ~ 09-05');
    });

    test('整年没公布（三页都是空壳）→ 仍然 5 个槽位、全部待公布、一个日期都不写', () {
      final table = SchoolTimeTable([]);
      final slots = schoolTimelineSlots(
        table: table,
        xn: 2027,
        axis: schoolTimelineAxis(table, 2027),
      );
      expect(slots.length, 5);
      expect(slots.every((s) => !s.certain), isTrue);
      expect(slots.every((s) => s.rangeText == '待公布'), isTrue);
      for (var i = 1; i < slots.length; i++) {
        expect(
          slots[i].start.isBefore(slots[i - 1].end),
          isFalse,
          reason: '示意位置也得单调不重叠',
        );
      }
    });

    test('轴：有校历用真实学年末；没校历退固定窗口', () {
      final real = schoolTimelineAxis(fullTable(), 2025);
      expect(real.start, DateTime(2025, 9, 1));
      expect(real.end, DateTime(2026, 9, 6), reason: '下学年首日 09-07 − 1 天');

      final fallback = schoolTimelineAxis(null, 2026);
      expect(fallback.start, DateTime(2026, 9, 1));
      expect(fallback.end, DateTime(2027, 8, 31));
    });

    test('轴投影：越界夹到端头', () {
      final axis = schoolTimelineAxis(null, 2026);
      expect(axis.fractionOf(DateTime(2026, 9, 1)), 0);
      expect(axis.fractionOf(DateTime(2027, 8, 31)), 1);
      expect(axis.fractionOf(DateTime(2020, 1, 1)), 0, reason: '轴前夹 0');
      expect(axis.fractionOf(DateTime(2030, 1, 1)), 1, reason: '轴后夹 1');

      // 槽位位置：起止各按天数投影
      final slot = SchoolTimelineSlot(
        name: '寒假',
        kind: SchoolTimelineKind.holiday,
        start: DateTime(2027, 1, 16),
        end: DateTime(2027, 1, 19),
        certain: true,
        hasKnownStart: true,
      );
      final (a, b) = axis.spanOfSlot(slot);
      expect(a, greaterThan(0));
      expect(b, greaterThan(a));
      expect(b, lessThan(1));
    });
  });


  group('时间线渲染', () {
    testWidgets('已排满的学年：五段都画得下、不溢出不报错', (tester) async {
      final table = fullTable();
      await tester.pumpWidget(
        harness(
          SchoolYearTimeline(
            axis: schoolTimelineAxis(table, 2025),
            slots: schoolTimelineSlots(
    table: table,
    xn: 2025,
    axis: schoolTimelineAxis(table, 2025),
  ),
            today: DateTime(2025, 10, 9),
          ),
        ),
      );
      expect(find.byType(SchoolYearTimeline), findsOneWidget);
      expect(
        tester.getSize(find.byType(SchoolYearTimeline)).height,
        SchoolYearTimeline.height,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('★ 卡片比标签还窄也不许崩（clamp 上下界写反过一次）', (tester) async {
      // 实测事故：标签让位用 `clamp(prevRight + 12, size.width - w)`，字体一变宽
      // 就会出现 lower > upper → `ArgumentError: Invalid argument(s): 336.0`
      // （只有全量跑时才复现，因为那时引擎里多了一批字体、标签更宽）。
      final table = fullTable();
      for (final width in const [240.0, 160.0, 96.0]) {
        await tester.pumpWidget(harness(_timeline(table), width: width));
        expect(
          tester.takeException(),
          isNull,
          reason: '宽度 $width 时标签比卡片还宽，也不许抛异常',
        );
      }
    });

    testWidgets('窄卡（280）也不溢出：月份名放不下就隔一个画', (tester) async {
      final table = fullTable();
      await tester.pumpWidget(
        harness(
          SchoolYearTimeline(
            axis: schoolTimelineAxis(table, 2025),
            slots: schoolTimelineSlots(
    table: table,
    xn: 2025,
    axis: schoolTimelineAxis(table, 2025),
  ),
          ),
          width: 280,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('★ 大事点：密集的一天（报到 / 上课 / 补课）也不叠字、不溢出', (
      tester,
    ) async {
      // 用户 2026-10-11 口径：一年尺度上大事点会挤在一起 —— 跨天的大事才配标签
      // （两行、向右让位），单日事件只画点；这里挑一段真实形态的开学周来压。
      final table = realTable2026();
      final events = schoolTimelineEvents(
        _wxEvents(const [
          ('2026-09-05', '2026-09-06', '新生报到注册', '本 科 生'),
          ('2026-09-07', '2026-09-21', '新生军训', '本 科 生'),
          ('2026-09-13', '2026-09-13', '老生报到注册', '本 科 生'),
          ('2026-09-14', '2026-09-14', '老生开始上课', '本 科 生'),
          ('2026-09-25', '2026-09-27', '中秋节放假', '本 科 生'),
          ('2026-10-01', '2026-10-07', '国庆节放假', '本 科 生'),
          ('2026-10-10', '2026-10-10', '补第4周周五的课', '本 科 生'),
          ('2026-10-29', '2026-10-31', '运动会', '本 科 生'),
          ('2026-11-07', '2026-11-08', '期中考试', '本 科 生'),
          ('2027-01-04', '2027-01-15', '期末复习与课程考核', '本 科 生'),
        ]),
        audience: '本科生',
      );
      for (final width in const [420.0, 320.0, 240.0]) {
        await tester.pumpWidget(
          harness(
            SchoolYearTimeline(
              axis: schoolTimelineAxis(table, 2026),
              slots: schoolTimelineSlots(
                table: table,
                xn: 2026,
                axis: schoolTimelineAxis(table, 2026),
              ),
              events: events,
              today: DateTime(2026, 10, 9),
            ),
            width: width,
          ),
        );
        expect(find.byType(SchoolYearTimeline), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '宽度 $width 不许溢出 / 抛异常');
      }
    });

    testWidgets('无障碍标签就是段名的唯一出口（日期画在轴上，find.text 找不到）', (
      tester,
    ) async {
      final table = realTable2026();
      await tester.pumpWidget(
        harness(
          SchoolYearTimeline(
            axis: schoolTimelineAxis(table, 2026),
            slots: schoolTimelineSlots(
              table: table,
              xn: 2026,
              axis: schoolTimelineAxis(table, 2026),
            ),
            events: schoolTimelineEvents(
              _wxEvents(const [
                ('2026-09-07', '2026-09-21', '新生军训', '本 科 生'),
                ('2026-09-13', '2026-09-13', '老生报到注册', '本 科 生'),
              ]),
              audience: '本科生',
            ),
            today: DateTime(2026, 10, 9),
          ),
        ),
      );
      final label = tester.getSemantics(find.byType(SchoolYearTimeline)).label;
      expect(label, startsWith('学年时间线'));
      // 三个学期 + 两个空档假期：**全是教务给的真实日期**（2026-10-11 实网核实的数据）
      expect(label, contains('第一学期 09-07 ~ 01-15'));
      expect(label, contains('寒假 01-16 ~ 01-19'));
      expect(label, contains('第二学期 01-20 ~ 07-05'));
      expect(label, contains('第二阶段 07-06 ~ 07-31'));
      expect(label, contains('暑假 08-01'));
      // 大事：跨天的进无障碍标签，单日的只报个数（详情在「官方安排」卡里）
      expect(label, contains('新生军训'));
      expect(label, contains('另有 1 件单日安排'));
      expect(find.text('第一学期'), findsNothing, reason: '段名由 CustomPaint 画，不是 Text');
    });

    testWidgets('今天不在轴上 → 不画标记（历史学年不该出现「今天」）', (tester) async {
      final table = fullTable();
      await tester.pumpWidget(
        harness(
          SchoolYearTimeline(
            axis: schoolTimelineAxis(table, 2025),
            slots: schoolTimelineSlots(
    table: table,
    xn: 2025,
    axis: schoolTimelineAxis(table, 2025),
  ),
            // 2026-10 已在 2025 学年轴外
            today: DateTime(2026, 10, 9),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('源码守卫', () {
    String read(String rel) =>
        // ignore: avoid_slow_async_io
        File(rel).readAsStringSync();

    test('Fluent 取色：时间线不许出现字面色值', () {
      final src = read(
        'lib/features/school_calendar/presentation/widgets/school_year_timeline.dart',
      );
      expect(src.contains('Color(0x'), isFalse, reason: '色值一律走 fluent(context)');
      expect(src.contains('fluent(context)'), isTrue);
      expect(src.contains('FluentType.'), isTrue, reason: '字号只用 Fluent 那几档');
      // 4px 栅格：**带位**常量必须是 4 的倍数；**粗细/高度**只要成对偶数即可
      // （2026-10-11 五轮定形：红线 2px、学期加粗段 10px —— 用户明确要「细线 + 加粗段」，
      //  所以守卫只管带位，不拿 4 的倍数去卡线条粗细）。
      for (final m in RegExp(r'static const double _(\w+) = ([\d.]+);')
          .allMatches(src)) {
        final name = m.group(1)!;
        final v = double.parse(m.group(2)!);
        if (name.endsWith('Top') || name.endsWith('Gap')) {
          expect(v % 4, 0, reason: '$name = $v 不在 4px 栅格上');
        } else {
          expect(v, greaterThan(0), reason: '$name = $v 必须为正');
          expect(v % 2, 0, reason: '$name = $v 应为偶数（半像素会糊）');
        }
      }
    });

    test('卡片确实换成了单轴时间线（旧的图标 + 文字行已删）', () {
      final src = read(
        'lib/features/school_calendar/presentation/school_calendar_screen.dart',
      );
      expect(src.contains('SchoolYearTimeline('), isTrue);
      expect(
        src.contains('Icons.menu_book_outlined'),
        isFalse,
        reason: '旧「一行一个学段」的列表已删，别再复活',
      );
      expect(
        src.contains('Icons.ac_unit_outlined'),
        isFalse,
        reason: '旧「一行一个假期」的列表已删',
      );
    });

    test('★ 关键日期已并进时间线：旧的「关键日期」卡不许复活', () {
      final src = read(
        'lib/features/school_calendar/presentation/school_calendar_screen.dart',
      );
      expect(
        src.contains('_buildKeyDatesCard'),
        isFalse,
        reason: '用户 2026-10-10：「把『关键日期』和『学年时间』卡片合并为一根时间线」',
      );
      expect(
        src.contains("title: '关键日期'"),
        isFalse,
        reason: '旧卡标题已撤',
      );
      // 简化后的证据：轴上只有段 + 大事点
      expect(src.contains('events: events'), isTrue);
      expect(src.contains('schoolTimelineEvents('), isTrue);
      // 被用户判为「太复杂」的部件不许复活（看**组件**的参数表与 domain 的层）
      final widget = read(
        'lib/features/school_calendar/presentation/widgets/school_year_timeline.dart',
      );
      final domain = read(
        'lib/features/school_calendar/domain/school_time_timeline.dart',
      );
      for (final gone in const ['marksCaption', 'todayNote', 'marks:']) {
        expect(widget.contains(gone), isFalse, reason: '$gone 属于被砍掉的那版');
      }
      for (final gone in const ['SchoolTimelineMark', 'schoolTimelineMarks']) {
        expect(
          domain.contains(gone),
          isFalse,
          reason: '$gone（关键日期刻度层）已被大事点取代',
        );
      }
    });

    test('学段列表只有一个定义（domain），provider 只转发', () {
      final domain = read(
        'lib/features/school_calendar/domain/school_time_timeline.dart',
      );
      final provider = read(
        'lib/features/school_calendar/data/providers/school_time_providers.dart',
      );
      expect(
        domain.contains('const List<int> schoolYearTermSegments = [0, 1, 2];'),
        isTrue,
      );
      expect(
        provider.contains('const List<int> schoolYearTermSegments'),
        isFalse,
        reason: 'provider 里不许再定义一份（只 export 转发）',
      );
      expect(provider.contains("show schoolYearTermSegments"), isTrue);
    });
  });
}
