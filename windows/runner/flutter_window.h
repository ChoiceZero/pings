#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Sent by a second launch of Pings to show this (maybe hidden) window.
  static constexpr UINT kShowMessage = WM_APP + 2;

  // Started with --background (login autostart): stay in the tray until opened.
  void SetStartHidden(bool hidden) { start_hidden_ = hidden; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Background mode (Settings → Background), set from Dart over "pings/window".
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool hide_on_close_ = false;
  bool notify_on_hide_ = false;
  bool notified_ = false;
  bool start_hidden_ = false;
  bool tray_ = false;

  // While hidden, a tray icon brings the window back; |balloon| also says why.
  void AddTrayIcon(bool balloon);
  void RemoveTrayIcon();
  void Restore();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
