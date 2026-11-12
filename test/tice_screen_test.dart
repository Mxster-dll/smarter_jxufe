// 体测页「总评 + 估分」的端到端守卫（不联网）。
//
// 守的是用户 2026-11-07 的三条：
// ① 顶部有总评成绩（前三次各 1/6 + 第四次 1/2，按已出学年归一），第四次没成绩也算得出来；
// ② 当年没出成绩也能估分（点行 → 填原始成绩 → 自动出分 → 保存）；
// ③ 估完立刻反映到分项、第四次明细与总评上。
//
// 用假数据源 + 假账号把整页跑起来，顺带在**手机宽度**下渲染一遍
// （窄屏溢出会直接让测试红）。

import 'package:dartz/dartz.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/web/external_url.dart';
import 'package:smarter_jxufe/core/web/in_app_web_screen.dart';
import 'package:smarter_jxufe/core/web/web_session.dart';
import 'package:smarter_jxufe/design/theme_accent.dart';
import 'package:smarter_jxufe/core/errors/failures.dart';
import 'package:smarter_jxufe/core/network/current_account_provider.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/student_info_repository.dart';
import 'package:smarter_jxufe/features/ims/student_info/domain/student_info.dart';
import 'package:smarter_jxufe/features/ims/student_info/data/providers/student_info_repository_provider.dart';
import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/data/providers/tice_providers.dart';
import 'package:smarter_jxufe/features/tice/data/tice_estimate_prefs.dart';
import 'package:smarter_jxufe/features/tice/data/tice_remote_datasource.dart';
import 'package:smarter_jxufe/features/tice/presentation/tice_screen.dart';

/// 只走内存的估分存储（测试里不碰 Hive —— 文件 IO 在 fake async 下不会推进）。
class _MemoryEstimateStore extends TiceEstimateStore {
  @override
  Future<void> ensureLoaded() async {}
}

/// 假数据源：按学年返回预设成绩，没有的学年按「尚未上传」处理。
class _FakeSource extends TiceRemoteDataSource {
  _FakeSource(this.byYear);

  final Map<int, TiceYearResult> byYear;

  static const _info = TiceStuInfo(
    stuNum: '2202500001',
    stuName: '同学甲',
    stuSex: '男',
    gradeNum: '2022_40',
    deptName: '示例学院',
  );

  @override
  Future<TiceResult> query(String stuNum, int year) async {
    final result = byYear[year];
    if (result == null) {
      return const TiceResult(
        kind: TiceResultKind.noRecord,
        message: '该生成绩尚未上传(含免测)',
        info: _info,
      );
    }
    return TiceResult(message: '成功', info: _info, years: [result]);
  }
}

class _ProfileInfo implements StudentInfo {
  _ProfileInfo(int year) : enrollYear = '$year';

