#ifndef RUNNER_REPORTS_H_
#define RUNNER_REPORTS_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

void RegisterReports(flutter::BinaryMessenger* messenger, HWND window);

#endif  // RUNNER_REPORTS_H_
