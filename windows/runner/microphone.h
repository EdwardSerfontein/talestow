#ifndef RUNNER_MICROPHONE_H_
#define RUNNER_MICROPHONE_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <mmsystem.h>

#include <vector>

// Hands what the microphone hears to Dart ("heard"), as 16 kHz mono 16-bit samples.
class Microphone {
 public:
  using Channel = flutter::MethodChannel<flutter::EncodableValue>;

  Microphone(HWND window, Channel* channel) : window_(window), channel_(channel) {}
  ~Microphone() { Close(); }

  // Answers "startMicrophone" and "stopMicrophone". False when the call is about
  // something else.
  bool Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              flutter::MethodResult<flutter::EncodableValue>& result);

  // For MM_WIM_DATA: buffers are full.
  void OnData() { Take(true); }

 private:
  static constexpr int kBuffers = 16;
  static constexpr int kBytes = 3200;  // a tenth of a second

  MMRESULT Open();
  void Close();
  void Take(bool more);

  HWND window_;
  Channel* channel_;
  HWAVEIN wave_ = nullptr;
  WAVEHDR headers_[kBuffers] = {};
  std::vector<char> sound_;
  int next_ = 0;  // the buffer that is filled first
};

#endif  // RUNNER_MICROPHONE_H_
