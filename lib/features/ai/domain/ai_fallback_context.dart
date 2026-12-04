/// Shared selection of campus data for models without function calling.
library;

const aiFallbackContext = <({String tool, Map<String, dynamic> args, String label})>[
  (tool: 'get_student_info', args: {}, label: '学籍'),
  (tool: 'get_my_schedule', args: {'scope': 'week'}, label: '本周课表'),
  (tool: 'get_deadlines', args: {'days': 30}, label: '近期截止日期'),
  (tool: 'get_grades', args: {'sort': 'score_desc'}, label: '成绩'),
  (tool: 'get_zongce', args: {}, label: '综测'),
];
