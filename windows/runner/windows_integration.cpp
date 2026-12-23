#include "windows_integration.h"

#include <combaseapi.h>
#include <flutter/standard_method_codec.h>
#include <realtimeapiset.h>
#include <shellapi.h>
#include <shlobj.h>

#include <cstdint>
#include <string>

#include "resource.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 0x4f;
constexpr UINT kTrayIconId = 1;
constexpr UINT kOpen = 1;
constexpr UINT kExit = 2;
constexpr wchar_t kRunKeyPath[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValueName[] = L"Frodigy";

NOTIFYICONDATAW IconData(HWND window) {
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = window;
  data.uID = kTrayIconId;
  return data;
}

std::string WideToUtf8(const std::wstring& value) {
  if (value.empty()) return {};
  const int length = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS,
                                         value.c_str(), -1, nullptr, 0, nullptr,
                                         nullptr);
  if (length <= 1) return {};
  std::string output(static_cast<size_t>(length - 1), '\0');
  const int written =
      WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.c_str(), -1,
                          output.data(), length, nullptr, nullptr);
  if (written <= 1) return {};
  return output;
}

std::wstring ExecutablePath() {
  std::wstring buffer(MAX_PATH, L'\0');
  for (;;) {
    const DWORD written = GetModuleFileNameW(
        nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    if (written == 0) return {};
    if (written < buffer.size() - 1) {
      buffer.resize(written);
      return buffer;
    }
    buffer.resize(buffer.size() * 2);
  }
}

std::string DocumentsPath() {
  PWSTR path = nullptr;
  const HRESULT hr =
      SHGetKnownFolderPath(FOLDERID_Documents, KF_FLAG_DEFAULT, nullptr, &path);
  std::string output;
  if (SUCCEEDED(hr) && path != nullptr) {
    output = WideToUtf8(std::wstring(path));
  }
  if (path != nullptr) {
    CoTaskMemFree(path);
  }
  return output;
}
}  // namespace

WindowsIntegration::WindowsIntegration(HWND window,
                                       flutter::BinaryMessenger* messenger)
    : window_(window),
      taskbar_created_(RegisterWindowMessageW(L"TaskbarCreated")),
      channel_(messenger, "frodigy/windows",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "awakeMicroseconds") {
      ULONGLONG ticks = 0;
      QueryUnbiasedInterruptTimePrecise(&ticks);
      result->Success(flutter::EncodableValue(static_cast<int64_t>(ticks / 10)));
    } else if (call.method_name() == "enableCloseToTray") {
      close_to_tray_ = EnsureTrayIcon();
      result->Success(flutter::EncodableValue(close_to_tray_));
    } else if (call.method_name() == "setCloseToTray") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      if (enabled && *enabled) {
        close_to_tray_ = EnsureTrayIcon();
        result->Success(flutter::EncodableValue(close_to_tray_));
      } else {
        close_to_tray_ = false;
        result->Success(flutter::EncodableValue(true));
      }
    } else if (call.method_name() == "setGracefulExit") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      graceful_exit_ = enabled && *enabled;
      result->Success(flutter::EncodableValue(graceful_exit_));
    } else if (call.method_name() == "showNotification") {
      const auto* message = std::get_if<std::string>(call.arguments());
      result->Success(flutter::EncodableValue(message && Notify(*message)));
    } else if (call.method_name() == "hideToTray") {
      close_to_tray_ = EnsureTrayIcon();
      if (close_to_tray_) {
        ShowWindow(window_, SW_HIDE);
        channel_.InvokeMethod("windowHidden", nullptr);
      }
      result->Success(flutter::EncodableValue(close_to_tray_));
    } else if (call.method_name() == "openWindow") {
      OpenWindow();
      result->Success();
    } else if (call.method_name() == "getDocumentsPath") {
      const std::string path = DocumentsPath();
      if (path.empty()) {
        result->Success();
      } else {
        result->Success(flutter::EncodableValue(path));
      }
    } else if (call.method_name() == "getLaunchAtSignIn") {
      result->Success(flutter::EncodableValue(GetLaunchAtSignIn()));
    } else if (call.method_name() == "setLaunchAtSignIn") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      std::string error;
      const bool ok = enabled && SetLaunchAtSignIn(*enabled, &error);
      flutter::EncodableMap payload;
      payload[flutter::EncodableValue("ok")] = flutter::EncodableValue(ok);
      payload[flutter::EncodableValue("error")] =
          flutter::EncodableValue(error);
      result->Success(flutter::EncodableValue(payload));
    } else if (call.method_name() == "setFullScreen") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      SetFullScreen(enabled && *enabled);
      result->Success(flutter::EncodableValue(full_screen_));
    } else if (call.method_name() == "setMaximized") {
      SetMaximized();
      result->Success();
    } else if (call.method_name() == "minimizeOrHideToTray") {
      MinimizeOrHideToTray();
      result->Success();
    } else if (call.method_name() == "confirmExit") {
      result->Success();
      force_exit_ = true;
      close_to_tray_ = false;
      PostMessageW(window_, WM_CLOSE, 0, 0);
    } else if (call.method_name() == "exit") {
      result->Success();
      RequestExit();
    } else {
      result->NotImplemented();
    }
  });
}

