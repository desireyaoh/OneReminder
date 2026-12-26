#ifndef RUNNER_SPEECH_H_
#define RUNNER_SPEECH_H_

#include <flutter/method_channel.h>
#include <windows.h>
#include <mmsystem.h>

#include <cstdint>
#include <memory>
#include <vector>

namespace shike {

// The main window records one bounded PCM buffer per microphone request.
class Speech {
 public:
  explicit Speech(flutter::BinaryMessenger* messenger);
  ~Speech();

 private:
  using Result = std::unique_ptr<flutter::MethodResult<>>;
  void HandleRequest(const flutter::MethodCall<>& call, Result result);
  bool Start();
  void CloseInput();

  flutter::MethodChannel<> channel_;
  HWAVEIN input_ = nullptr;
  WAVEHDR buffer_{};
  std::vector<uint8_t> pcm_;
};

}  // namespace shike

#endif  // RUNNER_SPEECH_H_
