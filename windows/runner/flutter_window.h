#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"
#include "tray_icon.h"
#include "window_chrome.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // 系统托盘里的那枚图标（常显）：右键菜单 / 点 ✕ 收进托盘 / 气泡通知。
  // 口径见 `docs/agents/57-系统托盘.md`。
  std::unique_ptr<TrayIcon> tray_;

  // 自绘标题栏的原生侧（隐藏系统标题栏 + 三键命中测试 + 拖动 / 贴靠 / 缩放）。
  // 口径见 `docs/agents/43-桌面窗口标题栏（隐藏系统标题栏·自绘三键·贴靠）.md`。
  std::unique_ptr<WindowChrome> chrome_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
