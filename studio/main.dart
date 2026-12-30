import 'dart:js_interop';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'design/app_theme.dart';
import 'design/app_card.dart';
import 'design/app_segmented_control.dart';
import 'features/ims/schedule/data/providers/reschedule_providers.dart';
import 'features/ims/schedule/domain/class_time.dart';
import 'features/ims/schedule/domain/reschedule_engine.dart';
import 'features/ims/schedule/domain/period_time.dart';
import 'features/ims/schedule/presentation/schedule_grid_view.dart';
import 'features/ims/schedule/presentation/schedule_week_picker.dart';
import 'features/ims/schedule/presentation/reschedule_editor_sheet.dart';
import 'features/ims/public_query/domain/free_time.dart';
import 'features/ims/public_query/domain/classroom_free.dart';
import 'features/ims/public_query/presentation/free_time_view.dart';
import 'features/ims/public_query/presentation/classroom_period_liquid.dart';
import 'features/ims/public_query/presentation/classroom_free_view.dart';
import 'features/aa/domain/aa_settlement.dart';
import 'features/aa/domain/aa_models.dart';
import 'features/aa/presentation/aa_expense_sheet.dart';
import 'fixtures.dart';

@JS('tellHost')
external void tellHost(String scene, String text);
@JS('listenHost')
external void listenHost(JSFunction callback);

const scenes = ['schedule', 'publicQuery', 'classroomFree', 'aa'];
const titles = ['我的课表', '多班对照', '空闲教室', 'AA 账本'];
DateTime monday(int w) =>
    DateTime(2026, 8, 31).add(Duration(days: 7 * (w - 1)));

void main() => runApp(const Playground());

class Playground extends StatefulWidget {
  const Playground({super.key});
  @override
  State<Playground> createState() => _PlaygroundState();
}

class _PlaygroundState extends State<Playground> {
  final nav = GlobalKey<NavigatorState>();
  var dark = false;
  var accent = kThemeAccentDefault;
  int scene = 0, week = 8, slide = 0, day = 3;
  Set<int> periods = {3, 4}, compare = {0, 1};
  final store = RescheduleStore();
  var expenses = sampleBills();
  final cells = {for (int i = 1; i <= 12; i++) i: GlobalKey()};
  int anchor = 1;
  Set<int> beforeDrag = {};

