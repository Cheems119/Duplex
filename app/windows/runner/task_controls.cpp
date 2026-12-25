#include "task_controls.h"

#include "resource.h"

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
constexpr UINT kTray = WM_APP + 31;
constexpr UINT kMinimize = WM_APP + 32;

template <typename T>
T Read(const Map& data, const char* key, T fallback = T()) {
  auto it = data.find(Value(key));
  if (it == data.end()) return fallback;
  const auto* value = std::get_if<T>(&it->second);
  return value ? *value : fallback;
}

std::wstring Label(const Map& data, const char* key) {
  auto text = Read<std::string>(data, key);
  int length = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
  if (length <= 1) return {};
  std::wstring value(length, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, value.data(), length);
  value.pop_back();
  return value;
}
}  // namespace

TaskControls::TaskControls(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window),
      channel_(messenger, "iperf_gui/tasks", &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const flutter::MethodCall<Value>& call,
                                      std::unique_ptr<flutter::MethodResult<Value>> reply) {
    const auto* data = call.arguments() ? std::get_if<Map>(call.arguments()) : nullptr;
    if (!data || call.method_name() != "sync") {
      reply->NotImplemented();
      return;
    }
    minimize_ = Read<bool>(*data, "tray");
    token_ = Read<std::string>(*data, "token");
    status_ = Label(*data, "status");
    show_ = Label(*data, "show");
    stop_ = Label(*data, "stop");
    exit_ = Label(*data, "exit");
    progress_ = Read<int>(*data, "progress", -2);
    if (hidden_ && (!minimize_ || !Icon(NIM_MODIFY))) Restore();
    reply->Success(Value(Progress()));
  });
}

TaskControls::~TaskControls() {
  channel_.SetMethodCallHandler(nullptr);
  if (hidden_) Icon(NIM_DELETE);
  if (bar_) bar_->Release();
}

bool TaskControls::Progress() {
  if (hidden_) return true;
  if (!bar_) return false;
  if (progress_ < 0) {
    return SUCCEEDED(bar_->SetProgressState(
        window_, progress_ == -1 ? TBPF_INDETERMINATE : TBPF_NOPROGRESS));
  }
  return SUCCEEDED(bar_->SetProgressState(window_, TBPF_NORMAL)) &&
         SUCCEEDED(bar_->SetProgressValue(window_, progress_, 100));
}

bool TaskControls::Icon(DWORD operation) {
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = window_;
  data.uID = 1;
  data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  data.uCallbackMessage = kTray;
  data.hIcon = LoadIconW(GetModuleHandle(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  auto tip = L"iperf3 GUI - " + status_;
  if (progress_ >= 0) tip += L" " + std::to_wstring(progress_) + L"%";
  wcsncpy_s(data.szTip, tip.c_str(), _TRUNCATE);
  return Shell_NotifyIconW(operation, &data) != FALSE;
}

void TaskControls::Restore() {
  if (hidden_) Icon(NIM_DELETE);
  hidden_ = false;
  ShowWindow(window_, SW_RESTORE);
  SetForegroundWindow(window_);
  Progress();
}

void TaskControls::Menu() {
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  const auto token = token_;
  AppendMenuW(menu, MF_STRING, 1, show_.c_str());
  if (!token.empty()) AppendMenuW(menu, MF_STRING, 2, stop_.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, 3, exit_.c_str());
  POINT point{};
  GetCursorPos(&point);
  SetForegroundWindow(window_);
  const int command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                      point.x, point.y, 0, window_, nullptr);
  DestroyMenu(menu);
  PostMessageW(window_, WM_NULL, 0, 0);
  if (command == 1) Restore();
  if (command == 2 && token == token_) {
    channel_.InvokeMethod("stop", std::make_unique<Value>(token));
  }
  if (command == 3) PostMessageW(window_, WM_CLOSE, 0, 0);
}

void TaskControls::Handle(UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == bar_ready_ && bar_ready_) {
    if (!bar_ && SUCCEEDED(CoCreateInstance(CLSID_TaskbarList, nullptr,
                                            CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&bar_)))) {
      if (FAILED(bar_->HrInit())) {
        bar_->Release();
        bar_ = nullptr;
      }
    }
    Progress();
  } else if (message == shell_ready_ && shell_ready_) {
    if (bar_) {
      bar_->Release();
      bar_ = nullptr;
    }
    if (hidden_ && !Icon(NIM_ADD)) Restore();
  } else if (message == WM_SIZE && wparam == SIZE_MINIMIZED && minimize_) {
    PostMessageW(window_, kMinimize, 0, 0);
  } else if (message == kMinimize && minimize_ && !hidden_ && IsIconic(window_)) {
    // Never hide a window unless Explorer accepted its restore icon.
    if (Icon(NIM_ADD)) {
      hidden_ = true;
      ShowWindow(window_, SW_HIDE);
    }
  } else if (message == kTray && hidden_) {
    if (lparam == WM_LBUTTONUP) Restore();
    if (lparam == WM_RBUTTONUP) Menu();
  }
}
