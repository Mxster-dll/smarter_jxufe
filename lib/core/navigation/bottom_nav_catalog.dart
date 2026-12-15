/// Shared bottom navigation catalog; Flutter attaches icons separately.
library;

/// Whether a stored bottom navigation configuration can be used at runtime.
enum BottomNavAvailability {
  disabled('底部导航栏目前停用，已保存的配置暂不生效。'),
  narrowWindow('底部导航栏仅在窄窗口且主页未使用侧栏布局时显示。');

  const BottomNavAvailability(this.description);

  final String description;
}

/// Retain preferences while the sidebar-based menu replaces the bottom bar.
const bottomNavAvailability = BottomNavAvailability.disabled;

/// 一条目标怎么落地。
enum BottomNavKind {
  /// 走跳转缝的服务页（`lib/core/navigation/service_nav.dart`）：点击 = `openServiceScreenById`。
  service('服务页'),

  /// 不走跳转缝的一次性动作（AI 对话页这类不在缝里注册的页面）：
  /// 实现由 `lib/main.dart` 注入（`openBottomNavAction`）。
  action('动作');

  const BottomNavKind(this.label);

  final String label;
}

/// 两侧圆钮的槽位（用户：「左圆钮是 ai 功能…右圆钮为设置…无项时隐藏不显示」）。
enum BottomNavSide {
  left('左侧圆钮'),
  right('右侧圆钮');

  const BottomNavSide(this.label);

  final String label;
}

/// 一条候选目标。
enum BottomNavDestination {
  home('home', '主页'),
  grades('grades', '成绩'),
  ehall('ehall', '智慧江财'),
  schedule('schedule', '课表'),
  materials('materials', '材料库'),
  studentInfo('studentInfo', '我的'),
  ai('ai', 'AI助手', kind: BottomNavKind.action, defaultSide: BottomNavSide.left),
  settings('settings', '设置', defaultSide: BottomNavSide.right);

  const BottomNavDestination(
    this.id,
    this.label, {
    this.kind = BottomNavKind.service,
    this.defaultSide,
  });

  /// 落盘用的稳定标识（**改名不许改它**，否则用户已选的配置会丢）。
  final String id;

  /// 胶囊里那一行小字 / 设置页选择器里的名字。
  final String label;

  final BottomNavKind kind;

  /// 默认落在哪颗圆钮上（null = 默认在中心导航条里）。
  ///
  /// 也区分中心选择器与专供两侧选择的项；不限制已有配置的落盘位置。
  final BottomNavSide? defaultSide;
}

/// all 候选目标（顺序 = 设置页选择器里的顺序）。
///
/// ⚠ 与 `features/home/presentation/home_service_catalog.dart`（32 条首页磁贴）**不是
/// 一张表**：那张表是「首页能进的所有服务」，这里是「够格放到底栏的少数几个」。
/// 判据 = 高频 + 能独立成页（底栏最多 6 项，塞满反而难用）。
const kBottomNavDestinations = BottomNavDestination.values;

/// 中心导航条选择器的候选项；两侧圆钮各使用完整目录。
Iterable<BottomNavDestination> get bottomNavCenterOptions =>
    kBottomNavDestinations.where((d) => d.defaultSide == null);

/// 中心导航条最多几项（用户：「加起来至多 6 项」）。
const int kBottomNavMaxItems = 6;

/// 按 id 取一条（未登记返回 null）。
BottomNavDestination? bottomNavDestinationById(String id) {
  for (final d in kBottomNavDestinations) {
    if (d.id == id) return d;
  }
  return null;
}

/// 默认的中心导航条（用户 2026-10-11 指定：主页 / 成绩 / 智慧江财）。
List<String> get kBottomNavDefaultItems => <String>[
  BottomNavDestination.home.id,
  BottomNavDestination.grades.id,
  BottomNavDestination.ehall.id,
];

/// 默认落在那颗圆钮上的 id（没有则 null = 默认不显示）。
String? kBottomNavDefaultSide(BottomNavSide side) {
  for (final d in kBottomNavDestinations) {
    if (d.defaultSide == side) return d.id;
  }
  return null;
}
