/// 设置页的分节口径。
///
/// 用户 2026-09-16 裁定：「标题栏右上角永远显示一个设置按钮，只不过在主页点进去，
/// 直接进设置页，在不同的页面进入，也是进设置页，但是只显示此部分的设置项」。
///
/// 页面通过 `paneAppBar(context, …, settingsSections: [SettingsSection.calendar])`
/// 声明本页相关的节；**空列表 = 完整设置页**（主页、以及没有对应设置节的页面）。
/// 枚举顺序 = 完整设置页里的分节顺序，`label` 同时用作「只显示本节」时的页面标题。
library;

enum SettingsSection {
  appearance('外观'),

  /// 内置 AI 助手（OpenAI 兼容接口、API Key、悬浮球开关）—— 见 `features/ai/`。
  aiAssistant('AI助手'),
  campus('校区'),
  scope('生效范围'),
  homeLayout('主页布局'),

  /// 底部导航栏（窄屏那条悬浮胶囊 + 左右两颗圆钮）—— 2026-10-11 立，
  /// 见 `docs/agents/47-移动端底部导航栏（悬浮毛玻璃胶囊）.md`。
  ///
  /// ⚠ 紧挨「主页布局」：两者都是「导航长什么样」，分开会让用户以为要翻两页找。
  bottomNav('底部导航'),

  calendar('校历'),
  /// 课表显示（周六 / 周日）——课表页齿轮进本节（用户 2026-09-17 要求）。
  schedule('课表'),

  /// 课前提醒（上课前 X 分钟起的常驻通知）——2026-09-22 立，见
  /// `docs/agents/35-上课提醒（课前常驻通知）.md`。
  classReminder('上课提醒'),
  libraryEdu('入馆教育'),
  platformGuid('平台标识'),
  liveClass('上课实况窗'),
  imsSession('教务会话'),

  /// 公共查询（找空闲教室 / 找无课时间）的默认值入口 —— 默认教学楼在这里设。
  publicQuery('公共查询'),
  cloudSync('云同步'),
  homeWidget('桌面小组件'),

  /// 学习通消息推送（后台每 15 分钟轮询通知收件箱 → 系统通知）—— 2026-10-11 立，
  /// 见 `docs/agents/46-学习通消息推送（后台轮询·本地通知）.md`。
  /// ⚠ 新成员**只能追加在末尾**：`test/ai_ui_test.dart` 钉着前两个成员的位置。
  chaoxingNotice('学习通推送'),

  /// 通知与预警（电费余量 / 网费计费周期 / 出成绩了）—— 2026-10-11 立，
  /// 见 `docs/agents/51-四类通知与预警.md`（用户 ⑦ 的 7.1/7.2/7.3）。
  alerts('通知与预警'),
  homeworkDeadline('作业截止显示');

  const SettingsSection(this.label);

  /// 该节的标题（与设置页里 `geCardTitle` 的文本一致）。
  final String label;

  /// Stable ID for the Windows host and offline CLI discovery.
  String get desktopPageId => 'settings${name[0].toUpperCase()}${name.substring(1)}';
}
