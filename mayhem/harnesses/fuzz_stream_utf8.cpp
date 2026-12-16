// Streamed generated text: bytes arrive in arbitrary chunks through wstream_buf (UTF-8 reassembly),
// are sanitized, and are re-parsed incrementally as partial model output (chat_parse partial mode),
// the way the server streams SSE deltas.
#include <cstdint>
#include <cstddef>
#include <exception>
#include <ostream>
#include <sstream>
#include <string>
#include "wstream_buf.hpp"
#include "chat/chat_parser.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  if (n < 3) return -1;
  chat_format_spec spec = chat_format_make(static_cast<chat_format_kind>(d[0] % 9), d[1] & 1);
  const size_t chunk = 1 + d[2] % 16;
  const char* text = reinterpret_cast<const char*>(d) + 3;
  const size_t len = n - 3;
  std::ostringstream sink;
  wstream_buf buf(sink);
  std::ostream os(&buf);
  std::string raw;
  for (size_t off = 0; off < len; off += chunk) {
    size_t k = len - off < chunk ? len - off : chunk;
    os.write(text + off, static_cast<std::streamsize>(k));
    raw.append(text + off, k);
    std::string clean = sanitize_utf8(raw);
    std::string head = clean.substr(0, clean.size() - incomplete_utf8_tail(clean));
    try { chat_parse(spec, head, true, chat_parse_options{}); } catch (const std::exception&) {}
  }
  os.flush();
  try { chat_parse(spec, sink.str(), false, chat_parse_options{}); } catch (const std::exception&) {}
  return 0;
}
