// Model output -> chat_parse for every tool-call format (full and partial/streaming).
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include "chat/chat_parser.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  if (n < 2) return -1;
  chat_format_spec spec = chat_format_make(static_cast<chat_format_kind>(d[0] % 9), d[1] & 1);
  chat_parse_options o;
  o.keep_whitespace = d[1] & 2;
  o.reasoning_may_close = d[1] & 4;
  std::string t(reinterpret_cast<const char*>(d) + 2, n - 2);
  try { chat_parse(spec, t, d[1] & 8, o); } catch (const std::exception&) {}
  return 0;
}
