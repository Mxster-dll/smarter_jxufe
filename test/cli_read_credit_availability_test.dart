import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

void main() {
  test('progress separates unknown completion from an evaluated shortfall', () {
    final bundle = buildReadCreditProgress(
      score: null,
      details: const {
        ReadCreditKind.infoLiteracy: ReadCreditDetail(
          kind: ReadCreditKind.infoLiteracy,
          headers: ['视频数量'],
        ),
      },
    );
    final progress = readCreditProgressJson(bundle);
    final parts = progress['parts'] as List<Map<String, Object?>>;
    Map<String, Object?> part(String kind) =>
        parts.singleWhere((part) => part['kind'] == kind);

    expect(progress['creditGranted'], isFalse);
    expect(progress['creditStatusKnown'], isFalse);
    expect(part('libraryEdu')['completed'], isFalse);
    expect(part('libraryEdu')['completionStatus'], 'unknown');
    expect(part('infoLiteracy')['completionStatus'], 'incomplete');
    expect(part('culture')['completionStatus'], isNull);
    expect(readCreditProgressText(bundle), contains('完成状态：未取得'));

    final fallback = buildReadCreditProgress(
      score: const ReadCreditScore(
        items: [ReadCreditItem(kind: ReadCreditKind.libraryEdu, passed: true)],
      ),
    );
    expect(
      readCreditPartJson(
        fallback.partOf(ReadCreditKind.libraryEdu)!,
      )['completionStatus'],
      'complete',
    );
  });

  test('score labels unavailable and explicitly denied credit separately', () {
    final unavailable = readCreditScoreJson(const ReadCreditScore());
    expect(unavailable['creditGranted'], isFalse);
    expect(unavailable['creditStatusKnown'], isFalse);
    expect(unavailable['creditStatusLabel'], '学分状态未取得');

    final denied = readCreditScoreJson(
      const ReadCreditScore(creditText: '未获得学分'),
    );
    expect(denied['creditGranted'], isFalse);
    expect(denied['creditStatusKnown'], isTrue);
    expect(denied['creditStatusLabel'], '未获得学分');
  });
}
