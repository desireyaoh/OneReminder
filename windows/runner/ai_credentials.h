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
  if (call.method_name() == "readAiSettings") {
    PCREDENTIALW entry = nullptr;
    if (!CredReadW(target, CRED_TYPE_GENERIC, 0, &entry)) {
      if (GetLastError() == ERROR_NOT_FOUND) {
        result->Success(flutter::EncodableValue(""));
      } else {
        result->Error("ai_settings_read", "Cannot read AI settings");
      }
      return;
    }
    flutter::EncodableValue response("");
    auto& json = std::get<std::string>(response);
    if (entry->CredentialBlob && entry->CredentialBlobSize) {
      json.assign(reinterpret_cast<const char*>(entry->CredentialBlob),
                  entry->CredentialBlobSize);
      SecureZeroMemory(entry->CredentialBlob, entry->CredentialBlobSize);
    }
    CredFree(entry);
    result->Success(response);
    SecureZeroMemory(json.data(), json.size());
    return;
  }

  if (call.method_name() != "writeAiSettings") {
    result->NotImplemented();
    return;
  }
  const auto* json = std::get_if<std::string>(call.arguments());
  if (!json) {
    result->Error("ai_settings_argument", "Expected AI settings as a string");
  } else if (json->empty()) {
    if (CredDeleteW(target, CRED_TYPE_GENERIC, 0) ||
        GetLastError() == ERROR_NOT_FOUND) {
      result->Success();
    } else {
      result->Error("ai_settings_delete", "Cannot remove AI settings");
    }
  } else if (json->size() > CRED_MAX_CREDENTIAL_BLOB_SIZE) {
    result->Error("ai_settings_too_large", "AI settings exceed credential limit");
  } else {
    // Replace the endpoint and key together in one per-user, non-roaming entry.
    std::string blob = *json;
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
      result->Error("ai_settings_write", "Cannot save AI settings");
    }
  }
}

}  // namespace ai_credentials

inline void HandleAiCredentials(const flutter::MethodCall<>& call,
                                flutter::MethodResult<>* result) {
  wchar_t target[] = L"Shike/AI/Settings";
  ai_credentials::Handle(target, call, result);
}

}  // namespace shike
#endif  // RUNNER_AI_CREDENTIALS_H_
