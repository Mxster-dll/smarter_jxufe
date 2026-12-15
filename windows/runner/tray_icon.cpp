// 应用在系统托盘里的那枚图标 —— 原生侧唯一实现（Windows）。
// 立项 / 拍板记录与通道契约见 `tray_icon.h` 与 `docs/agents/57-系统托盘.md`。
#include "tray_icon.h"

#include <flutter/standard_method_codec.h>

#include <array>
#include <cwchar>
#include <string>

#include "resource.h"

namespace {

constexpr char kChannelName[] = "smarter_jxufe/tray";

// 托盘回调消息号：WM_APP 段（本工程其余部分一个都没用 WM_APP，见 runner 目录）。
// ⚠ 用**默认的** NOTIFYICON_VERSION（不调 NIM_SETVERSION）：那样 `lparam` 的低字
// 就是鼠标消息（WM_LBUTTONUP 等）；设成版本 4 之后坐标会挪到 `wParam`、低字变成
// NIN_* 事件码，判据就得整套换掉。
constexpr UINT kTrayCallbackMessage = WM_APP + 21;
constexpr UINT kTrayIconId = 1;

// 右键菜单项（`WM_COMMAND` 不走：用 `TPM_RETURNCMD` 直接把命令号收回来）。
constexpr UINT kMenuShow = 1;
constexpr UINT kMenuHide = 2;
constexpr UINT kMenuQuit = 3;

struct TrayMenuItem {
  UINT command;
  const char* id;
  const char* label;
  bool enabled;
  bool is_default;
};

std::array<TrayMenuItem, 3> TrayMenuItems(HWND window) {
  const bool visible = IsWindowVisible(window) != FALSE;
  return {{{kMenuShow, "show", "显示主窗口", !visible, true},
           {kMenuHide, "hide", "隐藏到托盘", visible, false},
           {kMenuQuit, "quit", "退出", true, false}}};
}

// NOTIFYICONDATA 的缓冲区容量（系统定义：标题 64、正文 256 个宽字符）。
constexpr size_t kTitleMax = 63;
constexpr size_t kBodyMax = 255;

// 「已收进托盘」的提示文案（只在本次进程内弹一次）。
constexpr wchar_t kAppName[] = L"智慧er江财";

// 截断式拷贝：`wcsncpy_s` 在超长时会触发断言/置空，这里手动砍到容量内。
void CopyBounded(wchar_t* dest, size_t capacity, const std::wstring& src) {
  const size_t limit = capacity - 1;
  const size_t count = src.size() < limit ? src.size() : limit;
  std::wmemcpy(dest, src.c_str(), count);
  dest[count] = L'\0';
}

std::wstring Utf8ToWide(const std::string& text) {
  if (text.empty()) {
    return std::wstring();
  }
  const int size = MultiByteToWideChar(CP_UTF8, 0, text.c_str(),
                                       static_cast<int>(text.size()), nullptr, 0);
  if (size <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()),
                      wide.data(), size);
  return wide;
}

std::string ReadString(const flutter::EncodableMap& args, const char* key) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return std::string();
  }
  const auto* value = std::get_if<std::string>(&it->second);
  return value == nullptr ? std::string() : *value;
}

