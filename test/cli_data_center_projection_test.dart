import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/data_center_commands.dart';

void main() {
  group('data-center CLI sensitive projection', () {
    test('班主任电话默认只保留末四位', () {
      expect(
        DataCenterCommand.dataCenterAdvisorPhoneForCli(
          '13800000001',
          showSensitive: false,
        ),
        '*******0001',
      );
    });

    test('显式 --show-sensitive 才返回完整电话', () {
      expect(
        DataCenterCommand.dataCenterAdvisorPhoneForCli(
          '13800000001',
          showSensitive: true,
        ),
        '13800000001',
      );
    });

    test('空电话保持为空，短号码全部遮盖', () {
      expect(
        DataCenterCommand.dataCenterAdvisorPhoneForCli(
          '',
          showSensitive: false,
        ),
        '',
      );
      expect(
        DataCenterCommand.dataCenterAdvisorPhoneForCli(
          '1234',
          showSensitive: false,
        ),
        '****',
      );
    });

    test('班主任电话字段在基础信息投影中始终识别为敏感项', () {
      expect(DataCenterCommand.isSensitiveFieldLabel('班主任电话'), isTrue);
      expect(DataCenterCommand.isSensitiveFieldLabel('姓名'), isFalse);
    });
  });

  test('校园卡消费保留原值并投影与 GUI 一致的显示金额', () {
    expect(
      DataCenterCommand.consumeRecordForCli(
        shopName: '学生食堂',
        time: '2026-12-15 12:30:00',
        amount: 12.5,
      ),
      {
        'shopName': '学生食堂',
        'time': '2026-12-15 12:30:00',
        'amount': 12.5,
        'display': {
          'shopName': '学生食堂',
          'time': '2026-12-15 12:30:00',
          'amountLabel': '¥12.5',
        },
      },
    );
  });
}
