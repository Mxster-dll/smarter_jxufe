/// Flutter-free description of a model-callable function.
library;

/// 工具名 → 给用户看的中文动作说明，GUI 和 CLI 共用。
const Map<String, String> kAiToolLabels = {
  'search_rules': '检索规章制度',
  'read_rule': '查规章原文',
  'get_my_schedule': '查我的课表',
  'find_free_time': '算无课时间',
  'query_timetable': '查课表',
  'get_grades': '查成绩',
  'get_score_estimate': '查分数估计',
  'get_deadlines': '查截止日期',
  'get_curriculum': '查培养方案',
  'get_graduation_credits': '查毕业学分',
  'get_volunteer_hours': '查志愿时长',
  'get_zongce': '查综测',
  'list_materials': '查材料库',
  'get_school_calendar': '查校历',
  'get_energy': '查电费网费',
  'get_student_info': '查学籍信息',
  'get_app_settings': '读设置',
  'update_app_setting': '修改设置',
  'open_page': '准备页面入口',
};

String aiToolLabel(String name) => kAiToolLabels[name] ?? name;

class AiToolSpec {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  const AiToolSpec({
    required this.name,
    required this.description,
    this.parameters = const {'type': 'object', 'properties': <String, dynamic>{}},
  });

  Map<String, dynamic> toWire() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };

  @override
  String toString() => 'AiToolSpec($name)';
}
