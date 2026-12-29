#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "spelling.h"
#include "utils.h"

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
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "talestow/native",
      &flutter::StandardMethodCodec::GetInstance());
  speech_ = std::make_unique<Speech>(GetHandle(), channel_.get());
  microphone_ = std::make_unique<Microphone>(GetHandle(), channel_.get());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "fullScreen") {
      const bool* on = std::get_if<bool>(call.arguments());
      SetFullScreen(on && *on);
      result->Success();
    } else if (call.method_name() == "tie") {
      if (const auto* process = std::get_if<int32_t>(call.arguments())) {
        TieToThisProcess(static_cast<DWORD>(*process));
      }
      result->Success();
    } else if (!speech_->Handle(call, *result) && !microphone_->Handle(call, *result)) {
      HandleSpelling(call, std::move(result));
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::TieToThisProcess(DWORD process) {
  if (!job_) {
    job_ = ::CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION info{};
    info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    ::SetInformationJobObject(job_, JobObjectExtendedLimitInformation, &info,
                              sizeof(info));
  }
  if (HANDLE handle = ::OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, FALSE, process)) {
    ::AssignProcessToJobObject(job_, handle);
    ::CloseHandle(handle);
  }
}

void FlutterWindow::SetFullScreen(bool on) {
  if (on == full_screen_) return;
  full_screen_ = on;
  HWND window = GetHandle();
  LONG_PTR style = ::GetWindowLongPtr(window, GWL_STYLE);
  if (on) {
    MONITORINFO monitor{sizeof(MONITORINFO)};
    ::GetWindowPlacement(window, &placement_);
    ::GetMonitorInfo(::MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor);
    ::SetWindowLongPtr(window, GWL_STYLE, style & ~WS_OVERLAPPEDWINDOW);
    const RECT& r = monitor.rcMonitor;
    ::SetWindowPos(window, HWND_TOP, r.left, r.top, r.right - r.left,
                   r.bottom - r.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    ::SetWindowLongPtr(window, GWL_STYLE, style | WS_OVERLAPPEDWINDOW);
    ::SetWindowPlacement(window, &placement_);
    ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED);
  }
}

void FlutterWindow::OnDestroy() {
  speech_ = nullptr;
  microphone_ = nullptr;
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case Speech::kMessage:
      if (speech_) speech_->OnMessage();
      return 0;
    case MM_WIM_DATA:
      if (microphone_) microphone_->OnData();
      return 0;
    case WM_COPYDATA: {
      // A link from a second launch of Talestow (see main.cpp).
      auto* data = reinterpret_cast<COPYDATASTRUCT*>(lparam);
      if (data && data->dwData == kOpenLinkMessage && data->lpData && channel_) {
        std::wstring link(static_cast<const wchar_t*>(data->lpData),
                          data->cbData / sizeof(wchar_t));
        channel_->InvokeMethod("open", std::make_unique<flutter::EncodableValue>(
                                           Utf8FromUtf16(link.c_str())));
        return TRUE;
      }
      break;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
