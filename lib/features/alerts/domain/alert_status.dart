import 'alert_prefs.dart';
import 'alert_state.dart';

/// 当前开关优先于历史检查。调用方负责按账号筛选账本。
({String code, String text, int intervalMinutes}) alertStatus({
  required AlertPrefs prefs,
  required AlertState state,
  required bool background,
}) {
  const interval = alertDesktopIntervalMinutes;
  final where = background ? '后台' : '本应用运行期间';
  if (!prefs.anyEnabled) {
    return (
      code: 'disabled',
      text: '开关都关着 —— 打开后会在$where定时检查。',
      intervalMinutes: interval,
    );
  }
  final last = state.lastCheckAt;
  if (last == null) {
    return (
      code: 'not_checked',
      text: '还没检查过：$where每 $interval 分钟检查一次（手机端搭现成的桌面小组件那趟）。',
      intervalMinutes: interval,
    );
  }
  String two(int n) => n.toString().padLeft(2, '0');
  final result = state.lastResult.isEmpty ? '检查完成' : state.lastResult;
  return (
    code: 'checked',
    text: '上次检查 ${two(last.hour)}:${two(last.minute)} · $result',
    intervalMinutes: interval,
  );
}
