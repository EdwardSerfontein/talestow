#ifndef RUNNER_SPEECH_H_
#define RUNNER_SPEECH_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <sapi.h>
#include <windows.h>
#include <wrl/client.h>

#include <functional>
#include <memory>
#include <string>

// Reads text aloud with the voices installed in Windows, offline.
class Speech {
 public:
  using Channel = flutter::MethodChannel<flutter::EncodableValue>;
  static constexpr UINT kMessage = WM_APP + 0x54;

  Speech(HWND window, Channel* channel) : window_(window), channel_(channel) {}

  // Answers "voices", "speak", "pause", "resume" and "stopSpeaking". False when the call
  // is about something else.
  bool Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              flutter::MethodResult<flutter::EncodableValue>& result);

  // Tells Dart how far the voice is ("spoken") and when it is done ("finished").
  void OnMessage();

 private:
  bool Prepare();
  void EachVoice(const std::function<bool(ISpObjectToken*, const std::string& id,
                                          const std::string& name)>& found);
  void Silence();

  HWND window_;
  Channel* channel_;
  Microsoft::WRL::ComPtr<ISpVoice> voice_;
  ULONG stream_ = 0;  // what is being read now; events of earlier ones are ignored
  int32_t utterance_ = 0;
  bool paused_ = false;
};

#endif  // RUNNER_SPEECH_H_
