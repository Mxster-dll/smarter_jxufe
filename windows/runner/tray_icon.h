#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <windows.h>  // ⚠ 必须在 shellapi.h **之前**（它依赖 windows.h 里的基础定义，
// 反过来会得到一串 "NOTIFYICONDATAW / NIF_ICON 未声明的标识符"）

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <memory>
#include <optional>
#include <string>

// 应用在**系统托盘**里的那枚图标 —— 原生侧唯一实现（Windows）。
//
// 用户 2026-11-07 立项（原话：「我希望应用可以在系统托盘显示」），同日拍板：
//   ① 图标**常显**（应用一启动就在，与「学习通推送 / 通知与预警」两个开关**解耦**）；
//   ② ✕ 的行为做成设置项（`closeToTray`，默认 = 收进托盘后台继续跑）；
//   ③ 最小化**不收托盘**（保持系统正常最小化到任务栏）；
//   ④ 右键菜单 = 显示主窗口 / 隐藏到托盘 / 退出；
//   ⑤ 左键单击、双击都只是「还原并置前」，**不再**顺带跳学习通页；跳页改由
//      「点气泡」（`NIN_BALLOONUSERCLICK`）触发。
//
// 前身 = `notice_toast.{h,cpp}`（2026-10-11 立的「学习通推送」托盘气泡）。那版把
// 图标当成「推送开着」的可见指示 —— 开关注销时图标就消失，而气泡依附于图标；两个
// 功能（学习通 §46 / 通知与预警 §51）还为此在 Dart 侧搞了一套租约。托盘变成常显
// 之后，「谁拥有图标」这个问题消失了，于是图标与气泡归一到本类一个 owner。
//
// 形态 = `Shell_NotifyIcon(NIM_ADD)` 的托盘图标 + `NIF_INFO` 气泡：
// - 无需 AUMID / 快捷方式 / COM 注册，**未打包的 Win32 应用**直接可用
//   （这是 `flutter_local_notifications` 走不通之后的绕法，见 docs/agents/46）；
// - Win10/11 上系统把气泡渲染成通知横幅并留在「通知中心」；
// - 图标跟着进程活：进程退出由析构里的 `NIM_DELETE` 摘掉，不留幽灵图标。
//
// 通道 `smarter_jxufe/tray`（Dart 侧 = `lib/core/desktop/tray_bridge.dart`）：
//   Dart → 原生：`setCloseToTray{enabled}`（✕ 收回托盘还是退出）/ `notify{title,body,route}`
//   原生 → Dart：`balloonClicked{route}`（用户点了气泡，窗口已被拉到前台）
//
// ⚠ 别在 Flutter 视图子窗口上装这些消息：托盘回调（`WM_APP + 21`）、`WM_CLOSE`
// 都发到**顶层窗口**（本类构造时拿到的 `top_level`），与 `window_chrome` 同款。
class TrayIcon {
 public:
  TrayIcon(HWND top_level, flutter::BinaryMessenger* messenger);
  ~TrayIcon();

  TrayIcon(const TrayIcon&) = delete;
  TrayIcon& operator=(const TrayIcon&) = delete;

  // 顶层窗口消息钩子。返回 nullopt = 「本类不管，继续走默认处理」。
  std::optional<LRESULT> HandleMessage(HWND window,
                                       UINT message,
                                       WPARAM wparam,
                                       LPARAM lparam);

 private:
  void OnMethodCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                        result);

  // 加/删图标（幂等）。返回「调用之后图标是否在托盘上」。
  bool EnsureIcon();
  void RemoveIcon();

  // 提示语（悬停时显示）：默认 = 应用名。
  void SetTooltip(const std::wstring& text);

  // 弹一条气泡。图标不在托盘上时返回 false（气泡依附于图标）。
  // [route] 留给「点气泡之后跳哪一页」（Dart 侧的路由 id，空 = 只把窗口拉起来）。
  bool ShowBalloon(const std::wstring& title,
                   const std::wstring& body,
                   const std::string& route);

  // 还原 / 置前（托盘单击、双击、气泡点击、菜单「显示主窗口」共用一条）。
  void ShowFromTray();

  // 藏到托盘：Windows 关掉窗口但仍然在跑（设置项 `closeToTray` 打开时 ✕ 走这里）。
  void HideToTray();

  // 右键菜单（显示 / 隐藏 / 退出）。
  void ShowContextMenu();

  // 真退出：置 `quitting_` 之后再走一次 `WM_CLOSE` —— 那时拦截逻辑不再生效，
  // 于是回到系统默认路径（DestroyWindow → WM_DESTROY → 退出消息循环）。
  void Quit();

  void Notify(const char* method, const flutter::EncodableValue& value);

  HWND top_level_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // ⚠ 整份结构体要留着：NIM_MODIFY 只带 NIF_INFO 时，其余字段（HWND / uID /
  // 回调消息）必须与 NIM_ADD 那次一致，系统才认得出是同一个图标。
  NOTIFYICONDATAW icon_{};
  bool icon_added_ = false;

  // ✕ 是否收进托盘（Dart 侧设置项 `closeToTray` 推下来；默认 true）。
  bool close_to_tray_ = true;

  // 「这次是用户主动退出」—— 菜单里点退出时置上，好让 `WM_CLOSE` 放行。
  bool quitting_ = false;

  // 「已收进托盘」的提示只在本次进程内弹一次（Windows 惯例）。
  bool hide_hint_shown_ = false;

  std::wstring tooltip_ = L"智慧er江财";

  // 气泡的跳转目标（`notify` 时记下，点气泡时回给 Dart）。
  std::string balloon_route_;

  // Explorer 重启（`TaskbarCreated`）之后重新挂图标：系统广播的自定义消息号。
  UINT taskbar_created_message_ = 0;
};

#endif  // RUNNER_TRAY_ICON_H_
