#include "microphone.h"

#include <memory>

using flutter::EncodableValue;

bool Microphone::Handle(const flutter::MethodCall<EncodableValue>& call,
                        flutter::MethodResult<EncodableValue>& result) {
  if (call.method_name() == "startMicrophone") {
    Close();
    const MMRESULT error = Open();
    if (error == MMSYSERR_NOERROR) {
      result.Success();
    } else {
      Close();
      result.Error("microphone",
                   error == MMSYSERR_BADDEVICEID || error == MMSYSERR_NODRIVER
                       ? "No microphone was found."
                       : "The microphone can't be used. Check Windows Settings > Privacy & "
                         "security > Microphone, and that desktop apps are allowed.");
    }
    return true;
  }
  if (call.method_name() == "stopMicrophone") {
    if (wave_) {
      ::waveInReset(wave_);  // gives back the buffer that is partly full
      Take(false);
      Close();
    }
    result.Success();
    return true;
  }
  return false;
}

MMRESULT Microphone::Open() {
  WAVEFORMATEX format{};
  format.wFormatTag = WAVE_FORMAT_PCM;
  format.nChannels = 1;
  format.nSamplesPerSec = 16000;
  format.wBitsPerSample = 16;
  format.nBlockAlign = 2;
  format.nAvgBytesPerSec = 32000;
  MMRESULT error = ::waveInOpen(&wave_, WAVE_MAPPER, &format,
                                reinterpret_cast<DWORD_PTR>(window_), 0, CALLBACK_WINDOW);
  if (error != MMSYSERR_NOERROR) {
    wave_ = nullptr;
    return error;
  }
  sound_.assign(kBuffers * kBytes, 0);
  next_ = 0;
  for (int i = 0; i < kBuffers; i++) {
    headers_[i] = WAVEHDR{};
    headers_[i].lpData = sound_.data() + i * kBytes;
    headers_[i].dwBufferLength = kBytes;
    error = ::waveInPrepareHeader(wave_, &headers_[i], sizeof(WAVEHDR));
    if (error == MMSYSERR_NOERROR) {
      error = ::waveInAddBuffer(wave_, &headers_[i], sizeof(WAVEHDR));
    }
    if (error != MMSYSERR_NOERROR) return error;
  }
  return ::waveInStart(wave_);
}

void Microphone::Take(bool more) {
  if (!wave_) return;  // a message from before it was closed
  for (int n = 0; n < kBuffers && (headers_[next_].dwFlags & WHDR_DONE); n++) {
    WAVEHDR& h = headers_[next_];
    if (h.dwBytesRecorded > 0) {
      const auto* from = reinterpret_cast<const uint8_t*>(h.lpData);
      channel_->InvokeMethod("heard", std::make_unique<EncodableValue>(std::vector<uint8_t>(
                                          from, from + h.dwBytesRecorded)));
    }
    h.dwFlags &= ~WHDR_DONE;
    h.dwBytesRecorded = 0;
    if (more) ::waveInAddBuffer(wave_, &h, sizeof(WAVEHDR));
    next_ = (next_ + 1) % kBuffers;
  }
}

void Microphone::Close() {
  if (!wave_) return;
  ::waveInReset(wave_);
  for (WAVEHDR& h : headers_) {
    if (h.dwFlags & WHDR_PREPARED) ::waveInUnprepareHeader(wave_, &h, sizeof(WAVEHDR));
  }
  ::waveInClose(wave_);
  wave_ = nullptr;
}
