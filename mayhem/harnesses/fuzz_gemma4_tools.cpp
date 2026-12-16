// Client messages/tools JSON rewritten for the Gemma4 chat template, plus the continue-turn prompt rewrite.
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include "chat/chat_gemma4_tools.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  if (n < 1) return -1;
  std::string rest(reinterpret_cast<const char*>(d) + 1, n - 1);
  try { gemma4_continue_tool_turn(rest); } catch (const std::exception&) {}
  auto j = nlohmann::ordered_json::parse(rest, nullptr, false);
  if (j.is_discarded()) return 0;
  // The handlers turn std::invalid_argument (and other exceptions) into a 400 response.
  try {
    switch (d[0] % 3) {
      case 0: gemma4_template_tools(j).dump(); break;
      case 1: gemma4_template_messages(gemma4_tool_responses(j)).dump(); break;
      default: gemma4_template_messages(j).dump(); break;
    }
  } catch (const std::exception&) {}
  return 0;
}
