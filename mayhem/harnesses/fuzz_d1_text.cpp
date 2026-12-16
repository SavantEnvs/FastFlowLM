// Decision (D1) document text: UTF-8 decode, casefold, number/unit/date parsing.
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include <string_view>
#include "decision/d1_text.hpp"
#include "decision/d1_parsing.hpp"
using namespace flm::d1;
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  std::string_view all(reinterpret_cast<const char*>(d), n);
  size_t cut = all.find('\0');
  std::string_view a = all.substr(0, cut);
  std::string_view b = cut == std::string_view::npos ? std::string_view() : all.substr(cut + 1);
  try {
    text::ustr t = text::from_utf8(a);
    text::ustr ctx = text::from_utf8(b);
    text::casefold(t);
    text::fold(t);
    auto unit = parsing::written_unit(t);
    parsing::parse_number(t, ctx, unit);
    parsing::parse_date(t, ctx);
  } catch (const std::exception&) {}
  return 0;
}
