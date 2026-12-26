#include "../windows/runner/alarm_codec.h"

#include <cstdio>
#include <cstdlib>
#include <string>

namespace {

using shike::Alarm;
using shike::DecodeAlarms;
using shike::EncodeAlarms;
using Alarms = std::vector<Alarm>;
using Bytes = std::vector<uint8_t>;

void Check(bool ok, int line) {
  if (!ok) {
    std::fprintf(stderr, "alarm_codec_test.cpp failed at line %d\n", line);
    std::abort();
  }
}

#define CHECK(expr) Check((expr), __LINE__)

void Reject(const void* data, size_t size) {
  Alarms result{{"keep", 1, 2, 0}};
  CHECK(!DecodeAlarms(data, size, &result));
  CHECK(result.size() == 1 && result.front().id == "keep");
}

void Reject(const Bytes& bytes) {
  Reject(bytes.data(), bytes.size());
}

void TestRoundTrip() {
  const Bytes empty = EncodeAlarms({});
  CHECK(empty.size() == 8);
  Alarms result{{"stale", 0, 0, 0}};
  CHECK(DecodeAlarms(empty.data(), empty.size(), &result));
  CHECK(result.empty());
  Reject(nullptr, 8);
  CHECK(!DecodeAlarms(empty.data(), empty.size(), nullptr));

  constexpr int64_t limit = 8640000000000000LL;
  const Alarms source{{"a", -limit, limit, 0},
                      {"拾刻 · ⏱🌙", 2200000000123LL, -1, 1},
                      {std::string(1024, 'b'), 0, 100, 7}};
  Bytes bytes = EncodeAlarms(source);
  CHECK(!bytes.empty());
  for (size_t size = 0; size < bytes.size(); ++size) {
    Reject(bytes.data(), size);
  }
  bytes.insert(bytes.begin(), 0);
  CHECK(DecodeAlarms(bytes.data() + 1, bytes.size() - 1, &result));
  CHECK(result.size() == source.size());
  for (size_t i = 0; i < source.size(); ++i) {
    CHECK(result[i].id == source[i].id);
    CHECK(result[i].due_ms == source[i].due_ms);
    CHECK(result[i].anchor_ms == source[i].anchor_ms);
    CHECK(result[i].period_days == source[i].period_days);
  }
  CHECK(EncodeAlarms({{"x", limit + 1, 0, 0}}).empty());
  CHECK(EncodeAlarms({{"x", 0, -limit - 1, 1}}).empty());
}

void TestMalformedFields() {
  const Alarm first{"x", 100, 200, 1};
  CHECK(EncodeAlarms({first, first}).empty());
  CHECK(EncodeAlarms({{"", 0, 0, 0}}).empty());
  CHECK(EncodeAlarms({{"x", 0, 0, 2}}).empty());
  CHECK(EncodeAlarms({{"x", 0, 0, -1}}).empty());
  Bytes duplicate = EncodeAlarms({first, {"y", 300, 400, 7}});
  duplicate.back() = 'x';
  Reject(duplicate);

  const Bytes original = EncodeAlarms({first});
  CHECK(original.size() == 33);
  // Corrupt the signature, count, ID length, period, due time or anchor.
  for (size_t offset : {0, 7, 11, 12, 23, 31}) {
    Bytes bytes = original;
    bytes[offset] = 0x7F;
    Reject(bytes);
  }
  Bytes bytes = original;
  bytes[8] = 0;
  bytes.pop_back();
  Reject(bytes);
  bytes = original;
  bytes.push_back(0);
  Reject(bytes);

  const std::vector<std::string> invalid{
      std::string("a\0b", 3), "\x80", "\xC0\x80", "\xC2", "\xE0\x80\x80",
      "\xE1\x80Z", "\xED\xA0\x80", "\xF0\x8F\x80\x80", "\xF4\x90\x80\x80",
      "\xF5\x80\x80\x80"};
  for (const auto& id : invalid) {
    CHECK(EncodeAlarms({{id, 0, 0, 1}}).empty());
    bytes = original;
    bytes[8] = static_cast<uint8_t>(id.size());
    bytes.pop_back();
    bytes.insert(bytes.end(), id.begin(), id.end());
    Reject(bytes);
  }
  CHECK(EncodeAlarms({{std::string(1025, 'a'), 0, 0, 0}}).empty());
  bytes = original;
  bytes[9] = 4;  // 0x0401 = 1025 bytes.
  bytes.resize(32 + 1025, 'x');
  Reject(bytes);
}

void TestSizeLimits() {
  Alarms source;
  for (int i = 0; i < 4096; ++i) {
    std::string id = std::to_string(i);
    id.resize(i == 4095 ? 992 : 1000, 'x');
    source.push_back({id, i, i, 7});
  }
  Bytes bytes = EncodeAlarms(source);
  CHECK(bytes.size() == 4 * 1024 * 1024);
  Alarms result;
  CHECK(DecodeAlarms(bytes.data(), bytes.size(), &result));
  CHECK(result.size() == source.size());
  source.back().id.push_back('x');
  CHECK(EncodeAlarms(source).empty());
  bytes.push_back('x');
  Reject(bytes);

  source.clear();
  for (int i = 0; i < 65536; ++i) {
    source.push_back({std::to_string(i), i, i, 0});
  }
  bytes = EncodeAlarms(source);
  CHECK(DecodeAlarms(bytes.data(), bytes.size(), &result));
  CHECK(result.size() == source.size());
  source.push_back({"extra", 0, 0, 0});
  CHECK(EncodeAlarms(source).empty());
  const Bytes extra = EncodeAlarms({source.back()});
  bytes[4] = 1;  // 65537 records.
  bytes.insert(bytes.end(), extra.begin() + 8, extra.end());
  Reject(bytes);
}

}  // namespace

int main() {
  TestRoundTrip();
  TestMalformedFields();
  TestSizeLimits();
  std::puts("Alarm codec tests passed.");
  return 0;
}
