#ifndef RUNNER_NOTICE_TOAST_H_
#define RUNNER_NOTICE_TOAST_H_

#include <windows.h>  // ⚠ 必须在 shellapi.h **之前**（它依赖 windows.h 里的基础定义，
// 反过来会得到一串 "NOTIFYICONDATAW / NIF_ICON 未声明的标识符"）

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <memory>
#include <optional>
#include <string>

// 学习通消息推送的**桌面侧投递件**：托盘图标 + 气泡通知（Windows）。
//
// 为什么不用 `flutter_local_notifications` 的 Windows 实现：它的原生 `initialize()`
// 要写注册表 `HKCU\Software\Classes\AppUserModelId\<aumid>` 并
// `CoRegisterClassObject` 注册一个本地 COM 激活器（见插件 `src/plugin.cpp`）——
// 本仓实测**两种失败形态**：沙箱拦注册表写入时整个进程 `abort`（2026-10-07，见
// AGENTS.md §1.3），放开写入后卡死在下一步（2026-10-11 探针：`init()` 永不返回、
// 窗口永远不出现）。所以桌面这条路由**自研原生桥**承担（本仓家法：能用自研原生桥
// 解决的就不加依赖），代价是不走 Windows 通知中心、也没有 AUMID 注册。
//
// 形态 = `Shell_NotifyIcon(NIM_ADD)` 的托盘图标 + `NIF_INFO` 气泡：
// - 无需 AUMID / 快捷方式 / COM 注册，**未打包的 Win32 应用**直接可用；
// - Win10/11 上系统把气泡渲染成通知横幅并留在「通知中心」；
// - 图标在「学习通推送」开着时存在（与 Android 的常驻通知语义接近），
//   点图标 = 把窗口拉到前台并让 Dart 跳到学习通页。
//
// 通道 `smarter_jxufe/notice_toast`：
//   Dart → 原生：`configure{enabled, tooltip}`（增删托盘图标）/ `notify{id, title, body}`
//   原生 → Dart：`clicked`（用户点了托盘图标）
class NoticeToast {
 public:
  NoticeToast(HWND top_level, flutter::BinaryMessenger* messenger);
  ~NoticeToast();

  NoticeToast(const NoticeToast&) = delete;
  NoticeToast& operator=(const NoticeToast&) = delete;

  // 顶层窗口消息钩子。返回 nullopt = 「本类不管，继续走默认处理」。
  std::optional<LRESULT> HandleMessage(HWND window,
                                       UINT message,
                                       WPARAM wparam,
                                       LPARAM lparam);

 private:
  void OnMethodCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                        result);

  // 加/删托盘图标（幂等）。返回「调用之后图标是否在托盘上」。
  bool EnsureIcon();
  void RemoveIcon();

  // 弹一条气泡（图标不在托盘上时返回 false：气泡依附于图标，没图标就没有气泡）。
  bool ShowBalloon(const std::wstring& title, const std::wstring& body);

  void Notify(const char* method, const flutter::EncodableValue& value);
  void ActivateWindow();

  HWND top_level_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // ⚠ 整份结构体要留着：NIM_MODIFY 只带 NIF_INFO 时，其余字段（HWND / uID /
  // 回调消息）必须与 NIM_ADD 那次一致，系统才认得出是同一个图标。
  NOTIFYICONDATAW icon_{};
  bool icon_added_ = false;
  std::wstring tooltip_ = L"智慧er江财";
};

#endif  // RUNNER_NOTICE_TOAST_H_
