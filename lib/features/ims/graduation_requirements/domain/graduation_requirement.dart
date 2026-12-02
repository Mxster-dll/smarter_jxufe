/// 毕业学分要求条目。
class GraduationRequirement {
  /// 序号
  final int index;

  /// 项目名称，如 "2024公共外语选修课"
  final String item;

  /// 学分
  final double credit;

  /// 是否为合计行
  final bool isTotal;

  const GraduationRequirement({
    required this.index,
    required this.item,
    required this.credit,
    this.isTotal = false,
  });

  Map<String, Object> toJson() => {
    'index': index,
    'item': item,
    'credit': credit,
    'isTotal': isTotal,
  };

  static GraduationRequirement fromJson(Object? json) {
    if (json case {
      'index': int index,
      'item': String item,
      'credit': num credit,
      'isTotal': bool isTotal,
    } when item.trim().isNotEmpty && credit.isFinite && credit >= 0) {
      return GraduationRequirement(
        index: index, item: item, credit: credit.toDouble(), isTotal: isTotal,
      );
    }
    throw const FormatException('无效的毕业学分要求条目');
  }
}
