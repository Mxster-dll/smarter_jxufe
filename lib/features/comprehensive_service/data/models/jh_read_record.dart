/// 只有成功查询且无本人记录时才显示；记录为空不代表学分未达标。
const jhReadRecordsEmptyState = (
  title: '学工平台暂无加分记录',
  message: '当前账号在学工平台蛟湖阅读详单中暂无记录。记录为空通常意味着：'
      '① 学分四部分尚未全部完成；② 学院（团总支）尚未完成录入认定；'
      '③ 认定周期未到（学分更新时间为 5 月与 11 月）。'
      '可先看上方「阅读学分」平台的达标进度。',
);

/// 蛟湖阅读考核记录（SSP 平台 read_list.html 一行）。
///
/// 对应学工平台「蛟湖阅读详单」中当前学生本人的一条记录。
class JhReadRecord {
  /// 序号
  final String index;

  /// 学号
  final String studentId;

  /// 姓名
  final String name;

  /// 学院
  final String college;

  /// 班级
  final String className;

  /// 加分项名称（通常为「蛟湖阅读学分」）
  final String bonusName;

  /// 是否完成入馆学习（是/否，可为空表示未录入）
  final String entryLearning;

  /// 借阅数量是否合格（是/否，可为空表示未录入）
  final String borrowQualified;

  /// 学分
  final String credit;

  /// 详单查看 id（read_detail.html?id=），空表示无可查看详情
  final String detailId;

  /// 学工平台已生成详单；前端只需知道是否存在，无需暴露内部 ID。
  bool get hasDetail => detailId.isNotEmpty;

  String get bonusLabel => bonusName.isEmpty ? '蛟湖阅读' : bonusName;
  String get entryLearningLabel => _statusLabel(entryLearning);
  String get borrowQualifiedLabel => _statusLabel(borrowQualified);

  static String _statusLabel(String value) => value.isEmpty ? '未录入' : value;

  const JhReadRecord({
    required this.index,
    required this.studentId,
    required this.name,
    required this.college,
    required this.className,
    required this.bonusName,
    required this.entryLearning,
    required this.borrowQualified,
    required this.credit,
    required this.detailId,
  });
}
