#ifndef RUNNER_ALARM_CODEC_H_
#define RUNNER_ALARM_CODEC_H_

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <set>
#include <string_view>
#include <utility>
#include <vector>

#include "reminder_schedule.h"

namespace shike {
namespace alarm_codec {

// Windows little-endian wire format, no padding. Each ID follows its fields.
constexpr uint32_t kMagic = 0x314B4853;  // SHK1
constexpr size_t kHeaderBytes = 2 * sizeof(uint32_t);
constexpr size_t kFieldsBytes = 2 * sizeof(uint32_t) + 2 * sizeof(int64_t);
constexpr size_t kMaxPacketBytes = 4 * 1024 * 1024;
constexpr size_t kMaxAlarms = 65536;
constexpr size_t kMaxIdBytes = 1024;
constexpr int64_t kMaxTimeMs = 8640000000000000LL;  // Dart DateTime range.

template <typename T>
inline void Write(uint8_t*& dest, T value) {
  std::memcpy(dest, &value, sizeof(T));
  dest += sizeof(T);
}

template <typename T>
inline T Read(const uint8_t*& src) {
  T value;
  std::memcpy(&value, src, sizeof(T));
  src += sizeof(T);
  return value;
}

inline bool ValidUtf8(std::string_view id) {
  while (!id.empty()) {
    const auto lead = static_cast<uint8_t>(id.front());
    id.remove_prefix(1);
    if (lead > 0 && lead < 0x80) {
      continue;
    }
    if (lead < 0xC2 || lead > 0xF4) {
      return false;
    }
    const size_t n = lead < 0xE0 ? 1 : lead < 0xF0 ? 2 : 3;
    if (id.size() < n) {
      return false;
    }
    // Reject overlong forms, UTF-16 surrogates and values above U+10FFFF.
    const auto next = static_cast<uint8_t>(id.front());
    if ((lead == 0xE0 && next < 0xA0) || (lead == 0xED && next >= 0xA0) ||
        (lead == 0xF0 && next < 0x90) || (lead == 0xF4 && next >= 0x90)) {
      return false;
    }
    for (size_t i = 0; i < n; ++i) {
      if ((id[i] & 0xC0) != 0x80) {
        return false;
      }
    }
    id.remove_prefix(n);
  }
  return true;
}

inline bool Valid(const Alarm& a, std::set<std::string_view>& ids) {
  return !a.id.empty() && a.id.size() <= kMaxIdBytes && ValidUtf8(a.id) &&
         (a.period_days == 0 || a.period_days == 1 || a.period_days == 7) &&
         a.due_ms >= -kMaxTimeMs && a.due_ms <= kMaxTimeMs &&
         a.anchor_ms >= -kMaxTimeMs && a.anchor_ms <= kMaxTimeMs &&
         ids.insert(a.id).second;
}

}  // namespace alarm_codec

inline std::vector<uint8_t> EncodeAlarms(const std::vector<Alarm>& alarms) {
  using namespace alarm_codec;
  if (alarms.size() > kMaxAlarms) {
    return {};
  }
  size_t size = kHeaderBytes;
  std::set<std::string_view> ids;
  for (const auto& a : alarms) {
    if (!Valid(a, ids) || kFieldsBytes + a.id.size() > kMaxPacketBytes - size) {
      return {};
    }
    size += kFieldsBytes + a.id.size();
  }

  std::vector<uint8_t> bytes(size);
  auto* dest = bytes.data();
  Write(dest, kMagic);
  Write(dest, static_cast<uint32_t>(alarms.size()));
  for (const auto& a : alarms) {
    Write(dest, static_cast<uint32_t>(a.id.size()));
    Write(dest, static_cast<int32_t>(a.period_days));
    Write(dest, a.due_ms);
    Write(dest, a.anchor_ms);
    std::memcpy(dest, a.id.data(), a.id.size());
    dest += a.id.size();
  }
  return bytes;
}

inline bool DecodeAlarms(const void* data, size_t size, std::vector<Alarm>* out) {
  using namespace alarm_codec;
  if (!data || !out || size < kHeaderBytes || size > kMaxPacketBytes) {
    return false;
  }
  auto* src = static_cast<const uint8_t*>(data);
  if (Read<uint32_t>(src) != kMagic) {
    return false;
  }
  const auto count = Read<uint32_t>(src);
  size -= kHeaderBytes;
  if (count > kMaxAlarms || count > size / (kFieldsBytes + 1)) {
    return false;
  }

  std::vector<Alarm> alarms;
  alarms.reserve(count);  // Keep string views stable while checking duplicates.
  std::set<std::string_view> ids;
  for (uint32_t i = 0; i < count; ++i) {
    if (size < kFieldsBytes) {
      return false;
    }
    size -= kFieldsBytes;
    const auto length = Read<uint32_t>(src);
    if (!length || length > kMaxIdBytes || length > size) {
      return false;
    }
    auto& a = alarms.emplace_back();
    a.period_days = Read<int32_t>(src);
    a.due_ms = Read<int64_t>(src);
    a.anchor_ms = Read<int64_t>(src);
    a.id.assign(reinterpret_cast<const char*>(src), length);
    if (!Valid(a, ids)) {
      return false;
    }
    src += length;
    size -= length;
  }
  if (size != 0) {
    return false;
  }
  *out = std::move(alarms);
  return true;
}

}  // namespace shike
#endif  // RUNNER_ALARM_CODEC_H_
