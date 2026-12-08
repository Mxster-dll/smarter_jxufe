/// 首页作业截止倒计时显示设置。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/features/home/data/homework_deadline_prefs.dart';

class SettingsHomeworkDeadlineCard extends ConsumerWidget {
  const SettingsHomeworkDeadlineCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(homeworkDeadlinePrefsProvider);
    final prefs = store.value;
    final style = Theme.of(context).textTheme.bodyMedium;
    return AppCard(
      elevation: 0,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('首页作业卡的距截止时间显示格式', style: style),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: Text('阈值（天）')),
                DropdownButton<int>(
                  key: const Key('homeworkDeadlineThreshold'),
                  value: prefs.thresholdDays,
                  items: [
                    for (var days = kHomeworkDeadlineMinDays;
                        days <= kHomeworkDeadlineMaxDays;
                        days++)
                      DropdownMenuItem(
                        value: days,
                        child: Text(homeworkDeadlineDaysLabel(days)),
                      ),
                  ],
                  onChanged: (days) {
                    if (days != null) {
                      unawaited(store.save(prefs.copyWith(thresholdDays: days)));
                    }
                  },
                ),
              ],
            ),
            _formatDropdown(
              label: '阈值前',
              key: const Key('homeworkDeadlineBeforeFormat'),
              value: prefs.beforeThreshold,
              onChanged: (format) {
                if (format != null) {
                  unawaited(store.save(prefs.copyWith(beforeThreshold: format)));
                }
              },
            ),
            _formatDropdown(
              label: '超过阈值后',
              key: const Key('homeworkDeadlineAfterFormat'),
              value: prefs.afterThreshold,
              onChanged: (format) {
                if (format != null) {
                  unawaited(store.save(prefs.copyWith(afterThreshold: format)));
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _formatDropdown({
    required String label,
    required Key key,
    required HomeworkDeadlineFormat value,
    required ValueChanged<HomeworkDeadlineFormat?> onChanged,
  }) => Row(
    children: [
      Expanded(child: Text(label)),
      DropdownButton<HomeworkDeadlineFormat>(
        key: key,
        value: value,
        items: [
          for (final format in HomeworkDeadlineFormat.values)
            DropdownMenuItem(value: format, child: Text(format.label)),
        ],
        onChanged: onChanged,
      ),
    ],
  );
}
