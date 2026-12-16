// /v1/messages request JSON -> flm::anthropic::convert.
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include "anthropic_request.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  auto j = nlohmann::ordered_json::parse(d, d + n, nullptr, false);
  if (j.is_discarded()) return -1;
  try { auto r = flm::anthropic::convert(j); (void)r; } catch (const std::exception&) {}
  return 0;
}
