#ifndef RUNNER_TASK_CONTROLS_H_
#define RUNNER_TASK_CONTROLS_H_

#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

class TaskControls {
 public:
  TaskControls(flutter::BinaryMessenger* messenger, HWND window);
  ~TaskControls();
  void Handle(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  bool Progress();
  bool Icon(DWORD operation);
  void Restore();
  void Menu();
  HWND window_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  ITaskbarList3* bar_ = nullptr;
  UINT bar_ready_ = RegisterWindowMessageW(L"TaskbarButtonCreated");
  UINT shell_ready_ = RegisterWindowMessageW(L"TaskbarCreated");
  int progress_ = -2;
  bool minimize_ = false;
  bool hidden_ = false;
  std::string token_;
  std::wstring status_, show_, stop_, exit_;
};

#endif  // RUNNER_TASK_CONTROLS_H_
