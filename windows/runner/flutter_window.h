#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "notice_toast.h"
#include "win32_window.h"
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

  // 自绘标题栏的原生侧（隐藏系统标题栏 + 三键命中测试 + 拖动 / 贴靠 / 缩放）。
  // 口径见 `docs/agents/42-….md`。
  std::unique_ptr<WindowChrome> chrome_;

  // 学习通消息推送的桌面投递件（托盘图标 + 气泡通知）。
  // 口径见 `docs/agents/46-学习通消息推送（后台轮询·本地通知）.md`。
  std::unique_ptr<NoticeToast> toast_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
