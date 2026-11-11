// 体测页「总评 + 估分」的端到端守卫（不联网）。
//
// 守的是用户 2026-11-07 的三条：
// ① 顶部有总评成绩（前三次各 1/6 + 第四次 1/2，按已出学年归一），第四次没成绩也算得出来；
// ② 当年没出成绩也能估分（点行 → 填原始成绩 → 自动出分 → 保存）；
// ③ 估完立刻反映到分项、第四次明细与总评上。
//
// 用假数据源 + 假账号把整页跑起来，顺带在**手机宽度**下渲染一遍
// （窄屏溢出会直接让测试红）。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smarter_jxufe/core/network/current_account_provider.dart';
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

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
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
    expect(find.textContaining('按已出 3/4 次折算'), findsOneWidget);
    // (80 + 70 + 60) / 6 = 35 → 前三次各 1/6、第四次没有 → 总评 = 70.0
    expect(find.text('70.0'), findsWidgets);

    // ② 当年七项都在、且都是「未测」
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
    expect(find.text('85.0'), findsOneWidget);
    expect(find.text('达线'), findsOneWidget);
    expect(find.text('估分'), findsOneWidget);
    expect(find.textContaining('第四次按已估 1/7 项折算'), findsOneWidget);
    // 该行也换成了估分值与「估」标记
    expect(find.text('原始：21 BMI'), findsOneWidget);
    expect(find.text('100 分'), findsWidgets);
  });
}
