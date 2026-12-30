#include "tray_controller.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <climits>
#include <cstdlib>
#include <cwchar>
#include <variant>

#include "resource.h"

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  if (utf8.size() > static_cast<size_t>(INT_MAX)) return L"QuizRadar";
  const int needed = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return L"QuizRadar";
  std::wstring wide(static_cast<size_t>(needed), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                        wide.data(), needed);
  return wide;
}

}  // namespace

TrayController::TrayController(HWND hwnd, flutter::BinaryMessenger* messenger)
    : hwnd_(hwnd) {
  taskbar_created_msg_ = ::RegisterWindowMessageW(L"TaskbarCreated");

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.quizradar.app/tray",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });

  AddTrayIcon();
}

TrayController::~TrayController() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  RemoveTrayIcon();
  DestroyCachedIcons();
}

void TrayController::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();

  if (method == "configure") {
    const std::string prev_tray_state = tray_state_;
    const std::wstring prev_tooltip = tooltip_;
    if (const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto min_it = args->find(flutter::EncodableValue("minimizeToTray"));
      if (min_it != args->end()) {
        if (const auto* val = std::get_if<bool>(&min_it->second)) {
          minimize_to_tray_ = *val;
        }
      }
      auto sync_it = args->find(flutter::EncodableValue("isSyncing"));
      if (sync_it != args->end()) {
        if (const auto* val = std::get_if<bool>(&sync_it->second)) {
          is_syncing_ = *val;
        }
      }
      auto state_it = args->find(flutter::EncodableValue("trayState"));
      if (state_it != args->end()) {
        if (const auto* val = std::get_if<std::string>(&state_it->second)) {
          tray_state_ = *val;
        }
      } else {
        tray_state_ = is_syncing_ ? "syncing" : "idle";
      }
      auto tip_it = args->find(flutter::EncodableValue("tooltip"));
      if (tip_it != args->end()) {
        if (const auto* val = std::get_if<std::string>(&tip_it->second)) {
          tooltip_ = val->empty() ? L"QuizRadar" : Utf8ToWide(*val);
        }
      }
    }
    const bool visual_changed =
        (tray_state_ != prev_tray_state) || (tooltip_ != prev_tooltip);
    if (minimize_to_tray_ && !icon_added_) {
      AddTrayIcon();
    } else if (!minimize_to_tray_ && icon_added_) {
      RemoveTrayIcon();
    } else if (icon_added_ && visual_changed) {
      UpdateTrayIconAndTooltip();
    }
    result->Success();
    return;
  }

  if (method == "showWindow") {
    RestoreWindow();
    result->Success();
    return;
  }

  if (method == "quit") {
    result->Success();
    QuitApplication();
    return;
  }

  result->NotImplemented();
}

std::optional<LRESULT> TrayController::HandleMessage(HWND hwnd, UINT message,
                                                     WPARAM wparam,
                                                     LPARAM lparam) {
  if (hwnd != hwnd_) {
    return std::nullopt;
  }

  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    icon_added_ = false;
    if (minimize_to_tray_) {
      AddTrayIcon();
    }
    return 0;
  }

  if (message == WM_CLOSE && minimize_to_tray_ && !allow_close_) {
    if (!icon_added_) {
      AddTrayIcon();
    }
    // Only hide if the tray icon actually registered; otherwise allow normal
    // close so the app can never become an unreachable invisible process.
    if (icon_added_) {
      ::ShowWindow(hwnd_, SW_HIDE);
      return 0;
    }
    return std::nullopt;
  }

  if (message == kTrayCallbackMessage) {
    const UINT event_id = LOWORD(lparam);
    if (event_id == WM_LBUTTONUP || event_id == WM_LBUTTONDBLCLK) {
      RestoreWindow();
      return 0;
    }
    if (event_id == WM_RBUTTONUP || event_id == WM_CONTEXTMENU) {
      ShowContextMenu();
      return 0;
    }
    return 0;
  }

  if (message == WM_COMMAND && HIWORD(wparam) == 0 && lparam == 0) {
    const UINT_PTR cmd = LOWORD(wparam);
    if (cmd == kCmdOpen) {
      RestoreWindow();
      return 0;
    }
    if (cmd == kCmdSync) {
      if (!is_syncing_ && channel_) {
        channel_->InvokeMethod("onSyncRequested", nullptr);
      }
      return 0;
    }
    if (cmd == kCmdQuit) {
      QuitApplication();
      return 0;
    }
  }

  return std::nullopt;
}

