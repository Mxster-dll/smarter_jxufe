import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

void main() {
  test('read-credit human progress shares both source outcomes and details', () {
    const bundle = ReadCreditProgressBundle(
      parts: [
        ReadCreditPartProgress(
          kind: ReadCreditKind.classic,
          requirementText: '经典阅读 10 册',
          actualMet: true,
          remoteMet: false,
          remoteStatusText: '未通过 · 更新于 2026年11月01日',
          actualSourceNote: '畅想之星个人计数',
          lines: ['畅想之星：已读 12 册'],
          bars: [
            ReadCreditProgressBar(
              label: '已读册数',
              actual: 12,
              remote: 8,
              target: 10,
              unit: '册',
            ),
          ],
        ),
        ReadCreditPartProgress(
          kind: ReadCreditKind.libraryEdu,
          requirementText: '通过入馆教育平台测试',
          actualMet: null,
          remoteMet: null,
        ),
      ],
      actualMetCount: 1,
      remoteMetCount: 0,
      completedCount: 1,
      creditGranted: false,
    );

    final text = readCreditProgressText(bundle);
    expect(text, contains('阅读学分：未获得学分'));
    expect(text, contains('四部分完成：1/2 · 实际达标：1 · 平台达标：0'));
    expect(text, contains('经典阅读 · 经典阅读 10 册'));
    expect(text, contains('实际：达标；平台：未通过（未通过 · 更新于 2026年11月01日）'));
    expect(text, contains('已读册数：实际 12 / 10 册；平台 8 / 10 册'));
    expect(text, contains('畅想之星：已读 12 册'));
    expect(text, contains('入馆教育 · 通过入馆教育平台测试'));
    expect(text, contains('实际：未提供；平台：未提供'));
  });
}
