#ifndef RUNNER_TRAY_CONTROLLER_H_
#define RUNNER_TRAY_CONTROLLER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>
#include <string>

// Lean Win32 Shell_NotifyIconW tray controller for QuizRadar.
// Intercepts WM_CLOSE when minimize-to-tray is enabled, keeping the Flutter
// engine and Dart background sync timers alive without third-party plugins.
class TrayController {
 public:
  TrayController(HWND hwnd, flutter::BinaryMessenger* messenger);
  ~TrayController();

  TrayController(const TrayController&) = delete;
  TrayController& operator=(const TrayController&) = delete;

  // Handles WM_CLOSE, WM_TRAYICON, WM_COMMAND, and TaskbarCreated.
  std::optional<LRESULT> HandleMessage(HWND hwnd, UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  static constexpr UINT kTrayCallbackMessage = WM_APP + 1;
  static constexpr UINT kTrayIconId = 1;
  static constexpr UINT_PTR kCmdOpen = 1001;
  static constexpr UINT_PTR kCmdSync = 1002;
  static constexpr UINT_PTR kCmdQuit = 1003;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void AddTrayIcon();
  void UpdateTrayIconAndTooltip();
  HICON LoadTrayStateIcon();
  HICON LoadOwnedIcon(UINT res_id) const;
  void DestroyCachedIcons();
  void RemoveTrayIcon();
  void ShowContextMenu();
  void RestoreWindow();
  void QuitApplication();

  HWND hwnd_;
  UINT taskbar_created_msg_ = 0;
  bool minimize_to_tray_ = true;
  bool is_syncing_ = false;
  bool allow_close_ = false;
  bool icon_added_ = false;
  std::string tray_state_ = "idle";
  std::wstring tooltip_ = L"QuizRadar";

  HICON icon_idle_ = nullptr;
  HICON icon_syncing_ = nullptr;
  HICON icon_attention_ = nullptr;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_TRAY_CONTROLLER_H_
