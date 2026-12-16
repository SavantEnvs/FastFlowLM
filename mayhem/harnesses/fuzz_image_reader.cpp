// Request images (raw bytes or base64) -> ImageReader validate/decode/resize,
// as the OpenAI/Anthropic image content blocks are handled.
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include "image/image_reader.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  if (size < 1) return -1;
  // A fresh reader per input: its ImageMemoryPool hands out recycled blocks from larger buckets,
  // so a shared pool would let earlier inputs decide whether an overflow hits an ASan redzone.
  ImageReader reader;
  const bool as_base64 = data[0] & 1;
  std::string s(reinterpret_cast<const char*>(data) + 1, size - 1);
  image_data_t img;
  bool ok = false;
  if (as_base64) {
    // base64::from_base64 throws std::runtime_error on malformed text by design; the request
    // handlers turn exceptions into an error response.
    try { ok = reader.load_image_base64(s, img); } catch (const std::exception&) { return 0; }
  } else {
    std::string why;
    reader.validate_image_bytes(s, why);
    ok = reader.load_image_bytes(s, img);
  }
  if (ok) {
    image_data_t out;
    if (reader.resize_image(img, 32, 24, out)) reader.recycle(out);
    reader.recycle(img);
  }
  return 0;
}
