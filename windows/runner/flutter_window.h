#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "microphone.h"
#include "speech.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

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

  // Spelling and full screen, called from Dart (lib/src/native.dart).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  std::unique_ptr<Speech> speech_;
  std::unique_ptr<Microphone> microphone_;

  // Programs in this job end when Talestow does, even if it crashes.
  void TieToThisProcess(DWORD process);
  HANDLE job_ = nullptr;

  void SetFullScreen(bool on);
  bool full_screen_ = false;
  WINDOWPLACEMENT placement_{sizeof(WINDOWPLACEMENT)};
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