// Only publish a GUI-staged receipt inside this process's local mailbox.
// The caller cannot supply a separate source path or replace a destination.
void PublishCloseReceipt(const flutter::EncodableValue* arguments) {
  if (arguments == nullptr) return;
  const auto* args = std::get_if<flutter::EncodableMap>(arguments);
  if (args == nullptr) return;
  const auto path = Utf8ToWide(ReadString(*args, "responsePath"));
  const DWORD capacity = GetEnvironmentVariableW(L"LOCALAPPDATA", nullptr, 0);
  if (capacity == 0) return;
  std::wstring root(capacity, L'\0');
  const DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", root.data(), capacity);
  if (length < 3 || length >= capacity || root[1] != L':' || root[2] != L'\\') return;
  root.resize(length);
  if (root.back() != L'\\') root += L'\\';
  root += L"SmarterJxUFE\\theme-host-v1\\";
  if (path.compare(0, root.size(), root) != 0) return;
  // <sha256>\\<epoch uuid>\\<request uuid>.response
  const auto relative = path.substr(root.size());
  constexpr size_t scope_end = 64;
  constexpr size_t epoch_end = scope_end + 1 + 36;
  constexpr size_t request_end = epoch_end + 1 + 36;
  constexpr auto id_chars = L"0123456789abcdef-";
  if (relative.find_first_not_of(L"0123456789abcdef") != scope_end ||
      relative[scope_end] != L'\\' ||
      relative.find_first_not_of(id_chars, scope_end + 1) != epoch_end ||
      relative[epoch_end] != L'\\' ||
      relative.find_first_not_of(id_chars, epoch_end + 1) != request_end ||
      relative.substr(request_end) != L".response") {
    return;
  }
  const std::wstring target = L"\\\\?\\" + path;
  // If the move fails, the Dart host can still use its normal fallback.
  MoveFileW((target + L".tmp").c_str(), target.c_str());
}

bool ReadBool(const flutter::EncodableMap& args, const char* key,
              bool fallback) {
  const auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) {
    return fallback;
  }
  const auto* value = std::get_if<bool>(&it->second);
  return value == nullptr ? fallback : *value;
}

}  // namespace

TrayIcon::TrayIcon(HWND top_level, flutter::BinaryMessenger* messenger)
    : top_level_(top_level) {
  // Explorer 重启之后系统广播 `TaskbarCreated`：收到就重新 NIM_ADD 一次
  // （否则图标从此消失，直到用户重启应用）。消息号要 `RegisterWindowMessageW` 拿。
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarCreated");
  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, kChannelName,
        &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { OnMethodCall(call, std::move(result)); });
  }
  // 常显：应用一起来就挂图标，不等任何通知开关（用户 2026-11-07 拍板 ①）。
  EnsureIcon();
}

TrayIcon::~TrayIcon() {
  RemoveIcon();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}

// ---------------------------------------------------------------- 托盘图标

bool TrayIcon::EnsureIcon() {
  if (top_level_ == nullptr) {
    return false;
  }
  if (icon_added_) {
    return true;
  }

  icon_ = NOTIFYICONDATAW{};
  icon_.cbSize = sizeof(NOTIFYICONDATAW);
  icon_.hWnd = top_level_;
  icon_.uID = kTrayIconId;
  icon_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  icon_.uCallbackMessage = kTrayCallbackMessage;
  // 用工程自己的应用图标（`resource.h` 的 IDI_APP_ICON，Runner.rc 里那份 ico）。
  icon_.hIcon =
      LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  SetTooltip(tooltip_);

  icon_added_ = Shell_NotifyIconW(NIM_ADD, &icon_) != FALSE;
  return icon_added_;
}

void TrayIcon::RemoveIcon() {
  if (!icon_added_) {
    return;
  }
  // 删图标会连它当前的气泡一起收走（系统行为）—— 进程退出时正好是我们想要的。
  Shell_NotifyIconW(NIM_DELETE, &icon_);
  icon_added_ = false;
}

void TrayIcon::SetTooltip(const std::wstring& text) {
  tooltip_ = text;
  if (text.empty()) {
    return;
  }
  CopyBounded(icon_.szTip, sizeof(icon_.szTip) / sizeof(wchar_t), text);
}

bool TrayIcon::ShowBalloon(const std::wstring& title,
                           const std::wstring& body,
                           const std::string& route) {
  // 记下跳转目标：点气泡时回给 Dart（空 = 只把窗口拉起来）。
  balloon_route_ = route;
  if (!icon_added_) {
    // 气泡依附于托盘图标：没图标时系统直接忽略这次 NIM_MODIFY。
    return false;
  }
  icon_.uFlags = NIF_INFO;
  icon_.dwInfoFlags = NIIF_INFO;
  CopyBounded(icon_.szInfoTitle, kTitleMax + 1, title);
  CopyBounded(icon_.szInfo, kBodyMax + 1, body);
  const bool ok = Shell_NotifyIconW(NIM_MODIFY, &icon_) != FALSE;
  // 下一次调用可能是删图标 / 再弹一条，字段留着不影响（NIM_DELETE 只看 hWnd/uID）。
  icon_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  return ok;
}

