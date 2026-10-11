#include "notice_toast.h"

#include <flutter/standard_method_codec.h>

#include <cwchar>
#include <string>

#include "resource.h"

namespace {

constexpr char kChannelName[] = "smarter_jxufe/notice_toast";

// 托盘回调消息号：WM_APP 段（本工程其余部分一个都没用 WM_APP，见 runner 目录）。
// ⚠ 用**默认的** NOTIFYICON_VERSION（不调 NIM_SETVERSION）：那样 `lparam` 的低字
// 就是鼠标消息（WM_LBUTTONUP 等）；设成版本 4 之后坐标会挪到 `wParam`、低字变成
// NIN_* 事件码，判据就得整套换掉。
constexpr UINT kTrayCallbackMessage = WM_APP + 21;
constexpr UINT kTrayIconId = 1;

// NOTIFYICONDATA 的缓冲区容量（系统定义：标题 64、正文 256 个宽字符）。
constexpr size_t kTitleMax = 63;
constexpr size_t kBodyMax = 255;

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

NoticeToast::NoticeToast(HWND top_level, flutter::BinaryMessenger* messenger)
    : top_level_(top_level) {
  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, kChannelName,
        &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { OnMethodCall(call, std::move(result)); });
  }
}

NoticeToast::~NoticeToast() {
  RemoveIcon();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
  }
}

// ---------------------------------------------------------------- 托盘图标

bool NoticeToast::EnsureIcon() {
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
  CopyBounded(icon_.szTip, sizeof(icon_.szTip) / sizeof(wchar_t), tooltip_);

  icon_added_ = Shell_NotifyIconW(NIM_ADD, &icon_) != FALSE;
  return icon_added_;
}

void NoticeToast::RemoveIcon() {
  if (!icon_added_) {
    return;
  }
  // 删图标会连它当前的气泡一起收走（系统行为）—— 关开关时正好是我们想要的。
  Shell_NotifyIconW(NIM_DELETE, &icon_);
  icon_added_ = false;
}

bool NoticeToast::ShowBalloon(const std::wstring& title,
                              const std::wstring& body) {
  if (!icon_added_) {
    // 气泡依附于托盘图标：没图标时系统直接忽略这次 NIM_MODIFY。
    return false;
  }
  icon_.uFlags = NIF_INFO;
  icon_.dwInfoFlags = NIIF_INFO;
  CopyBounded(icon_.szInfoTitle, kTitleMax + 1, title);
  CopyBounded(icon_.szInfo, kBodyMax + 1, body);
  const bool ok = Shell_NotifyIconW(NIM_MODIFY, &icon_) != FALSE;
  // 下一次调用可能是删图标，字段留着不影响（NIM_DELETE 只看 hWnd/uID）。
  icon_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  return ok;
}

// ---------------------------------------------------------------- 通道

void NoticeToast::Notify(const char* method,
                         const flutter::EncodableValue& value) {
  if (channel_) {
    channel_->InvokeMethod(method,
                           std::make_unique<flutter::EncodableValue>(value));
  }
}

void NoticeToast::OnMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "configure") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("bad_args", "configure 需要一个 map");
      return;
    }
    const std::string tooltip = ReadString(*args, "tooltip");
    if (!tooltip.empty()) {
      tooltip_ = Utf8ToWide(tooltip);
    }
    if (ReadBool(*args, "enabled", false)) {
      result->Success(flutter::EncodableValue(EnsureIcon()));
    } else {
      RemoveIcon();
      result->Success(flutter::EncodableValue(false));
    }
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
      title = L"学习通通知";
    }
    result->Success(flutter::EncodableValue(
        ShowBalloon(title, Utf8ToWide(ReadString(*args, "body")))));
    return;
  }

  result->NotImplemented();
}

// ---------------------------------------------------------------- 消息钩子

void NoticeToast::ActivateWindow() {
  if (top_level_ == nullptr) {
    return;
  }
  // 最小化 → 先还原；再抢前台（Windows 对 SetForegroundWindow 有前台锁限制，
  // 但「用户刚点了本应用的托盘图标」属于允许抢前台的场景）。
  if (IsIconic(top_level_)) {
    ShowWindow(top_level_, SW_RESTORE);
  }
  SetForegroundWindow(top_level_);
}

std::optional<LRESULT> NoticeToast::HandleMessage(HWND window,
                                                 UINT message,
                                                 WPARAM wparam,
                                                 LPARAM lparam) {
  if (message != kTrayCallbackMessage || window != top_level_) {
    return std::nullopt;
  }
  switch (LOWORD(lparam)) {
    case WM_LBUTTONUP:
    case WM_LBUTTONDBLCLK:
      ActivateWindow();
      // 只在这一条上通知 Dart 跳页：双击会先收到 WM_LBUTTONUP，
      // 两次都发也没关系（Dart 侧跳的是同一个页面）。
      Notify("clicked", flutter::EncodableValue(true));
      return 0;
    case WM_RBUTTONUP:
      ActivateWindow();
      return 0;
    default:
      // 悬停 / 键盘焦点等：本类不关心，交回默认处理。
      return std::nullopt;
  }
}
