// /v1/audio/transcriptions upload -> parse_multipart (src/server/multipart.cpp), as server_routes.cpp
// calls it. Input: first line = the Content-Type header value (carries "boundary="), rest = the body.
#include <cstddef>
#include <cstdint>
#include <exception>
#include <string>
#include "multipart.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  std::string in(reinterpret_cast<const char*>(data), size);
  size_t nl = in.find('\n');
  if (nl == std::string::npos) return -1;
  http::request<http::string_body> req{http::verb::post, "/v1/audio/transcriptions", 11};
  try {
    req.set(http::field::content_type, in.substr(0, nl));
  } catch (const std::exception&) {
    return -1;  // Beast rejects header values a real HTTP parser would never deliver
  }
  req.body() = in.substr(nl + 1);
  try {
    auto parts = parse_multipart(req);
    // The route reads these fields next.
    volatile size_t n = parts["model"].content.size() + parts["file"].content.size();
    (void)n;
  } catch (const std::exception&) {
    // server_routes.cpp turns any exception from parse_multipart into a 400 response.
  }
  return 0;
}
