import 'package:flutter_test/flutter_test.dart';
import 'package:smarter_jxufe/cli/commands/selection_result_human.dart';
import 'package:smarter_jxufe/features/ims/course_selection/domain/selection_models.dart';

void main() {
  test('human selection result uses shared labels and only reports drop state', () {
    const result = SelectionResult(
      termLabel: '2026-2027学年第一学期',
      totalCredits: 2.5,
      totalCount: 1,
      creditLimit: 26,
      categoryCredits: {'已选': 2.5},
      courses: [
        SelectedCourse(
          name: '示例课程',
          cells: [],
          courseCode: 'EX001',
          credits: 2.5,
          teacher: '教师甲',
          status: '选中',
          classCode: 'EX001-01',
          timePlace: '周一 1-2 节 · 教学楼',
          itemCode: 'EX001-01',
        ),
      ],
    );

    final plain = selectionResultHuman(result);
    expect(plain, contains('已选学分：2.5'));
    expect(plain, contains('已选 2.5 学分'));
    expect(plain, contains('示例课程\n  EX001 · 2.5 学分 · 教师甲 · 选中'));
    expect(plain, isNot(contains('退选入口')));

    final withDropState = selectionResultHuman(
      result,
      dropWindow: SelectionDropWindowState.open,
    );
    expect(withDropState, contains('退选入口可用；提交前仍会重新核对'));
  });

  test('empty result uses the GUI empty-state wording', () {
    expect(
      selectionResultHuman(SelectionResult.empty),
      SelectionResult.emptyMessage,
    );
  });
}
