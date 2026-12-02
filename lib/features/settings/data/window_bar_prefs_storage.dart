/// Shared storage contract for the desktop window and tray preferences.
library;

enum WindowButtonsStyle { windows, mac }

const windowBarPrefsBoxName = 'windowBarPrefs';
const windowButtonsStyleKey = 'buttonsStyle';
const windowSwapSidesKey = 'swapSides';
const windowCloseToTrayKey = 'closeToTray';

WindowButtonsStyle? windowButtonsStyleFromName(String? name) =>
    WindowButtonsStyle.values.where((style) => style.name == name).firstOrNull;

/// macOS 三键默认在左、Windows 默认在右；交换选项翻转各自的默认位置。
bool windowButtonsOnLeft({
  required WindowButtonsStyle style,
  required bool swapSides,
}) => style == WindowButtonsStyle.mac ? !swapSides : swapSides;

({WindowButtonsStyle style, bool swapSides, bool closeToTray}) readWindowBarPrefs(
  String? Function(String key) get, {
  WindowButtonsStyle fallbackStyle = WindowButtonsStyle.windows,
}) => (
  style: windowButtonsStyleFromName(get(windowButtonsStyleKey)) ?? fallbackStyle,
  swapSides: get(windowSwapSidesKey) == 'true',
  // 老版本没有这个键；只有明确保存的 false 才关闭托盘行为。
  closeToTray: get(windowCloseToTrayKey) != 'false',
);
