#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 1;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "pings/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "configure") {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      auto flag = [args](const char* key) {
        if (args == nullptr) return false;
        auto it = args->find(flutter::EncodableValue(key));
        if (it == args->end()) return false;
        const bool* value = std::get_if<bool>(&it->second);
        return value != nullptr && *value;
      };
      hide_on_close_ = flag("hide");
      notify_on_hide_ = flag("notify");
      result->Success();
    } else if (call.method_name() == "quit") {
      result->Success();
      ::DestroyWindow(GetHandle());
    } else {
      result->NotImplemented();
    }
  });

  if (start_hidden_) AddTrayIcon(false);
  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!start_hidden_) this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::AddTrayIcon(bool balloon) {
  NOTIFYICONDATA nid = {sizeof(nid)};
  nid.hWnd = GetHandle();
  nid.uID = 1;
  nid.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
  nid.uCallbackMessage = kTrayMessage;
  nid.hIcon = ::LoadIcon(::GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(nid.szTip, L"Pings");
  if (balloon) {
    nid.uFlags |= NIF_INFO;
    nid.dwInfoFlags = NIIF_USER;
    wcscpy_s(nid.szInfoTitle, L"Pings is still running");
    wcscpy_s(nid.szInfo, L"It keeps saving notifications. Click to open Pings.");
  }
  ::Shell_NotifyIcon(tray_ ? NIM_MODIFY : NIM_ADD, &nid);
  tray_ = true;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_) return;
  NOTIFYICONDATA nid = {sizeof(nid)};
  nid.hWnd = GetHandle();
  nid.uID = 1;
  ::Shell_NotifyIcon(NIM_DELETE, &nid);
  tray_ = false;
}

void FlutterWindow::Restore() {
  start_hidden_ = false;
  RemoveTrayIcon();
  HWND hwnd = GetHandle();
  ::ShowWindow(hwnd, ::IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(hwnd);
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  switch (message) {
    case WM_CLOSE:
      // Background mode: hide instead of quitting, so capture keeps running.
      if (hide_on_close_) {
        ::ShowWindow(hwnd, SW_HIDE);
        AddTrayIcon(notify_on_hide_ && !notified_);
        notified_ = notified_ || notify_on_hide_;
        return 0;
      }
      break;
    case kShowMessage:
      Restore();
      return 0;
    case kTrayMessage:
      if (lparam == WM_LBUTTONUP || lparam == NIN_BALLOONUSERCLICK) Restore();
      return 0;
    case WM_DESTROY:
      RemoveTrayIcon();
      break;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