  @override
  void initState() {
    super.initState();
    listenHost(((JSString command) => act(command.toDart)).toJS);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      tellHost(scenes[scene], 'ready');
    });
  }

  void act(String action) {
    final dest = scenes.indexOf(action);
    if (dest >= 0 || action == 'reset')
      nav.currentState?.popUntil((r) => r.isFirst);
    setState(() {
      if (dest >= 0) scene = dest;
      if (action == 'reset') {
        store.records.clear();
        expenses = sampleBills();
        week = 8;
        day = 3;
        periods = {3, 4};
        compare = {0, 1};
        slide++;
      }
      if (action == 'dark' || action == 'light') dark = action == 'dark';
      final color = themeAccentFromName(action);
      if (color != null) accent = color;
    });
    if (dest >= 0 || action == 'reset')
      tellHost(scenes[scene], action == 'reset' ? '已还原模拟数据' : '');
  }

  void changeWeek(int next, {bool swipe = false}) {
    if (!mounted || next == week) return;
    setState(() {
      week = next;
      if (!swipe) slide++;
    });
    tellHost(scenes[scene], '第 $week 周 · 课表与查询同步更新');
  }

  Future<void> edit(
    BuildContext context, {
    EffectiveClass? course,
    DayOfWeek? at,
    int? period,
  }) async {
    final source = course == null ? null : rescheduleEditorSource(course);
    final updated = await showRescheduleEditor(
      context,
      term: const RescheduleTerm(),
      store: store,
      entries: courses,
      origin: source?.origin,
      existing: source?.existing,
      initialWeek: week,
      currentWeek: 8,
      asExtra: course == null,
      initialDay: at,
      initialStartPeriod: period,
    );
    if (mounted && updated) {
      setState(() {});
      tellHost('schedule', '已更新 · 调课记录 ${store.records.length} 条');
    }
  }

  List<EffectiveClass> live(int w) => effectiveClasses(
    entries: courses,
    reschedules: store.records,
    week: w,
  ).where((c) => c.isLive).toList();
  ScheduleSlot slot(EffectiveClass c, int w) => ScheduleSlot(
    weekday: c.dayIndex,
    startPeriod: c.classTime.startPeriod,
    endPeriod: c.classTime.endPeriod,
    courseName: c.courseName,
    startWeek: w,
    endWeek: w,
  );
  Widget weekBar(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '上一周',
        icon: const Icon(Icons.chevron_left),
        onPressed: week > 1 ? () => changeWeek(week - 1) : null,
      ),
      TextButton(
        onPressed: () async {
          final chosen = await showScheduleWeekPicker(
            context,
            week: week,
            lastWeek: rescheduleEditorMaxWeek,
            currentWeek: 8,
            mondayOf: monday,
          );
          if (chosen != null) changeWeek(chosen);
        },
        child: Text('第 $week 周 ▾'),
      ),
      IconButton(
        tooltip: '下一周',
        icon: const Icon(Icons.chevron_right),
        onPressed: week < rescheduleEditorMaxWeek
            ? () => changeWeek(week + 1)
            : null,
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    navigatorKey: nav,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    scrollBehavior: const MaterialScrollBehavior().copyWith(
      dragDevices: PointerDeviceKind.values.toSet(),
    ),
    theme: appLightThemeOf(accent),
    darkTheme: appDarkThemeOf(accent),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    home: Builder(
      builder: (context) => Scaffold(
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: 14,
          title: Text(
            titles[scene],
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          actions: [
            if (scene != 3)
              weekBar(context)
            else
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('记一笔'),
                onPressed: () => bill(context),
              ),
          ],
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 270),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(.05, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: KeyedSubtree(
            key: ValueKey(scene),
            child: switch (scene) {
              0 => ScheduleGridView(
                entries: courses,
                reschedules: List.of(store.records),
                week: week,
                weekMonday: monday(week),
                showSaturday: false,
                showSunday: false,
                showToggle: false,
                periods: PeriodTable.builtin,
                pagerWeekCount: rescheduleEditorMaxWeek,
                pagerSmoothRequest: slide,
                mondayOfWeek: monday,
                onPagerWeekChanged: (w) => changeWeek(w, swipe: true),
                onTapClass: (c) => edit(context, course: c),
                onTapEmptySlot: (day, p) => edit(context, at: day, period: p),
              ),
              1 => availability(context),
              2 => classrooms(context),
              _ => ledger(context),
            },
          ),
        ),
      ),
    ),
  );
  Widget list(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
    children: children,
  );

  Widget availability(BuildContext context) {
    final labels = ['本班', '二班', '三班'];
    return list([
      Wrap(
        spacing: 6,
        children: [
          for (int i = 0; i < labels.length; i++)
            FilterChip(
              label: Text(labels[i]),
              selected: compare.contains(i),
              onSelected: (on) {
                if (!on && compare.length == 1) return;
                setState(() {
                  on ? compare.add(i) : compare.remove(i);
                });
                tellHost('publicQuery', '正在对照 ${compare.length} 个班的课表');
              },
            ),
        ],
      ),
      const SizedBox(height: 8),
      FreeTimeView(
        columns: [
          for (final i in compare)
            PublicScheduleColumn(
              owner: labels[i],
              slots: i == 0
                  ? [for (final c in live(week)) slot(c, week)]
                  : otherClasses[i - 1],
            ),
        ],
        week: week,
        includeWeekend: live(week).any((c) => c.dayIndex > 5),
        periodStarts: {
          for (final p in PeriodTable.builtin.periods) p.index: p.start,
        },
        onTapWindow: (window) {
          setState(() {
            day = window.weekday;
            periods = {
              for (int i = window.startPeriod; i <= window.endPeriod; i++) i,
            };
            scene = 2;
          });
          tellHost('classroomFree', '已带入 ${classroomSlotLabel(window)}');
        },
      ),
    ]);
  }

  void paintTo(int end) {
    final next = {...beforeDrag};
    for (int i = 1; i <= 12; i++) {
      if ((i - anchor) * (i - end) <= 0)
        beforeDrag.contains(anchor) ? next.remove(i) : next.add(i);
    }
    if (next.isNotEmpty) setState(() => periods = next);
  }

  void drag(Offset point) {
    double best = double.infinity;
    int nearest = anchor;
    for (final e in cells.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) continue;
      final distance = (box.globalToLocal(point) - box.size.center(Offset.zero))
          .distanceSquared;
      if (distance < best) {
        best = distance;
        nearest = e.key;
      }
    }
    paintTo(nearest);
  }

  Widget classrooms(BuildContext context) {
    final assigned = <String, List<ScheduleSlot>>{};
    for (int w = 1; w <= rescheduleEditorMaxWeek; w++) {
      for (final c in live(w)) {
        (assigned[c.classroom] ??= []).add(slot(c, w));
      }
    }
    final rooms = roomsFor(assigned);
    final ranges = classroomPeriodRanges(periods);
    final hits = freeClassroomsAt(
      rooms: rooms,
      week: week,
      weekdays: [day],
      startPeriod: ranges.first.$1,
      endPeriod: ranges.last.$2,
      periodBlocks: ranges,
    );
    return list([
      Center(
        child: AppSegmentedControl<int>(
          segments: [
            for (int i = 1; i <= 7; i++)
              ButtonSegment(
                value: i,
                label: Text(DayOfWeek.values[i - 1].shortName),
              ),
          ],
          selected: {day},
          onSelectionChanged: (s) => setState(() => day = s.first),
        ),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, size) {
          final count = size.maxWidth < 460 ? 6 : 12;
          return ClassroomPeriodLiquid(
            periods: periods,
            cellKeys: cells,
            spacing: 4,
            color: AppColors.errorFill(context),
            outlineColor: AppColors.stroke(context),
            cellBuilder: (context, i, amount) => GestureDetector(
              key: cells[i],
              behavior: HitTestBehavior.opaque,
              onTap: () {
                anchor = i;
                beforeDrag = periods;
                paintTo(i);
              },
              onHorizontalDragStart: (_) {
                anchor = i;
                beforeDrag = periods;
                paintTo(i);
              },
              onHorizontalDragUpdate: (e) => drag(e.globalPosition),
              onHorizontalDragEnd: (_) =>
                  tellHost('classroomFree', '已选择 ${periods.length} 个节次'),
              child: SizedBox(
                width: (size.maxWidth + 3.9) / count - 4,
                height: 38,
                child: Center(
                  child: Text(
                    '$i',
                    style: TextStyle(
                      color: Color.lerp(
                        AppColors.textMuted(context),
                        AppColors.onErrorFill(context),
                        amount,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 16),
      ClassroomFreeListView(
        hits: hits,
        totalRooms: rooms.length,
        week: week,
        weekdays: [day],
        periodLabel: classroomPeriodBlocksLabel(ranges),
        onPick: (room) {
          tellHost('classroomFree', '正在查看整学期的固定空档');
          int local = week;
          showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => FractionallySizedBox(
              heightFactor: .84,
              child: StatefulBuilder(
                builder: (context, refresh) => list([
                  ClassroomRoomFreeView(
                    room: room,
                    week: local,
                    lastWeek: rescheduleEditorMaxWeek,
                    commonWindows: roomCommonFreeWindows(
                      room: room,
                      weeks: List.generate(
                        rescheduleEditorMaxWeek,
                        (i) => i + 1,
                      ),
                    ),
                    onWeekChanged: (w) => refresh(() => local = w),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    ]);
  }

  Future<void> bill(BuildContext context, [AaExpense? expense]) async {
    final result = await showAaExpenseEditor(
      context,
      members: members,
      initial: expense,
      now: date,
    );
    if (result == null || !mounted) return;
    setState(() {
      expenses.removeWhere((e) => e.id == result.id);
      expenses.insert(0, result);
    });
    tellHost('aa', '已重新结算 ${expenses.length} 笔开销');
  }

  Widget ledger(BuildContext context) {
    final summary = aaSettle(members: members, expenses: expenses);
    String name(String id) => members.firstWhere((m) => m.id == id).name;
    final theme = Theme.of(context);
    return list([
      AppCard(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('总开销 · ${expenses.length} 笔'),
              const SizedBox(height: 8),
              Text(
                aaMoney(summary.totalCents),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const Divider(height: 28),
              for (final t in summary.transfers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Text('${name(t.fromId)}  →  ${name(t.toId)}'),
                      const Spacer(),
                      Text(aaMoney(t.cents)),
                    ],
                  ),
                ),
              if (summary.transfers.isEmpty) const Text('已结清'),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      AppCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('每人分摊', style: theme.textTheme.titleSmall),
              for (final item in summary.balances)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      Text(name(item.memberId)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: TweenAnimationBuilder<double>(
                          duration: const Duration(milliseconds: 460),
                          curve: Curves.easeOutCubic,
                          tween: Tween(
                            begin: 0,
                            end: summary.totalCents == 0
                                ? 0
                                : item.shareCents / summary.totalCents,
                          ),
                          builder: (context, v, _) => LinearProgressIndicator(
                            value: v,
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Text(aaMoney(item.shareCents)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      for (final e in expenses)
        AppCard(
          child: ListTile(
            onTap: () => bill(context, e),
            title: Text(e.title),
            subtitle: Text(
              '${name(e.payerId)} 垫付 · ${e.participantIds.length} 人分摊',
            ),
            trailing: Text(aaMoney(aaCentsOf(e.amount))),
          ),
        ),
      const SizedBox(height: 18),
      const Center(child: Text('点开销可编辑金额、付款人和参与者')),
    ]);
  }
}
