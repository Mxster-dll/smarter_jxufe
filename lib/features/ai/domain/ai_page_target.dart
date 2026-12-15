import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/home/domain/home_service_ids.dart';

const aiOpenPageSpec = AiToolSpec(
  name: 'open_page',
  description: '按首页服务名称为用户建议一个入口，例如成绩、课表或规章制度。'
      '只提供建议，不会打开页面、执行命令或改变数据。',
  parameters: {
    'type': 'object',
    'properties': {
      'page': {'type': 'string', 'description': '首页服务名称，如「成绩」'},
    },
    'required': ['page'],
  },
);

/// Exact titles win; a partial title is only a target if it is unambiguous.
List<HomeServiceId> aiPageMatches(String input) {
  final query = input.trim();
  if (query.isEmpty) return const [];
  for (final service in HomeServiceId.values) {
    if (service.title == query) return [service];
  }
  return [
    for (final service in HomeServiceId.values)
      if (service.title.contains(query) || query.contains(service.title))
        service,
  ];
}

String aiPageNoTargetMessage(List<HomeServiceId> matches) => matches.isEmpty
    ? '未找到对应的首页服务。'
    : '请指定一个完整服务名称：${matches.map((service) => service.title).join('、')}。';
