#ifndef RUNNER_AI_CREDENTIALS_H_
#define RUNNER_AI_CREDENTIALS_H_

#include <flutter/encodable_value.h>
#include <flutter/method_call.h>
#include <flutter/method_result.h>
#include <windows.h>
#include <wincred.h>

#include <string>
#include <variant>

#pragma comment(lib, "Advapi32.lib")

namespace shike {
namespace ai_credentials {

inline void Handle(wchar_t* target, const flutter::MethodCall<>& call,
                   flutter::MethodResult<>* result) {
  if (call.method_name() == "readOpenAiKey") {
    PCREDENTIALW entry = nullptr;
    if (!CredReadW(target, CRED_TYPE_GENERIC, 0, &entry)) {
      if (GetLastError() == ERROR_NOT_FOUND) {
        result->Success(flutter::EncodableValue(""));
      } else {
        result->Error("openai_key_read", "Cannot read OpenAI key");
      }
      return;
    }
    flutter::EncodableValue response("");
    auto& key = std::get<std::string>(response);
    if (entry->CredentialBlob && entry->CredentialBlobSize) {
      key.assign(reinterpret_cast<const char*>(entry->CredentialBlob),
                  entry->CredentialBlobSize);
      SecureZeroMemory(entry->CredentialBlob, entry->CredentialBlobSize);
    }
    CredFree(entry);
    result->Success(response);
    SecureZeroMemory(key.data(), key.size());
    return;
  }

  if (call.method_name() != "writeOpenAiKey") {
    result->NotImplemented();
    return;
  }
  const auto* key =
      call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
  if (!key) {
    result->Error("openai_key_argument", "Expected OpenAI key as a string");
  } else if (key->empty()) {
    if (CredDeleteW(target, CRED_TYPE_GENERIC, 0) ||
        GetLastError() == ERROR_NOT_FOUND) {
      result->Success();
    } else {
      result->Error("openai_key_delete", "Cannot remove OpenAI key");
    }
  } else if (key->size() > CRED_MAX_CREDENTIAL_BLOB_SIZE) {
    result->Error("openai_key_too_large", "OpenAI key exceeds credential limit");
  } else {
    // Keep the official API key separate from legacy relay credentials.
    std::string blob = *key;
    CREDENTIALW entry{};
    entry.Type = CRED_TYPE_GENERIC;
    entry.TargetName = target;
    entry.Persist = CRED_PERSIST_LOCAL_MACHINE;
    entry.CredentialBlobSize = static_cast<DWORD>(blob.size());
    entry.CredentialBlob = reinterpret_cast<BYTE*>(blob.data());
    const bool saved = CredWriteW(&entry, 0) != FALSE;
    SecureZeroMemory(blob.data(), blob.size());
    if (saved) {
      result->Success();
    } else {
      result->Error("openai_key_write", "Cannot save OpenAI key");
    }
  }
}

}  // namespace ai_credentials

inline void HandleAiCredentials(const flutter::MethodCall<>& call,
                                flutter::MethodResult<>* result) {
  wchar_t target[] = L"Shike/OpenAI/APIKey";
  ai_credentials::Handle(target, call, result);
}

}  // namespace shike
#endif  // RUNNER_AI_CREDENTIALS_H_