  @override
  final String enrollYear;
  @override
  String get studyYears => '4';
  @override
  String get studentId => '2202500001';
  @override
  String get gender => '男';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ProfileRepository implements StudentInfoRepository {
  _ProfileRepository(this.enrollYear);

  final int enrollYear;

  @override
  Future<Either<Failure, StudentInfo>> getStudentInfo({
    bool forceRefresh = false,
  }) async => Right(_ProfileInfo(enrollYear));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('总评 + 当年估分（手机宽度整页渲染）', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 本学期 = 2026-2027 学年（与运行日期无关地固定住：fake 只给前三年成绩）
    final now = DateTime.now();
    final currentXn = now.month >= 9 ? now.year : now.year - 1;

    final fake = _FakeSource({
      currentXn - 3: const TiceYearResult(
        year: 0,
        totalScore: 80,
        totalGrade: '良好',
        items: [],
      ),
      currentXn - 2: const TiceYearResult(
        year: 0,
        totalScore: 70,
        totalGrade: '及格',
        items: [],
      ),
      currentXn - 1: const TiceYearResult(
        year: 0,
        totalScore: 60,
        totalGrade: '及格',
        items: [],
      ),
    });

    EmbeddedWebRequest? originalRequest;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          inAppWebViewSupportedProvider.overrideWithValue(true),
          webViewScreenBuilderProvider.overrideWithValue((request) {
            originalRequest = request;
            return const Scaffold(body: Text('标准原文测试页'));
          }),
          currentAccountProvider.overrideWith((ref) => '2202500001'),
          // 学籍取不到 → 页面回退登录账号 + 男生标准（正是真机未登录 IMS 的形态）
          studentInfoRepositoryProvider.overrideWith(
            (ref) => throw UnimplementedError('测试里不取学籍'),
          ),
          ticeRemoteDataSourceProvider.overrideWithValue(fake),
          ticeEstimateStoreProvider.overrideWith(
            (ref) => _MemoryEstimateStore(),
          ),
        ],
        child: const MaterialApp(home: TiceScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // 顶部不再展示个人信息卡；档案仍可供内部计分逻辑使用。
    expect(find.text('同学甲'), findsNothing);
    expect(find.textContaining('学号'), findsNothing);

    // ① 总评卡在：前三个学年有成绩、第四次还没测 → 按已出 3 次折算（不再显示「待测」）
    expect(find.text('总评成绩'), findsOneWidget);
    expect(find.text('待测'), findsNothing);
    expect(find.byKey(const Key('ticeOverallFormula')), findsNothing);
    expect(find.textContaining('总评 ='), findsNothing);
    expect(find.textContaining('毕业总评达线要求'), findsNothing);
    expect(find.textContaining('该生成绩尚未上传'), findsNothing);
    expect(find.textContaining('可以直接估分试算'), findsNothing);
    // (80 + 70 + 60) / 6 = 35 → 前三次各 1/6、第四次没有 → 总评 = 70.0
    expect(find.text('70.0'), findsWidgets);
    final overallCard = find.ancestor(
      of: find.text('总评成绩'), matching: find.byType(Material),
    ).first;
    final standardEntry = find.byKey(const Key('ticeStandardTableEntry'));
    expect(find.descendant(of: overallCard, matching: standardEntry), findsNothing);

    // 学年卡替代旧按钮条和四次明细；范围仍为原选择器的近五年。
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('第 1 次'), findsNothing);
    for (var year = currentXn - 4; year <= currentXn; year++) {
      expect(find.byKey(ValueKey('ticeYearCard_$year')), findsOneWidget);
    }
    final currentCard = find.byKey(ValueKey('ticeYearCard_$currentXn'));
    final previousCard = find.byKey(ValueKey('ticeYearCard_${currentXn - 1}'));
    expect(tester.widget<Semantics>(currentCard).properties.selected, isTrue);
    expect(find.descendant(of: currentCard, matching: find.text('≥30.1 分')),
        findsOneWidget);
    expect(find.descendant(of: currentCard, matching: find.text('未测 · 最低目标')),
        findsOneWidget);
    expect(find.descendant(of: previousCard, matching: find.text('60.0 分')),
        findsOneWidget);
    await tester.ensureVisible(previousCard);
    await tester.tap(previousCard);
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(previousCard).properties.selected, isTrue);
    expect(tester.widget<Semantics>(currentCard).properties.selected, isFalse);
    expect(find.textContaining('学年分项'), findsNothing);
    expect(find.byKey(const Key('ticeYearTotalLine')), findsNothing);
    await tester.ensureVisible(currentCard);
    await tester.tap(currentCard);
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(currentCard).properties.selected, isTrue);

    // ② 当年七项都在、且都是「未测」
    await tester.ensureVisible(find.text('身高体重'));
    await tester.pumpAndSettle();
    for (final name in ['身高体重', '肺活量', '50 米跑', '坐位体前屈', '立定跳远',
      '引体向上', '1000 米跑']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.textContaining('未测'), findsWidgets);

    // ③ 点「身高体重」估分：填 BMI 21 → 自动出 100 分 → 保存
    await tester.tap(find.text('身高体重'));
    await tester.pumpAndSettle();
    expect(find.text('原始成绩'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('ticeEstimateRawField')),
      '21',
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('ticeEstimateScoreField')))
          .controller!
          .text,
      '100',
    );
    await tester.tap(find.byKey(const Key('ticeEstimateSave')));
    await tester.pumpAndSettle();

    // ④ 估分立刻生效：第四次 100 分 → 总评 = 前三次 35 + 100×1/2 = 85.0
    // 分项原始值与得分先在当前视口更新。
    expect(find.text('原始：21 BMI'), findsOneWidget);
    expect(find.text('100 分'), findsWidgets);
    expect(find.byKey(const Key('ticeYearTotalLine')), findsNothing);

    // 返回顶部：总评与学年卡也必须随保存估分同步更新。
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('85.0'), findsOneWidget);
    expect(find.text('达线'), findsOneWidget);
    expect(find.descendant(of: currentCard, matching: find.text('100.0 分')),
        findsOneWidget);
    expect(find.descendant(of: currentCard, matching: find.text('估分')),
        findsOneWidget);
    expect(find.textContaining('第四次按已估'), findsNothing);

    // 宽屏下学年卡横排，点击切换依旧有效。
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
    final firstCard = find.byKey(ValueKey('ticeYearCard_${currentXn - 4}'));
    final secondCard = find.byKey(ValueKey('ticeYearCard_${currentXn - 3}'));
    expect(tester.getTopLeft(firstCard).dy, tester.getTopLeft(secondCard).dy);
    expect(tester.getSize(firstCard).width, greaterThan(200));
    await tester.tap(secondCard);
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(secondCard).properties.selected, isTrue);
    expect(find.textContaining('学年分项'), findsNothing);

    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final reference = find.byKey(const Key('ticeStandardReference'));
    final original = find.byKey(const Key('ticeStandardOriginalEntry'));
    expect(find.descendant(of: reference, matching: standardEntry), findsOneWidget);
    expect(tester.getTopLeft(standardEntry).dx,
        greaterThan(tester.getTopLeft(original).dx));
    final originalButton = tester.widget<TextButton>(original);
    expect(originalButton.style!.foregroundColor!.resolve({}),
        ThemeAccent.campusRed.accentLight);
    await tester.tap(original);
    await tester.pumpAndSettle();
    expect(find.text('标准原文测试页'), findsOneWidget);
    expect(originalRequest!.url, TiceScreen.standardOriginalUrl);
    expect(originalRequest!.url, startsWith('https://www.csh.moe.edu.cn/'));
    expect(originalRequest!.cookies, isEmpty);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await tester.tap(standardEntry);
    await tester.pumpAndSettle();
    expect(find.text('国家学生体质健康标准 · 大学表'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    await tester.pumpAndSettle();
    final narrowPosition = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    narrowPosition.jumpTo(narrowPosition.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(original, findsOneWidget);
    expect(standardEntry, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未来学年显示共同最低目标，点击估分后其余目标自动重算', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final current = now.month >= 9 ? now.year : now.year - 1;
    final fake = _FakeSource({
      current - 1: const TiceYearResult(
        year: 0, totalScore: 67.8, totalGrade: '及格', items: [],
      ),
      current: const TiceYearResult(
        year: 0, totalScore: 86.7, totalGrade: '良好', items: [],
      ),
    });
    Uri? externalOriginal;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        inAppWebViewSupportedProvider.overrideWithValue(false),
        externalUrlOpenerProvider.overrideWithValue((uri) async {
          externalOriginal = uri;
          return true;
        }),
        currentAccountProvider.overrideWith((ref) => '2202500001'),
        studentInfoRepositoryProvider.overrideWith(
          (ref) async => _ProfileRepository(current - 1),
        ),
        ticeRemoteDataSourceProvider.overrideWithValue(fake),
        ticeEstimateStoreProvider.overrideWith((ref) => _MemoryEstimateStore()),
      ],
      child: const MaterialApp(home: TiceScreen()),
    ));
    await tester.pumpAndSettle();
    final third = find.byKey(ValueKey('ticeYearCard_${current + 1}'));
    final fourth = find.byKey(ValueKey('ticeYearCard_${current + 2}'));
    for (var year = current - 1; year <= current + 2; year++) {
      expect(find.byKey(ValueKey('ticeYearCard_$year')), findsOneWidget);
    }
    expect(find.byKey(ValueKey('ticeYearCard_${current + 3}')), findsNothing);
    for (final card in [third, fourth]) {
      expect(find.descendant(of: card, matching: find.text('≥36.4 分')),
          findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('未测 · 最低目标')),
          findsOneWidget);
    }
    await tester.ensureVisible(third);
    await tester.tap(third);
    await tester.pumpAndSettle();
    expect(tester.widget<Semantics>(third).properties.selected, isTrue);
    expect(find.textContaining('学年分项'), findsNothing);
    expect(find.byKey(const Key('ticeYearTotalLine')), findsNothing);
    await tester.ensureVisible(find.text('身高体重'));
    await tester.tap(find.text('身高体重'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ticeEstimateRawField')), '21');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ticeEstimateSave')));
    await tester.pumpAndSettle();
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.descendant(of: third, matching: find.text('100.0 分')),
        findsOneWidget);
    expect(find.descendant(of: third, matching: find.text('估分')), findsOneWidget);
    expect(find.descendant(of: fourth, matching: find.text('≥15.2 分')),
        findsOneWidget);
    // 目标不进入当前总评，实际只计入两年实测和第三年的估分。
    expect(find.text('84.8'), findsOneWidget);
    expect(find.textContaining('毕业总评达线要求'), findsNothing);
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ticeStandardOriginalEntry')));
    await tester.pumpAndSettle();
    expect(externalOriginal, Uri.parse(TiceScreen.standardOriginalUrl));
    expect(tester.takeException(), isNull);
  });
}
