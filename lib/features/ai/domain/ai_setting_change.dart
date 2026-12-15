/// Shared AI setting vocabulary and confirmation text. Does not read or write.
library;

import 'package:smarter_jxufe/features/ai/domain/ai_config.dart';
import 'package:smarter_jxufe/features/ai/domain/ai_tool_spec.dart';
import 'package:smarter_jxufe/features/campus_address/domain/my_campus.dart';
import 'package:smarter_jxufe/features/home/domain/home_layout.dart';

enum AiSettingKey {
  themeMode('theme_mode'),
  homeLayout('home_layout'),
  myCampus('my_campus'),
  floatingBall('ai_floating_ball'),
  maxToolRounds('ai_max_tool_rounds');

  const AiSettingKey(this.wireName);
  final String wireName;
}

const aiSettingChangeToolName = 'update_app_setting';

AiToolSpec aiSettingChangeSpec({required bool proposalOnly}) => AiToolSpec(
  name: aiSettingChangeToolName,
  description: '仅在用户明确要求修改 App 设置时调用。'
      '${proposalOnly ? '只生成待确认的提案，不写入设置。' : '弹出确认框；用户拒绝时不会修改。'}',
  parameters: {
    'type': 'object',
    'properties': {
      'key': {
        'type': 'string',
        'enum': [for (final key in AiSettingKey.values) key.wireName],
        'description': '要改的设置项：theme_mode=外观；home_layout=主页布局；'
            'my_campus=我的校区；ai_floating_ball=AI 悬浮球开关；'
            'ai_max_tool_rounds=AI 工具轮次上限',
      },
      'value': {
        'type': 'string',
        'description': '目标值：theme_mode: system/light/dark；home_layout: grid/sidebar；'
            'my_campus: jiaoqiao/qingshan/mailu/fenglin/none；'
            'ai_floating_ball: true/false；'
            'ai_max_tool_rounds: $kAiMinToolRounds~$kAiMaxToolRoundsLimit',
      },
    },
    'required': ['key', 'value'],
  },
);

class AiSettingChange {
  const AiSettingChange._(this.key, this.value, this.title, this.detail, this.after);

  final AiSettingKey key;
  final String value;
  final String title;
  final String detail;
  final String after;

  static AiSettingChange parse(String rawKey, String rawValue) {
    final key = AiSettingKey.values
        .where((key) => key.wireName == rawKey.trim().toLowerCase()).firstOrNull;
    if (key == null) {
      throw FormatException('不认识的设置项。只支持 '
          '${AiSettingKey.values.map((key) => key.wireName).join(' / ')}。');
    }
    final raw = rawValue.trim();
    final value = raw.toLowerCase();
    switch (key) {
      case AiSettingKey.themeMode:
        final mode = switch (value) {
          'system' || '跟随系统' || '自动' => 'system',
          'light' || '浅色' || '亮色' => 'light',
          'dark' || '深色' || '暗色' => 'dark',
          _ => throw const FormatException('value 只能是 system / light / dark。'),
        };
        final label = aiThemeModeNameLabel(mode);
        return AiSettingChange._(key, mode, '切换外观模式',
            '把「外观」改成「$label」', '现在外观为「$label」。');
      case AiSettingKey.homeLayout:
        final layout = switch (value) {
          'grid' || '宫格' || '宫格视图' => HomeLayout.grid,
          'sidebar' || '侧栏' || '左侧导航栏' => HomeLayout.sidebar,
          _ => throw const FormatException('value 只能是 grid（宫格）或 sidebar（左侧导航栏）。'),
        };
        final note = layout == HomeLayout.sidebar ? '（仅电脑端宽窗口生效，手机端仍是宫格）' : '';
        return AiSettingChange._(key, layout.name, '切换主页布局',
            '把「主页布局」改成「${layout.label}」$note', '主页布局现在为「${layout.label}」。');
      case AiSettingKey.myCampus:
        final unset = value == 'none' || value == '未设置';
        final campus = MyCampus.fromName(value);
        if (campus == null && !unset) {
          throw const FormatException('value 只能是 jiaoqiao / qingshan / mailu / fenglin / none。');
        }
        final name = campus?.label ?? '未设置';
        return AiSettingChange._(key, campus?.name ?? 'none', '修改「我的校区」',
            '把「我的校区」设为「$name」', '我的校区现在是「$name」。');
      case AiSettingKey.floatingBall:
        final on = switch (value) {
          'true' || '1' || 'yes' || 'on' || '开' || '开启' => true,
          'false' || '0' || 'no' || 'off' || '关' || '关闭' => false,
          _ => throw const FormatException('value 只能是 true 或 false。'),
        };
        final action = on ? '开启' : '关闭';
        return AiSettingChange._(key, on.toString(), '$action AI 悬浮球',
            '把 AI 助手的全局悬浮球${on ? '打开' : '关掉'}', 'AI 悬浮球已$action。');
      case AiSettingKey.maxToolRounds:
        final rounds = int.tryParse(raw, radix: 10);
        if (rounds == null || rounds < kAiMinToolRounds || rounds > kAiMaxToolRoundsLimit) {
          throw const FormatException('value 要填 $kAiMinToolRounds~$kAiMaxToolRoundsLimit 之间的整数。');
        }
        return AiSettingChange._(key, rounds.toString(), '调整 AI 工具调用轮次',
            '把「一次提问最多几轮工具调用」设为 $rounds', '工具轮次上限已设为 $rounds。');
    }
  }
}

String aiThemeModeNameLabel(String mode) => switch (mode) {
  'light' => '浅色',
  'dark' => '深色',
  _ => '跟随系统',
};