WindowsIntegration::~WindowsIntegration() {
  channel_.SetMethodCallHandler(nullptr);
  if (tray_added_) {
    auto data = IconData(window_);
    Shell_NotifyIconW(NIM_DELETE, &data);
  }
}

bool WindowsIntegration::EnsureTrayIcon() {
  if (tray_added_) {
    return true;
  }
  auto data = IconData(window_);
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kTrayMessage;
  data.hIcon = LoadIconW(GetModuleHandleW(nullptr),
                         MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(data.szTip, L"Frodigy");
  if (!Shell_NotifyIconW(NIM_ADD, &data)) {
    return false;
  }
  data.uVersion = NOTIFYICON_VERSION_4;
  if (!Shell_NotifyIconW(NIM_SETVERSION, &data)) {
    Shell_NotifyIconW(NIM_DELETE, &data);
    return false;
  }
  tray_added_ = true;
  return true;
}

bool WindowsIntegration::Notify(const std::string& message) {
  auto data = IconData(window_);
  if (message.empty() ||
      !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, message.c_str(), -1,
                           data.szInfo,
                           static_cast<int>(ARRAYSIZE(data.szInfo))) ||
      !EnsureTrayIcon()) {
    return false;
  }
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_INFO;
  wcscpy_s(data.szInfoTitle, L"Frodigy");
  return Shell_NotifyIconW(NIM_MODIFY, &data) != FALSE;
}

void WindowsIntegration::OpenWindow() {
  ShowWindow(window_, IsIconic(window_) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(window_);
  channel_.InvokeMethod("windowShown", nullptr);
}

void WindowsIntegration::RequestExit() {
  if (graceful_exit_) {
    channel_.InvokeMethod("exitRequested", nullptr);
    return;
  }
  force_exit_ = true;
  close_to_tray_ = false;
  PostMessageW(window_, WM_CLOSE, 0, 0);
}

void WindowsIntegration::OpenTrayMenu(POINT point) {
  HMENU menu = CreatePopupMenu();
  if (!menu) {
    return;
  }
  AppendMenuW(menu, MF_STRING, kOpen, L"Open Frodigy");
  AppendMenuW(menu, MF_STRING, kExit, L"Exit");
  SetForegroundWindow(window_);
  const auto action =
      TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_BOTTOMALIGN,
                     point.x, point.y, 0, window_, nullptr);
  DestroyMenu(menu);
  PostMessageW(window_, WM_NULL, 0, 0);
  if (action == kOpen) {
    OpenWindow();
    channel_.InvokeMethod("trayOpened", nullptr);
  } else if (action == kExit) {
    RequestExit();
  } else {
    auto data = IconData(window_);
    Shell_NotifyIconW(NIM_SETFOCUS, &data);
  }
}

bool WindowsIntegration::GetLaunchAtSignIn() {
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kRunKeyPath, 0, KEY_QUERY_VALUE,
                    &key) != ERROR_SUCCESS) {
    return false;
  }
  DWORD type = 0;
  DWORD size = 0;
  const LONG status =
      RegQueryValueExW(key, kRunValueName, nullptr, &type, nullptr, &size);
  RegCloseKey(key);
  return status == ERROR_SUCCESS &&
         (type == REG_SZ || type == REG_EXPAND_SZ) && size > 0;
}

bool WindowsIntegration::SetLaunchAtSignIn(bool enabled,
                                           std::string* error_out) {
  HKEY key = nullptr;
  const LONG open_status = RegCreateKeyExW(
      HKEY_CURRENT_USER, kRunKeyPath, 0, nullptr, REG_OPTION_NON_VOLATILE,
      KEY_SET_VALUE | KEY_QUERY_VALUE, nullptr, &key, nullptr);
  if (open_status != ERROR_SUCCESS) {
    if (error_out) {
      *error_out = "Windows denied access to the per-user startup key (code " +
                   std::to_string(open_status) + ").";
    }
    return false;
  }
  if (!enabled) {
    const LONG delete_status = RegDeleteValueW(key, kRunValueName);
    RegCloseKey(key);
    if (delete_status == ERROR_SUCCESS ||
        delete_status == ERROR_FILE_NOT_FOUND) {
      return true;
    }
    if (error_out) {
      *error_out = "Could not remove the startup entry (code " +
                   std::to_string(delete_status) + ").";
    }
    return false;
  }
  const std::wstring exe = ExecutablePath();
  if (exe.empty()) {
    RegCloseKey(key);
    if (error_out) *error_out = "Could not resolve the Frodigy executable path.";
    return false;
  }
  const std::wstring command = L"\"" + exe + L"\" --signin";
  const DWORD bytes =
      static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t));
  const LONG set_status = RegSetValueExW(
      key, kRunValueName, 0, REG_SZ,
      reinterpret_cast<const BYTE*>(command.c_str()), bytes);
  RegCloseKey(key);
  if (set_status != ERROR_SUCCESS) {
    if (error_out) {
      *error_out = "Windows could not save the startup entry (code " +
                   std::to_string(set_status) + ").";
    }
    return false;
  }
  return true;
}

