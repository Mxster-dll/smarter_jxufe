import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/read_credit_commands.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_models.dart';
import 'package:smarter_jxufe/features/read_credit/domain/read_credit_progress.dart';

void main() {
  test('reading credit progress text exposes GUI card destinations and rules shortcut', () {
    final bundle = ReadCreditProgressBundle(
      parts: [
        for (final kind in ReadCreditKind.values)
          ReadCreditPartProgress(kind: kind, requirementText: ''),
      ],
    );

    final text = readCreditProgressText(bundle);
    final sections = text.split('\n\n').skip(1);
    final linksByPart = {
      for (final section in sections)
        section.split(' · ').first: section
            .split('\n')
            .where((line) => line.startsWith('  查看：'))
            .toList(),
    };

    expect(linksByPart, {
      '普通阅读': ['  查看：sjxufe read-credit detail ordinary'],
      '经典阅读': ['  查看：sjxufe cxstar screen'],
      '入馆教育': ['  查看：sjxufe library-edu screen'],
      '信息素养': ['  查看：sjxufe read-credit detail infoLiteracy'],
      '蛟湖文化活动': <String>[],
      '学分说明：sjxufe read-credit rules --cached': <String>[],
    });
  });

  test('reading credit detail uses GUI totals and omits identity by default', () {
    const detail = ReadCreditDetail(
      kind: ReadCreditKind.ordinary,
      headers: ['姓名', '书名', '总阅读时长(秒)'],
      rows: [
        ['合成姓名', '样例书', '7200'],
      ],
    );

    final output = readCreditDetailJson(detail, showSensitive: false);
    expect(output['highlights'], detail.summary.highlights);
    expect(output['records'], [
      {
        'title': '样例书',
        'fields': [
          {'label': '总阅读时长(秒)', 'value': '7200 秒（2.0 小时）'},
        ],
      },
    ]);
    expect(output['headers'], ['书名', '总阅读时长(秒)']);
    expect(output['rows'], [['样例书', '7200']]);
    expect(output, isNot(contains('identity')));
  });
}
