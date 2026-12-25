#include "reports.h"

#include <commdlg.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "utils.h"

namespace {
using Value = flutter::EncodableValue;
using Result = flutter::MethodResult<Value>;

void PickFile(HWND owner, const std::string& name, Result* result) {
  const auto dot = name.rfind('.');
  const auto ext = name.substr(dot + 1);
  if (dot == std::string::npos || dot <= 7 || name.size() > 128 ||
      name.compare(0, 7, "Duplex-") != 0 ||
      name.find_first_not_of("0123456789-", 7) != dot ||
      (ext != "txt" && ext != "png" && ext != "csv" && ext != "json")) {
    result->Error("filename");
    return;
  }
  std::vector<wchar_t> path(32768);
  const std::wstring initial(name.begin(), name.end());
  initial.copy(path.data(), initial.length());
  const std::wstring suffix(ext.begin(), ext.end());
  const std::wstring pattern = L"*." + suffix;
  const std::wstring filter = pattern + L'\0' + pattern + L'\0';
  OPENFILENAMEW dialog{};
  dialog.lStructSize = sizeof(dialog);
  dialog.hwndOwner = owner;
  dialog.lpstrFile = path.data();
  dialog.nMaxFile = static_cast<DWORD>(path.size());
  dialog.lpstrDefExt = suffix.c_str();
  dialog.lpstrFilter = filter.c_str();
  dialog.Flags = OFN_EXPLORER | OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST |
                 OFN_NOCHANGEDIR | OFN_HIDEREADONLY;
  if (GetSaveFileNameW(&dialog)) {
    result->Success(Value(Utf8FromUtf16(path.data())));
  } else if (CommDlgExtendedError() == 0) {
    result->Success();
  } else {
    result->Error("save_dialog");
  }
}

// An opaque, top-down 32-bit DIB lets desktop chat apps paste the report
// directly. Windows owns the memory only after SetClipboardData succeeds.
bool CopyImage(HWND owner, const flutter::EncodableMap& args) {
  const auto w = args.find(Value("width"));
  const auto h = args.find(Value("height"));
  const auto data = args.find(Value("rgba"));
  if (w == args.end() || h == args.end() || data == args.end() ||
      !std::holds_alternative<int32_t>(w->second) ||
      !std::holds_alternative<int32_t>(h->second) ||
      !std::holds_alternative<std::vector<uint8_t>>(data->second)) return false;
  const auto width = std::get<int32_t>(w->second);
  const auto height = std::get<int32_t>(h->second);
  const auto& rgba = std::get<std::vector<uint8_t>>(data->second);
  if (width <= 0 || height <= 0 || width > 8192 || height > 16384 ||
      rgba.size() != static_cast<size_t>(width) * height * 4) return false;
  const auto memory = GlobalAlloc(GHND, sizeof(BITMAPINFOHEADER) + rgba.size());
  if (!memory) return false;
  auto* header = static_cast<BITMAPINFOHEADER*>(GlobalLock(memory));
  if (!header) {
    GlobalFree(memory);
    return false;
  }
  header->biSize = sizeof(BITMAPINFOHEADER);
  header->biWidth = width;
  header->biHeight = -height;
  header->biPlanes = 1;
  header->biBitCount = 32;
  header->biCompression = BI_RGB;
  auto* pixels = reinterpret_cast<uint8_t*>(header + 1);
  for (size_t i = 0; i < rgba.size(); i += 4) {
    pixels[i] = rgba[i + 2];
    pixels[i + 1] = rgba[i + 1];
    pixels[i + 2] = rgba[i];
    pixels[i + 3] = 255;
  }
  GlobalUnlock(memory);
  bool copied = false;
  if (OpenClipboard(owner)) {
    copied = EmptyClipboard() && SetClipboardData(CF_DIB, memory) != nullptr;
    CloseClipboard();
  }
  if (!copied) GlobalFree(memory);
  return copied;
}
}  // namespace

void RegisterReports(flutter::BinaryMessenger* messenger, HWND window) {
  flutter::MethodChannel<Value> channel(
      messenger, "iperf_gui/reports", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [window](const flutter::MethodCall<Value>& method,
               std::unique_ptr<Result> result) {
        const auto* args = method.arguments();
        if (method.method_name() == "savePath" && args &&
            std::holds_alternative<std::string>(*args)) {
          PickFile(window, std::get<std::string>(*args), result.get());
        } else if (method.method_name() == "copyImage" && args &&
                   std::holds_alternative<flutter::EncodableMap>(*args)) {
          result->Success(Value(CopyImage(window, std::get<flutter::EncodableMap>(*args))));
        } else {
          result->NotImplemented();
        }
      });
}
