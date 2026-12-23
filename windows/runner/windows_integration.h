#ifndef RUNNER_WINDOWS_INTEGRATION_H_
#define RUNNER_WINDOWS_INTEGRATION_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <optional>
#include <string>

class WindowsIntegration {
 public:
  WindowsIntegration(HWND window, flutter::BinaryMessenger* messenger);
  ~WindowsIntegration();

  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  bool EnsureTrayIcon();
  bool Notify(const std::string& message);
  void OpenWindow();
  void RequestExit();
  void OpenTrayMenu(POINT point);
  bool GetLaunchAtSignIn();
  bool SetLaunchAtSignIn(bool enabled, std::string* error_out);
  void SetFullScreen(bool enabled);
  void SetMaximized();
  void MinimizeOrHideToTray();

  HWND window_;
  UINT taskbar_created_;
  bool tray_added_ = false;
  bool close_to_tray_ = false;
  bool graceful_exit_ = false;
  bool force_exit_ = false;
  bool full_screen_ = false;
  DWORD saved_style_ = 0;
  WINDOWPLACEMENT saved_placement_{sizeof(WINDOWPLACEMENT)};
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};

#endif  // RUNNER_WINDOWS_INTEGRATION_H_
