import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smarter_jxufe/design/app_card.dart';
import 'package:smarter_jxufe/design/app_theme.dart';
import 'package:smarter_jxufe/design/section_title.dart';
import 'package:smarter_jxufe/features/library_edu/data/providers/tsgxs_providers.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_grade_display.dart';
import 'package:smarter_jxufe/features/library_edu/domain/tsgxs_models.dart';
import 'package:smarter_jxufe/design/app_states.dart';

/// 我的成绩:本次成绩与考试记录。
class TsgxsGradeScreen extends ConsumerWidget {
  const TsgxsGradeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final async = ref.watch(tsgxsGradesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text(TsgxsGradeDisplay.title),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.invalidate(tsgxsGradesProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: async.when(
        loading: () => const AppLoadingState(),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '$e',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.error),
            ),
          ),
        ),
        data: (report) {
          final display = TsgxsGradeDisplay(report);
          if (display.emptyMessage case final message?) {
            return Center(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              appSectionTitle(
                context,
                text: TsgxsGradeDisplay.currentTitle,
                icon: Icons.military_tech_outlined,
              ),
              const SizedBox(height: 10),
              if (report.current case final grade?)
                _gradeTable(context, [grade])
              else if (display.currentEmptyMessage case final message?)
                Text(message),
              if (display.historyTitle case final title?) ...[
                const SizedBox(height: 22),
                appSectionTitle(context, text: title, icon: Icons.history),
                const SizedBox(height: 10),
                _gradeTable(context, report.history),
              ],
              const SizedBox(height: 18),
              if (display.notice case final notice?)
                Text(
                  notice,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _gradeTable(BuildContext context, List<TsgxsGrade> grades) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: ShapeDecoration(
        shape: appCardShape(context),
        color: scheme.surface,
      ),
      child: Column(
        children: [
          _row(context, TsgxsGradeDisplay.columns, header: true),
          for (final g in grades) ...[
            Divider(
              height: 1,
              color: AppColors.hairline(context, 0.5),
            ),
            _row(context, TsgxsGradeDisplay.cells(g)),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, List<String> cells, {bool header = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: i == 0 ? 4 : 3,
              child: Text(
                cells[i],
                textAlign: i == 0 ? TextAlign.left : TextAlign.center,
                style: TextStyle(
                  fontSize: header ? 12 : 13,
                  fontWeight: header ? FontWeight.w600 : FontWeight.w500,
                  color: header
                      ? scheme.onSurfaceVariant
                      : (i == 2 ? scheme.primary : null),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }

}
