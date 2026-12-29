#ifndef RUNNER_SPELLING_H_
#define RUNNER_SPELLING_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Answers "languages", "check" and "suggest" with the spelling checker built into
// Windows, which works offline.
void HandleSpelling(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

#endif  // RUNNER_SPELLING_H_
