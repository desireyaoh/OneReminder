#include "speech.h"

#include <flutter/standard_method_codec.h>

#include <utility>

namespace shike {
namespace {

constexpr DWORD kRate = 16000;
constexpr DWORD kMaxBytes = kRate * 2 * 30;

}  // namespace

Speech::Speech(flutter::BinaryMessenger* messenger)
    : channel_(messenger, "shike/speech",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, Result result) {
    HandleRequest(call, std::move(result));
  });
}

Speech::~Speech() {
  channel_.SetMethodCallHandler(nullptr);
  CloseInput();
}

bool Speech::Start() {
  WAVEFORMATEX format{WAVE_FORMAT_PCM, 1, kRate, kRate * 2, 2, 16, 0};
  if (waveInOpen(&input_, WAVE_MAPPER, &format, 0, 0, CALLBACK_NULL) !=
      MMSYSERR_NOERROR) {
    input_ = nullptr;
    return false;
  }
  // A single bounded buffer needs no callbacks. waveInReset returns the
  // partially filled buffer and sets dwBytesRecorded on an early stop.
  pcm_.resize(kMaxBytes);
  buffer_ = {};
  buffer_.lpData = reinterpret_cast<char*>(pcm_.data());
  buffer_.dwBufferLength = kMaxBytes;
  if (waveInPrepareHeader(input_, &buffer_, sizeof(buffer_)) ||
      waveInAddBuffer(input_, &buffer_, sizeof(buffer_)) ||
      waveInStart(input_)) {
    CloseInput();
    pcm_.clear();
    return false;
  }
  return true;
}

void Speech::CloseInput() {
  if (input_) {
    waveInReset(input_);
    waveInUnprepareHeader(input_, &buffer_, sizeof(buffer_));
    waveInClose(input_);
    input_ = nullptr;
  }
}

void Speech::HandleRequest(const flutter::MethodCall<>& call, Result result) {
  if (call.method_name() == "cancel") {
    CloseInput();
    pcm_.clear();
    result->Success();
  } else if (call.method_name() == "start") {
    if (input_) {
      result->Error("busy", "正在录音。");
    } else if (!Start()) {
      result->Error("microphone", "无法录音，请检查默认麦克风和 Windows 麦克风权限。");
    } else {
      result->Success();
    }
  } else if (call.method_name() == "stop") {
    if (!input_) {
      result->Error("recording", "录音已结束，请重试。");
      return;
    }
    CloseInput();
    if (buffer_.dwBytesRecorded > kMaxBytes) {
      pcm_.clear();
      result->Error("recording", "录音数据异常，请重新录音。");
      return;
    }
    pcm_.resize(buffer_.dwBytesRecorded);
    result->Success(flutter::EncodableValue(pcm_));
    pcm_.clear();
  } else {
    result->NotImplemented();
  }
}

}  // namespace shike
