// /v1/responses request JSON -> flm::responses::to_chat_request + OpenAI parameter validation.
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include "responses_request.hpp"
#include "openai_generation_params.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  auto j = nlohmann::ordered_json::parse(d, d + n, nullptr, false);
  if (j.is_discarded()) return -1;
  try { auto r = flm::responses::to_chat_request(j); (void)r.dump(); } catch (const std::exception&) {}
  try { flm::openai::validate_generation_params(j, true); flm::openai::validate_generation_params(j, false); } catch (const std::exception&) {}
  return 0;
}
