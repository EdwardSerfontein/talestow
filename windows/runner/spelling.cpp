#include "spelling.h"

#include <objbase.h>
#include <spellcheck.h>
#include <windows.h>
#include <wrl/client.h>

#include <string>

#include "utils.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

std::string Argument(const EncodableValue* args, const char* name) {
  if (const auto* map = std::get_if<EncodableMap>(args)) {
    auto it = map->find(EncodableValue(name));
    if (it != map->end()) {
      if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
    }
  }
  return {};
}

EncodableList Strings(IEnumString* items) {
  EncodableList out;
  LPOLESTR item = nullptr;
  while (items && items->Next(1, &item, nullptr) == S_OK) {
    out.push_back(EncodableValue(Utf8FromUtf16(item)));
    ::CoTaskMemFree(item);
  }
  return out;
}

ComPtr<ISpellCheckerFactory> Factory() {
  static ComPtr<ISpellCheckerFactory> factory;
  if (!factory) {
    ::CoCreateInstance(__uuidof(SpellCheckerFactory), nullptr, CLSCTX_INPROC_SERVER,
                       IID_PPV_ARGS(&factory));
  }
  return factory;
}

// The checker for [language]; null when Windows has no dictionary for it.
ComPtr<ISpellChecker> Checker(const std::wstring& language) {
  static std::wstring current;
  static ComPtr<ISpellChecker> checker;
  if (checker && language == current) return checker;
  auto factory = Factory();
  BOOL supported = FALSE;
  if (!factory || FAILED(factory->IsSupported(language.c_str(), &supported)) ||
      !supported) {
    return nullptr;
  }
  ComPtr<ISpellChecker> made;
  if (FAILED(factory->CreateSpellChecker(language.c_str(), &made))) return nullptr;
  checker = made;
  current = language;
  return checker;
}

}  // namespace

void HandleSpelling(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const auto& method = call.method_name();
  if (method == "languages") {
    ComPtr<IEnumString> all;
    if (auto factory = Factory()) factory->get_SupportedLanguages(&all);
    result->Success(EncodableValue(Strings(all.Get())));
    return;
  }
  if (method != "check" && method != "suggest") {
    result->NotImplemented();
    return;
  }
  const std::wstring text = Utf16FromUtf8(Argument(call.arguments(), "text"));
  auto checker = Checker(Utf16FromUtf8(Argument(call.arguments(), "language")));
  if (!checker || text.empty()) {
    result->Success(EncodableValue(EncodableList{}));
    return;
  }
  if (method == "suggest") {
    ComPtr<IEnumString> words;
    checker->Suggest(text.c_str(), &words);
    result->Success(EncodableValue(Strings(words.Get())));
    return;
  }
  // Start and length of each misspelled word, one after the other.
  EncodableList out;
  ComPtr<IEnumSpellingError> errors;
  if (SUCCEEDED(checker->Check(text.c_str(), &errors)) && errors) {
    ComPtr<ISpellingError> error;
    while (errors->Next(&error) == S_OK) {
      ULONG start = 0, length = 0;
      error->get_StartIndex(&start);
      error->get_Length(&length);
      out.push_back(EncodableValue(static_cast<int32_t>(start)));
      out.push_back(EncodableValue(static_cast<int32_t>(length)));
      error.Reset();
    }
  }
  result->Success(EncodableValue(out));
}
