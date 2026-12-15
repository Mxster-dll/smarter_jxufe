import 'alert_prefs.dart';

typedef AlertPicker<T> = ({String title, String note, List<(T, String)> options});

final AlertPicker<ElectricityAlertMode> alertElectricityModePicker = (
  title: '电费怎么判断',
  note: 'a 最省事；b 需要后台先记几天余量（样本不足会如实说「数据不足」，不硬算）；'
      'c / d 是两者的或 / 与。',
  options: List.unmodifiable([
    for (final mode in ElectricityAlertMode.values) (mode, mode.label),
  ]),
);

String _number(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toString();

final AlertPicker<double> alertElectricityThresholdPicker = (
  title: '余量低于多少度提醒',
  note: '按你宿舍的用电速度自己调（默认 ${_number(alertElectricityDefaultThreshold)} 度）。',
  options: List.unmodifiable([
    for (final value in kAlertElectricityThresholds) (value, '${_number(value)} 度'),
  ]),
);

final AlertPicker<double> alertElectricityDaysPicker = (
  title: '还能用几天时提醒',
  note: '按最近 ${alertElectricityWindow.inDays} 天的线性斜率估算'
      '（默认 ${_number(alertElectricityDefaultDays)} 天）。',
  options: List.unmodifiable([
    for (final value in kAlertElectricityDays) (value, '${_number(value)} 天'),
  ]),
);

final AlertPicker<int> alertNetFeeDaysPicker = (
  title: '距计费周期截止几天时提醒',
  note: '所有套餐都是 30 个日历日，到期日逐月漂移 —— 所以只按「还剩几天」提醒。',
  options: List.unmodifiable([
    for (final value in kAlertNetFeeDays) (value, '还剩 $value 天'),
  ]),
);

/// Static guidance for the two runtimes, not a probe of their current state.
enum AlertRuntimeGuide {
  android('Android', [
    '手机端是**系统后台任务**（搭现成的桌面小组件那趟，约 $alertDesktopIntervalMinutes 分钟一次），'
        '关掉 App 也可能检查；实际触发时间由系统省电策略决定。',
    '电费接口免鉴权，后台直接读你绑定的宿舍；网费 / 成绩要凭据，'
        '平台标识（GUID）与入学年会镜像一份到后台那份快照里'
        '（用户 2026-10-11 拍板的例外，见 §51）。',
    '体测只要学号（登录账号就是体测学号）；志愿时长会用一次'
        '综合管理平台的单点登录换证（手机端不需要多存任何凭据）。',
  ]),
  desktop('桌面', [
    '桌面端**只在 App 运行期间**能检查（纯客户端没有服务端推送），'
        '关掉 App 就收不到。',
    '检查周期约 $alertDesktopIntervalMinutes 分钟，与手机端那趟同频；桌面通知走托盘气泡。',
  ]);

  const AlertRuntimeGuide(this.label, this.guidance);

  final String label;
  final List<String> guidance;
}