HICON TrayController::LoadOwnedIcon(UINT res_id) const {
  const int cx = ::GetSystemMetrics(SM_CXSMICON);
  const int cy = ::GetSystemMetrics(SM_CYSMICON);
  HINSTANCE hinst = ::GetModuleHandleW(nullptr);
  // Load without LR_SHARED so each cached handle is owned by TrayController
  // and cleanly destroyed in DestroyCachedIcons().
  HICON icon = static_cast<HICON>(::LoadImageW(
      hinst, MAKEINTRESOURCEW(res_id), IMAGE_ICON, cx, cy, LR_DEFAULTCOLOR));
  if (!icon) {
    icon = static_cast<HICON>(::LoadImageW(
        hinst, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON, cx, cy,
        LR_DEFAULTCOLOR));
  }
  return icon;
}

HICON TrayController::LoadTrayStateIcon() {
  HICON* slot = &icon_idle_;
  UINT res_id = IDI_TRAY_IDLE;
  if (tray_state_ == "syncing") {
    slot = &icon_syncing_;
    res_id = IDI_TRAY_SYNCING;
  } else if (tray_state_ == "attention") {
    slot = &icon_attention_;
    res_id = IDI_TRAY_ATTENTION;
  }
  if (!*slot) {
    *slot = LoadOwnedIcon(res_id);
  }
  // Fallback to shared system icon without caching it (must not DestroyIcon).
  return *slot ? *slot : ::LoadIconW(nullptr, IDI_APPLICATION);
}

void TrayController::DestroyCachedIcons() {
  if (icon_idle_) {
    ::DestroyIcon(icon_idle_);
    icon_idle_ = nullptr;
  }
  if (icon_syncing_) {
    ::DestroyIcon(icon_syncing_);
    icon_syncing_ = nullptr;
  }
  if (icon_attention_) {
    ::DestroyIcon(icon_attention_);
    icon_attention_ = nullptr;
  }
}

void TrayController::AddTrayIcon() {
  if (icon_added_ || !hwnd_) return;

  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = LoadTrayStateIcon();
  wcsncpy_s(nid.szTip, _countof(nid.szTip), tooltip_.c_str(), _TRUNCATE);

  if (::Shell_NotifyIconW(NIM_ADD, &nid)) {
    icon_added_ = true;
  }
}

void TrayController::UpdateTrayIconAndTooltip() {
  if (!icon_added_ || !hwnd_) return;

  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_ICON | NIF_TIP;
  nid.hIcon = LoadTrayStateIcon();
  wcsncpy_s(nid.szTip, _countof(nid.szTip), tooltip_.c_str(), _TRUNCATE);
  ::Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void TrayController::RemoveTrayIcon() {
  if (!icon_added_ || !hwnd_) return;

  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  ::Shell_NotifyIconW(NIM_DELETE, &nid);
  icon_added_ = false;
}

void TrayController::ShowContextMenu() {
  // Snapshot hwnd locally: TrackPopupMenu pumps a nested message loop during
  // which WM_DESTROY could tear down `this`.
  const HWND hwnd = hwnd_;
  if (!hwnd) return;

  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;

  ::AppendMenuW(menu, MF_STRING, kCmdOpen, L"Open QuizRadar");
  ::AppendMenuW(menu,
                is_syncing_ ? (MF_STRING | MF_GRAYED) : MF_STRING,
                kCmdSync,
                is_syncing_ ? L"Syncing\u2026" : L"Sync now");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kCmdQuit, L"Quit QuizRadar");

  POINT pt{};
  ::GetCursorPos(&pt);

  // Required by Win32 so clicking outside dismisses the tray popup cleanly.
  ::SetForegroundWindow(hwnd);
  ::TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN | TPM_LEFTALIGN,
                   pt.x, pt.y, 0, hwnd, nullptr);
  if (::IsWindow(hwnd)) {
    ::PostMessageW(hwnd, WM_NULL, 0, 0);
  }
  ::DestroyMenu(menu);
}

void TrayController::RestoreWindow() {
  if (!hwnd_) return;
  if (::IsIconic(hwnd_)) {
    ::ShowWindow(hwnd_, SW_RESTORE);
  } else {
    ::ShowWindow(hwnd_, SW_SHOW);
  }
  ::SetForegroundWindow(hwnd_);
}

void TrayController::QuitApplication() {
  allow_close_ = true;
  RemoveTrayIcon();
  if (hwnd_) {
    ::PostMessageW(hwnd_, WM_CLOSE, 0, 0);
  }
}
