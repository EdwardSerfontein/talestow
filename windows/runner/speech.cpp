#include "speech.h"

#include "utils.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

// The classic voices, and the newer ones Windows keeps apart.
const wchar_t* const kVoices[] = {
    L"HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Speech_OneCore\\Voices",
    L"HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Speech\\Voices",
};

template <typename T>
T Argument(const EncodableValue* args, const char* name) {
  if (const auto* map = std::get_if<EncodableMap>(args)) {
    auto it = map->find(EncodableValue(name));
    if (it != map->end()) {
      if (const T* value = std::get_if<T>(&it->second)) return *value;
    }
  }
  return {};
}

}  // namespace

bool Speech::Prepare() {
  if (voice_) return true;
  if (FAILED(::CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_ALL,
                                IID_PPV_ARGS(&voice_)))) {
    return false;
  }
  const ULONGLONG events = SPFEI(SPEI_WORD_BOUNDARY) | SPFEI(SPEI_END_INPUT_STREAM);
  voice_->SetInterest(events, events);
  voice_->SetNotifyWindowMessage(window_, kMessage, 0, 0);
  return true;
}

void Speech::EachVoice(
    const std::function<bool(ISpObjectToken*, const std::string&, const std::string&)>&
        found) {
  for (const wchar_t* where : kVoices) {
    ComPtr<ISpObjectTokenCategory> category;
    ComPtr<IEnumSpObjectTokens> tokens;
    if (FAILED(::CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr, CLSCTX_ALL,
                                  IID_PPV_ARGS(&category))) ||
        FAILED(category->SetId(where, FALSE)) ||
        FAILED(category->EnumTokens(nullptr, nullptr, &tokens)) || !tokens) {
      continue;
    }
    ComPtr<ISpObjectToken> token;
    while (tokens->Next(1, &token, nullptr) == S_OK) {
      LPWSTR id = nullptr;
      LPWSTR name = nullptr;
      token->GetId(&id);
      token->GetStringValue(nullptr, &name);
      bool stop = id && name && found(token.Get(), Utf8FromUtf16(id), Utf8FromUtf16(name));
      ::CoTaskMemFree(id);
      ::CoTaskMemFree(name);
      token.Reset();
      if (stop) return;
    }
  }
}

void Speech::Silence() {
  if (!voice_) return;
  stream_ = 0;
  if (paused_) voice_->Resume();
  paused_ = false;
  voice_->Speak(nullptr, SPF_ASYNC | SPF_PURGEBEFORESPEAK, nullptr);
}

bool Speech::Handle(const flutter::MethodCall<EncodableValue>& call,
                    flutter::MethodResult<EncodableValue>& result) {
  const auto& method = call.method_name();
  if (method == "voices") {
    // Id and name of each voice, one after the other.
    EncodableList out;
    EachVoice([&](ISpObjectToken*, const std::string& id, const std::string& name) {
      out.push_back(EncodableValue(id));
      out.push_back(EncodableValue(name));
      return false;
    });
    result.Success(EncodableValue(out));
  } else if (method == "speak") {
    if (!Prepare()) {
      result.Error("speech", "Windows has no voice to read with.");
      return true;
    }
    Silence();
    const auto wanted = Argument<std::string>(call.arguments(), "voice");
    EachVoice([&](ISpObjectToken* token, const std::string& id, const std::string&) {
      if (id != wanted) return false;
      voice_->SetVoice(token);
      return true;
    });
    voice_->SetRate(Argument<int32_t>(call.arguments(), "rate"));
    utterance_ = Argument<int32_t>(call.arguments(), "id");
    const auto text = Utf16FromUtf8(Argument<std::string>(call.arguments(), "text"));
    if (FAILED(voice_->Speak(text.c_str(), SPF_ASYNC | SPF_IS_NOT_XML, &stream_))) {
      result.Error("speech", "The voice could not start. Is a speaker connected?");
      return true;
    }
    result.Success();
  } else if (method == "pause") {
    if (voice_ && !paused_) voice_->Pause();
    paused_ = voice_ != nullptr;
    result.Success();
  } else if (method == "resume") {
    if (voice_ && paused_) voice_->Resume();
    paused_ = false;
    result.Success();
  } else if (method == "stopSpeaking") {
    Silence();
    result.Success();
  } else {
    return false;
  }
  return true;
}

void Speech::OnMessage() {
  if (!voice_) return;
  SPEVENT event{};
  // Only events without data to free are asked for (see Prepare).
  while (voice_->GetEvents(1, &event, nullptr) == S_OK) {
    if (event.ulStreamNum != stream_) continue;
    if (event.eEventId == SPEI_WORD_BOUNDARY) {
      channel_->InvokeMethod(
          "spoken", std::make_unique<EncodableValue>(EncodableList{
                        EncodableValue(utterance_),
                        EncodableValue(static_cast<int32_t>(event.lParam))}));
    } else if (event.eEventId == SPEI_END_INPUT_STREAM) {
      stream_ = 0;
      channel_->InvokeMethod("finished", std::make_unique<EncodableValue>(utterance_));
    }
  }
}
