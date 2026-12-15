/// The teaching-class form shared by the GUI and the CLI. A displayed open
/// window is not authorization to submit; the write flow rechecks eligibility.
abstract final class SelectionForm {
  static const classLabel = '上课班号';
  static const buyBookLabel = '购买教材';
  static const buyBookChoices = {true: '是', false: '否'};
  static const retakeLabel = '重修';
  static const recommendSelectionLabel = '允许调剂';
  static const allowTimeConflictLabel = '允许时间冲突';
  static const submitLabel = '提交选课';
  static const windowClosedLabel = '不在选课时间';

  static String actionLabel({required bool windowOpen}) =>
      windowOpen ? submitLabel : windowClosedLabel;
}
