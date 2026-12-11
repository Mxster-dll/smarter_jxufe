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

/// GUI 和 CLI 共用的三键风格标题。
String windowButtonsStyleLabel(WindowButtonsStyle style) => switch (style) {
  WindowButtonsStyle.windows => 'Windows 风格',
  WindowButtonsStyle.mac => 'macOS 风格',
};

/// GUI 和 CLI 共用的三键风格说明。
String windowButtonsStyleDescription(WindowButtonsStyle style) =>
    switch (style) {
      WindowButtonsStyle.windows => '右上角三个矩形按钮，悬停高亮、关闭键变红',
      WindowButtonsStyle.mac => '三个圆形指示灯（红 / 黄 / 绿），默认排在左边',
    };

({WindowButtonsStyle style, bool swapSides, bool closeToTray}) readWindowBarPrefs(
  String? Function(String key) get, {
  WindowButtonsStyle fallbackStyle = WindowButtonsStyle.windows,
}) => (
  style: windowButtonsStyleFromName(get(windowButtonsStyleKey)) ?? fallbackStyle,
  swapSides: get(windowSwapSidesKey) == 'true',
  // 老版本没有这个键；只有明确保存的 false 才关闭托盘行为。
  closeToTray: get(windowCloseToTrayKey) != 'false',
);