// ---------------------------------------------------------------- 显示 / 隐藏

void TrayIcon::ShowFromTray() {
  if (top_level_ == nullptr) {
    return;
  }
  if (IsIconic(top_level_)) {
    ShowWindow(top_level_, SW_RESTORE);
  } else if (!IsWindowVisible(top_level_)) {
    // 唤回托盘隐藏窗口时保留原来的最大化状态。
    ShowWindow(top_level_, IsZoomed(top_level_) ? SW_SHOWMAXIMIZED : SW_SHOW);
  }
  // Windows 对 SetForegroundWindow 有前台锁限制，但「用户刚点了本应用的托盘图标」
  // 属于允许抢前台的场景。
  SetForegroundWindow(top_level_);
}

void TrayIcon::HideToTray() {
  if (top_level_ == nullptr || !IsWindowVisible(top_level_)) {
    return;
  }
  ShowWindow(top_level_, SW_HIDE);
  if (!hide_hint_shown_) {
    // 只在本次进程内提示一次：用户已经知道点 ✕ 会收进托盘之后，每次再弹就是打扰。
    hide_hint_shown_ = true;
    ShowBalloon(kAppName, L"应用已收进托盘，仍在后台运行。单击托盘图标可恢复窗口。",
                std::string());
  }
}

bool TrayIcon::Quit() {
  if (top_level_ == nullptr) {
    return false;
  }
  // 先置标记再走 WM_CLOSE：拦截逻辑看到 `quitting_` 就放行，回到系统默认路径
  // （DefWindowProc → DestroyWindow → WM_DESTROY → 退出消息循环）。
  const bool was_quitting = quitting_;
  quitting_ = true;
  if (PostMessage(top_level_, WM_CLOSE, 0, 0)) {
    return true;
  }
  quitting_ = was_quitting;
  return false;
}

// ---------------------------------------------------------------- 右键菜单

flutter::EncodableList TrayIcon::MenuState() const {
  flutter::EncodableList items;
  for (const auto& item : TrayMenuItems(top_level_)) {
    items.emplace_back(flutter::EncodableMap{
        {flutter::EncodableValue("id"), flutter::EncodableValue(item.id)},
        {flutter::EncodableValue("label"), flutter::EncodableValue(item.label)},
        {flutter::EncodableValue("enabled"), flutter::EncodableValue(item.enabled)},
        {flutter::EncodableValue("default"), flutter::EncodableValue(item.is_default)},
    });
  }
  return items;
}

void TrayIcon::ShowContextMenu() {
  if (top_level_ == nullptr) {
    return;
  }
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) {
    return;
  }
  for (const auto& item : TrayMenuItems(top_level_)) {
    if (item.command == kMenuQuit) {
      AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    }
    const auto label = Utf8ToWide(item.label);
    AppendMenuW(menu, MF_STRING | (item.enabled ? MF_ENABLED : MF_GRAYED),
                item.command, label.c_str());
    if (item.is_default) SetMenuDefaultItem(menu, item.command, FALSE);
  }

  POINT cursor{};
  GetCursorPos(&cursor);
  // ⚠ 必须在弹菜单**之前**抢一次前台：否则菜单一出现就失焦自动关掉（Windows 的
  // 前台锁会让「点托盘图标 → 弹菜单」这条路拿不到前台）。弹完补一条 WM_NULL
  // 是 MS Learn 推荐的收尾动作，让菜单确实消失。
  SetForegroundWindow(top_level_);
  const int command = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, cursor.x, cursor.y,
      0, top_level_, nullptr);
  DestroyMenu(menu);
  PostMessage(top_level_, WM_NULL, 0, 0);

  switch (command) {
    case static_cast<int>(kMenuShow):
      ShowFromTray();
      break;
    case static_cast<int>(kMenuHide):
      HideToTray();
      break;
    case static_cast<int>(kMenuQuit):
      Quit();
      break;
    default:
      // 用户点了菜单外面 / 按了 Esc：什么都不做。
      break;
  }
}

