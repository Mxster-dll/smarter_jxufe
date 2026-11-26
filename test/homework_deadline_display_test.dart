import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';

void main() {
  group('作业截止倒计时格式', () {
    final now = DateTime(2026, 11, 19, 12);

    test('默认三天内显示天和小时，超过阈值只显示天', () {
      const prefs = HomeworkDeadlinePrefs();
      expect(
        prefs.remainingText(DateTime(2026, 11, 21, 23), now),
        '还剩 2 天 11 小时',
      );
      expect(
        prefs.remainingText(DateTime(2026, 11, 23, 13), now),
        '还剩 4 天',
      );
    });

    test('按整天数选择阈值格式，超过三天但不足四天仍在阈值前', () {
      const prefs = HomeworkDeadlinePrefs();
      expect(
        prefs.remainingText(DateTime(2026, 11, 22, 12, 1), now),
        '还剩 3 天 1 小时',
      );
      expect(
        prefs.remainingText(DateTime(2026, 11, 23, 12), now),
        '还剩 4 天',
      );
    });

    test('不足一小时向上取整，天小时格式规范进位', () {
      const prefs = HomeworkDeadlinePrefs();
      expect(
        prefs.remainingText(DateTime(2026, 11, 19, 12, 1), now),
        '还剩 0 天 1 小时',
      );
      expect(
        prefs.remainingText(DateTime(2026, 11, 22, 11, 1), now),
        '还剩 3 天 0 小时',
      );
    });

    test('阈值前后格式可分别选择', () {
      const prefs = HomeworkDeadlinePrefs(
        thresholdDays: 5,
        beforeThreshold: HomeworkDeadlineFormat.hours,
        afterThreshold: HomeworkDeadlineFormat.daysAndHours,
      );
      expect(
        prefs.remainingText(DateTime(2026, 11, 21, 23), now),
        '还剩 59 小时',
      );
      expect(
        prefs.remainingText(DateTime(2026, 11, 25, 13), now),
        '还剩 6 天 1 小时',
      );
    });

    test('截止时间缺失或已经截止时给出稳定文案', () {
      const prefs = HomeworkDeadlinePrefs();
      expect(prefs.remainingText(null, now), '截止时间未知');
      expect(prefs.remainingText(DateTime(2026, 11, 19, 11), now), '已截止');
    });

    test('偏好 JSON 解码容错未知格式与越界阈值', () {
      expect(HomeworkDeadlinePrefs.decode('{broken').thresholdDays, 3);
      final decoded = HomeworkDeadlinePrefs.fromJson(const {
        'thresholdDays': 99,
        'beforeThreshold': 'unknown',
        'afterThreshold': 'hours',
      });
      expect(decoded.thresholdDays, 30);
      expect(decoded.beforeThreshold, HomeworkDeadlineFormat.daysAndHours);
      expect(decoded.afterThreshold, HomeworkDeadlineFormat.hours);
    });
  });
}