void WindowsIntegration::SetFullScreen(bool enabled) {
  if (enabled == full_screen_) {
    return;
  }
  if (enabled) {
    saved_style_ = static_cast<DWORD>(GetWindowLongPtrW(window_, GWL_STYLE));
    saved_placement_.length = sizeof(WINDOWPLACEMENT);
    GetWindowPlacement(window_, &saved_placement_);
    MONITORINFO monitor{sizeof(MONITORINFO)};
    if (GetMonitorInfoW(MonitorFromWindow(window_, MONITOR_DEFAULTTOPRIMARY),
                        &monitor)) {
      SetWindowLongPtrW(window_, GWL_STYLE,
                        saved_style_ & ~WS_OVERLAPPEDWINDOW);
      SetWindowPos(window_, HWND_TOP, monitor.rcMonitor.left,
                   monitor.rcMonitor.top,
                   monitor.rcMonitor.right - monitor.rcMonitor.left,
                   monitor.rcMonitor.bottom - monitor.rcMonitor.top,
                   SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
      full_screen_ = true;
    }
  } else {
    SetWindowLongPtrW(window_, GWL_STYLE, saved_style_);
    SetWindowPlacement(window_, &saved_placement_);
    SetWindowPos(window_, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                     SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    full_screen_ = false;
  }
}

void WindowsIntegration::SetMaximized() {
  if (full_screen_) {
    SetFullScreen(false);
  }
  ShowWindow(window_, SW_MAXIMIZE);
}

void WindowsIntegration::MinimizeOrHideToTray() {
  if (close_to_tray_ && EnsureTrayIcon()) {
    ShowWindow(window_, SW_HIDE);
  } else {
    ShowWindow(window_, SW_MINIMIZE);
  }
  channel_.InvokeMethod("windowHidden", nullptr);
}

std::optional<LRESULT> WindowsIntegration::HandleMessage(UINT message,
                                                        WPARAM wparam,
                                                        LPARAM lparam) {
  if (taskbar_created_ && message == taskbar_created_ && tray_added_) {
    tray_added_ = false;
    if (!EnsureTrayIcon() && close_to_tray_) {
      close_to_tray_ = false;
      OpenWindow();
    }
    return 0;
  }
  if (message == WM_CLOSE && !force_exit_) {
    if (close_to_tray_ && EnsureTrayIcon()) {
      ShowWindow(window_, SW_HIDE);
      channel_.InvokeMethod("windowHidden", nullptr);
      return 0;
    }
    if (graceful_exit_) {
      channel_.InvokeMethod("exitRequested", nullptr);
      return 0;
    }
  }
  if (message == WM_SIZE) {
    if (wparam == SIZE_MINIMIZED) {
      channel_.InvokeMethod("windowHidden", nullptr);
    } else if (wparam == SIZE_RESTORED || wparam == SIZE_MAXIMIZED) {
      channel_.InvokeMethod("windowShown", nullptr);
    }
  }
  if (message == WM_POWERBROADCAST &&
      (wparam == PBT_APMSUSPEND || wparam == PBT_APMRESUMEAUTOMATIC)) {
    channel_.InvokeMethod(
        wparam == PBT_APMSUSPEND ? "suspend" : "resume", nullptr);
  }
  if (message != kTrayMessage || HIWORD(lparam) != kTrayIconId) {
    return std::nullopt;
  }
  switch (LOWORD(lparam)) {
    case WM_LBUTTONUP:
    case NIN_SELECT:
    case NIN_KEYSELECT:
    case NIN_BALLOONUSERCLICK:
      OpenWindow();
      channel_.InvokeMethod("trayOpened", nullptr);
      break;
    case NIN_BALLOONSHOW:
      channel_.InvokeMethod("notificationShown", nullptr);
      break;
    case NIN_BALLOONTIMEOUT:
      channel_.InvokeMethod("notificationTimedOut", nullptr);
      break;
    case WM_CONTEXTMENU: {
      NOTIFYICONIDENTIFIER icon{};
      icon.cbSize = sizeof(icon);
      icon.hWnd = window_;
      icon.uID = kTrayIconId;
      RECT bounds{};
      POINT point{};
      if (SUCCEEDED(Shell_NotifyIconGetRect(&icon, &bounds))) {
        point = {bounds.left, bounds.top};
      } else {
        GetCursorPos(&point);
      }
      channel_.InvokeMethod("trayMenuOpened", nullptr);
      OpenTrayMenu(point);
      break;
    }
  }
  return 0;
}
