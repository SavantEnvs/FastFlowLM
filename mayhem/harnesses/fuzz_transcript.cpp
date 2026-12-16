// Whisper output text with timestamp tokens -> segments -> SRT/VTT.
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <string>
#include "whisper/transcript_format.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  if (n < 2) return -1;
  double duration = (d[0] | (d[1] << 8)) / 100.0;
  std::string s(reinterpret_cast<const char*>(d) + 2, n - 2);
  auto seg = transcript::split_segments(s, duration);
  transcript::to_srt(seg);
  transcript::to_vtt(seg);
  return 0;
}
