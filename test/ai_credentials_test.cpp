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
  const std::string first = R"({"model":"测试","apiKey":"dummy"})";
  CHECK(invoke("readAiSettings") && value.empty());
  CHECK(invoke("writeAiSettings", EncodableValue(first)));
  CHECK(invoke("readAiSettings") && value == first);
  const std::string limit(CRED_MAX_CREDENTIAL_BLOB_SIZE, 'a');
  CHECK(invoke("writeAiSettings", EncodableValue(limit)));
  CHECK(!invoke("writeAiSettings", EncodableValue(limit + "x")));
  CHECK(error == "ai_settings_too_large");
  CHECK(!invoke("writeAiSettings", EncodableValue(false)));
  CHECK(invoke("readAiSettings") && value == limit);
  CHECK(invoke("writeAiSettings", EncodableValue("")));
  CHECK(invoke("writeAiSettings", EncodableValue("")));
  CHECK(invoke("readAiSettings") && value.empty());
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