// ---------------------------------------------------------------- 通道

void TrayIcon::Notify(const char* method,
                      const flutter::EncodableValue& value) {
  if (channel_) {
    channel_->InvokeMethod(method,
                           std::make_unique<flutter::EncodableValue>(value));
  }
}

void TrayIcon::OnMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "closeWindow" || call.method_name() == "quit") {
    const bool queued = call.method_name() == "quit"
                            ? Quit()
                            : top_level_ != nullptr &&
                                  PostMessage(top_level_, WM_CLOSE, 0, 0) != FALSE;
    // This handler runs on the same platform thread that will process WM_CLOSE.
    // Publish only after Windows accepted the message, while the engine is still
    // alive. The GUI staged the receipt in its own mailbox; never replace a file.
    if (queued) PublishCloseReceipt(call.arguments());
    result->Success(flutter::EncodableValue(queued));
    return;
  }

  if (call.method_name() == "setCloseToTray") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("bad_args", "setCloseToTray 需要一个 map");
      return;
    }
    close_to_tray_ = ReadBool(*args, "enabled", true);
    result->Success(flutter::EncodableValue(close_to_tray_));
    return;
  }

  if (call.method_name() == "notify") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("bad_args", "notify 需要一个 map");
      return;
    }
    std::wstring title = Utf8ToWide(ReadString(*args, "title"));
    if (title.empty()) {
      title = kAppName;
    }
    result->Success(flutter::EncodableValue(
        ShowBalloon(title, Utf8ToWide(ReadString(*args, "body")),
                    ReadString(*args, "route"))));
    return;
  }

  result->NotImplemented();
}

// ---------------------------------------------------------------- 消息钩子

std::optional<LRESULT> TrayIcon::HandleMessage(HWND window,
                                               UINT message,
                                               WPARAM wparam,
                                               LPARAM lparam) {
  if (top_level_ == nullptr || window != top_level_) {
    return std::nullopt;
  }

  // Explorer 重启过了：图标没了，重新挂一次（否则托盘里再也找不到这个应用）。
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_) {
    icon_added_ = false;
    EnsureIcon();
    return std::nullopt;
  }

  // ✕ / Alt+F4 / 系统菜单「关闭」：设置里开着「收进托盘」就只隐藏，不退出。
  // ⚠ 这里必须放行 `quitting_`（托盘菜单的「退出」要先置上它），否则退不掉。
  if (message == WM_CLOSE) {
    if (close_to_tray_ && !quitting_) {
      HideToTray();
      return 0;
    }
    return std::nullopt;
  }

  if (message != kTrayCallbackMessage) {
    return std::nullopt;
  }

  switch (LOWORD(lparam)) {
    // 单击 / 双击托盘图标：只把窗口还原并置前（跳页留给「点气泡」）。
    case WM_LBUTTONUP:
    case WM_LBUTTONDBLCLK:
      ShowFromTray();
      return 0;

    // 右键 = 菜单（`WM_CONTEXTMENU` 是键盘菜单键那条）。
    case WM_RBUTTONUP:
    case WM_CONTEXTMENU:
      ShowContextMenu();
      return 0;

    // 点气泡本体：拉起窗口，并把 `notify` 时记下的路由回给 Dart。
    case NIN_BALLOONUSERCLICK: {
      ShowFromTray();
      flutter::EncodableMap args;
      if (!balloon_route_.empty()) {
        args[flutter::EncodableValue("route")] =
            flutter::EncodableValue(balloon_route_);
      }
      Notify("balloonClicked", flutter::EncodableValue(args));
      return 0;
    }

    // 悬停 / 键盘焦点 / 气泡自己消失：本类不关心，交回默认处理。
    default:
      (void)wparam;
      return std::nullopt;
  }
}
