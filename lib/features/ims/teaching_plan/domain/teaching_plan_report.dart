/// Filters for the signed-in student's main teaching plan.
class TeachingPlanQuery {
  const TeachingPlanQuery({
    this.theory = true,
    this.practice = true,
  }) : assert(theory || practice);

  final bool theory;
  final bool practice;

  @override
  bool operator ==(Object other) =>
      other is TeachingPlanQuery &&
      theory == other.theory &&
      practice == other.practice;

  @override
  int get hashCode => Object.hash(theory, practice);
}

class TeachingPlanCell {
  const TeachingPlanCell({
    required this.row,
    required this.column,
    required this.rowSpan,
    required this.columnSpan,
    required this.text,
    required this.isHeader,
  });

  final int row;
  final int column;
  final int rowSpan;
  final int columnSpan;
  final String text;
  final bool isHeader;
}

class TeachingPlanReport {
  TeachingPlanReport({
    required this.rows,
    required this.columns,
    required List<TeachingPlanCell> cells,
  }) : cells = List.unmodifiable(cells);

  final int rows;
  final int columns;
  final List<TeachingPlanCell> cells;

  bool get isEmpty => cells.every((cell) => cell.isHeader || cell.text.isEmpty);

  String? get emptyMessage => rows == 0 || columns == 0 || isEmpty
      ? '教务这张表里没有课程内容 —— 可能是本学年还没有下发教学计划，'
          '或当前筛选下没有匹配的理论 / 实践课程。'
      : null;
}
