#include "../windows/runner/ai_credentials.h"

#include <flutter/method_result_functions.h>

#include <cstdio>
#include <memory>
#include <string>

namespace {

using flutter::EncodableValue;

bool TestCredentials(wchar_t* target) {
  std::string error;
  std::string value;
  auto invoke = [&](const char* method, const EncodableValue& input = {}) {
    error.clear();
    value.clear();
    int replies = 0;
    flutter::MethodResultFunctions<> result(
        [&](const EncodableValue* response) {
          ++replies;
          if (response) value = std::get<std::string>(*response);
        },
        [&](const std::string& code, const std::string&, const EncodableValue*) {
          ++replies;
          error = code;
        },
        nullptr);
    flutter::MethodCall<> call(method, std::make_unique<EncodableValue>(input));
    shike::ai_credentials::Handle(target, call, &result);
    return replies == 1 && error.empty();
  };

#define CHECK(expr)                                  \
  if (!(expr)) {                                     \
    std::fprintf(stderr, "Failed at %d\n", __LINE__); \
    return false;                                    \
  }
  const std::string first = "test-placeholder";
  CHECK(invoke("readOpenAiKey") && value.empty());
  CHECK(invoke("writeOpenAiKey", EncodableValue(first)));
  CHECK(invoke("readOpenAiKey") && value == first);
  const std::string limit(CRED_MAX_CREDENTIAL_BLOB_SIZE, 'a');
  CHECK(invoke("writeOpenAiKey", EncodableValue(limit)));
  CHECK(!invoke("writeOpenAiKey", EncodableValue(limit + "x")));
  CHECK(error == "openai_key_too_large");
  CHECK(!invoke("writeOpenAiKey", EncodableValue(false)));
  CHECK(invoke("readOpenAiKey") && value == limit);
  CHECK(invoke("writeOpenAiKey", EncodableValue("")));
  CHECK(invoke("writeOpenAiKey", EncodableValue("")));
  CHECK(invoke("readOpenAiKey") && value.empty());
  return true;
}

}  // namespace

int main() {
  std::wstring target = L"Shike/Test/" + std::to_wstring(GetCurrentProcessId()) +
                        L"/" + std::to_wstring(GetTickCount64());
  const bool ok = TestCredentials(target.data());
  if (!ok) {
    CredDeleteW(target.c_str(), CRED_TYPE_GENERIC, 0);
    return 1;
  }
  std::puts("AI credential tests passed.");
  return 0;
}
