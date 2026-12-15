import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

void main() {
  test('read-credit identity requires every selected column and row to match', () {
    const account = '2202500001';
    const consistent = ReadCreditDetail(
      kind: ReadCreditKind.ordinary,
      headers: ['读者学号', '姓名', '书名'],
      rows: [
        [account, '同学甲', '书甲'],
        [account, '同学乙', '书乙'],
      ],
    );
    expect(readCreditIdentityMatches(consistent, account), isTrue);

    const laterRowMismatch = ReadCreditDetail(
      kind: ReadCreditKind.ordinary,
      headers: ['读者学号', '姓名', '书名'],
      rows: [
        [account, '同学甲', '书甲'],
        ['2202500002', '同学乙', '书乙'],
      ],
    );
    expect(readCreditIdentityMatches(laterRowMismatch, account), isFalse);

    const missingSelectedCell = ReadCreditDetail(
      kind: ReadCreditKind.ordinary,
      headers: ['书名', '读者学号'],
      rows: [
        ['书甲', account],
        ['书乙'],
      ],
    );
    expect(readCreditIdentityMatches(missingSelectedCell, account), isFalse);

    const emptySelectedCell = ReadCreditDetail(
      kind: ReadCreditKind.ordinary,
      headers: ['读者学号', '姓名'],
      rows: [
        [account, '同学甲'],
        ['  ', '同学乙'],
      ],
    );
    expect(readCreditIdentityMatches(emptySelectedCell, account), isFalse);
  });

  test('read-credit identity prefers reader ID and checks duplicate columns', () {
    const account = '2202500001';
    const readerIdPreferred = ReadCreditDetail(
      kind: ReadCreditKind.ordinary,
      headers: ['一卡通号', '读者学号', '学号'],
      rows: [
        [account, 'other student number', 'another student number'],
      ],
    );
    expect(readCreditIdentityMatches(readerIdPreferred, account), isTrue);

    const conflictingDuplicate = ReadCreditDetail(
      kind: ReadCreditKind.ordinary,
      headers: ['一卡通号', '一卡通号', '读者学号'],
      rows: [
        [account, '2202500002', account],
      ],
    );
    expect(readCreditIdentityMatches(conflictingDuplicate, account), isFalse);
  });

  test('progress distinguishes unavailable literacy detail from a confirmed zero', () {
    final unavailable = buildReadCreditProgress(score: null);
    final empty = buildReadCreditProgress(
      score: null,
      details: {
        ReadCreditKind.infoLiteracy: ReadCreditDetail(
          kind: ReadCreditKind.infoLiteracy,
          headers: ['学习视频数量', '时长(秒)'],
          rows: [],
        ),
      },
    );
    Map<String, Object?> literacy(ReadCreditProgressBundle bundle) {
      final parts = readCreditProgressJson(bundle)['parts']
          as List<Map<String, Object?>>;
      return parts.singleWhere((part) => part['kind'] == 'infoLiteracy');
    }

    expect(literacy(unavailable), containsPair('actualMet', null));
    expect(literacy(unavailable)['bars'], [
      allOf(containsPair('actual', null), containsPair('actualRatio', null),
          containsPair('actualReached', null)),
    ]);
    expect(readCreditProgressText(unavailable), contains('学习视频：实际 未取得'));
    expect(literacy(empty), containsPair('actualMet', false));
    expect(literacy(empty)['bars'], [
      allOf(containsPair('actual', 0), containsPair('actualRatio', 0),
          containsPair('actualReached', false)),
    ]);
    expect(readCreditProgressText(empty), contains('学习视频：实际 0 / 20 个'));
  });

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
              actualNote: '个人阅读统计',
            ),
          ],
        ),
        ReadCreditPartProgress(
          kind: ReadCreditKind.libraryEdu,
          requirementText: '通过入馆教育平台测试',
          actualMet: null,
          remoteMet: null,
        ),
        ReadCreditPartProgress(
          kind: ReadCreditKind.infoLiteracy,
          requirementText: '完成信息素养学习',
          actualMet: false,
          remoteMet: true,
        ),
      ],
      actualMetCount: 1,
      remoteMetCount: 1,
      completedCount: 1,
      creditGranted: false,
    );

    final text = readCreditProgressText(bundle);
    expect(text, contains('阅读学分：未获得学分'));
    expect(text, contains('四部分完成：1/3 · 实际达标：1 · 平台达标：1'));
    expect(text, contains('经典阅读 · 经典阅读 10 册'));
    expect(text, contains('实际 已达标；服务端 未通过（未通过 · 更新于 2026年11月01日）'));
    expect(text, contains('已读册数：实际 12 / 10 册；平台 8 / 10 册'));
    expect(text, contains('个人阅读统计'));
    expect(text, contains('畅想之星：已读 12 册'));
    expect(text, contains('入馆教育 · 通过入馆教育平台测试'));
    expect(text, contains('实际 无数据；服务端 未提供'));
    expect(text, contains('实际 未达标；服务端 通过'));

    final parts = readCreditProgressJson(bundle)['parts']
        as List<Map<String, Object?>>;
    expect(parts.map((part) => (part['actualBadge'], part['platformBadge'])), [
      ('实际 已达标', '服务端 未通过'),
      ('实际 无数据', '服务端 未提供'),
      ('实际 未达标', '服务端 通过'),
    ]);
  });

  test('progress exposes the GUI overview and platform completion without counts', () {
    const bundle = ReadCreditProgressBundle(
      parts: [
        ReadCreditPartProgress(
          kind: ReadCreditKind.classic,
          requirementText: '经典阅读 10 册',
          remoteMet: true,
          bars: [
            ReadCreditProgressBar(
              label: '已读册数',
              actual: 3,
              target: 10,
              unit: '册',
            ),
          ],
        ),
        ReadCreditPartProgress(
          kind: ReadCreditKind.culture,
          requirementText: '参与文化活动',
          remoteMet: true,
        ),
      ],
      completedCount: 1,
    );

    final json = readCreditProgressJson(bundle);
    final human = readCreditProgressText(bundle);
    final description = json['creditDescription'] as String?;
    final progressNote = json['progressNote'] as String?;
    final cultureNote = json['cultureNote'] as String?;
    expect(description, contains('共 1 分'));
    expect(description, contains('图书馆出具证明'));
    expect(progressNote, contains('5 月与 11 月更新'));
    expect(cultureNote, contains('不属四部分'));
    expect(human, contains(description!));
    expect(human, contains(progressNote!));
    expect(human, contains(cultureNote!));
    expect(human, contains('已读册数：实际 3 / 10 册；平台 已完成'));
    final cultureText = human.substring(human.indexOf('参与文化活动'));
    expect(cultureText, isNot(contains('完成状态')));
    expect(cultureText, contains('平台：通过'));

    final parts = json['parts'] as List<Map<String, Object?>>;
    final bar = (parts.first['bars'] as List<Map<String, Object?>>).single;
    expect(bar, containsPair('remote', null));
    expect(bar, containsPair('effectiveRemoteText', '已完成'));
    expect(parts.last, containsPair('completed', null));
    expect(readCreditProgressJson(const ReadCreditProgressBundle()),
        containsPair('cultureNote', null));
  });
}
