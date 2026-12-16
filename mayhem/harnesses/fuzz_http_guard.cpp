// HTTP request guard: Origin/Host header checks, CORS, route parsing, JSON body validators.
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>
#include <string_view>
#include <vector>
#include "http_guard.hpp"
extern "C" int LLVMFuzzerTestOneInput(const uint8_t* d, size_t n) {
  // Fields separated by '\n': extra-origins, origin, host, target, json body.
  std::string_view all(reinterpret_cast<const char*>(d), n);
  std::vector<std::string_view> f;
  for (int i = 0; i < 4; ++i) {
    size_t p = all.find('\n');
    if (p == std::string_view::npos) break;
    f.push_back(all.substr(0, p));
    all.remove_prefix(p + 1);
  }
  if (f.size() < 4) return -1;
  std::string_view body = all;
  using namespace flm::http_guard;
  OriginPolicy policy;
  set_extra_origins(policy, f[0]);
  origin_allowed(policy, f[1]);
  host_allowed(policy, f[2]);
  cors_headers(policy, f[1], "content-type, x-api-key", true);
  std::string path = route_path(f[3]);
  model_detail_id(path);
  requires_npu_access("POST", path);
  auto j = ojson::parse(body, nullptr, false);
  if (!j.is_discarded()) {
    try {
      validate_show(j); validate_generate(j); validate_chat(j);
      validate_embeddings(j); validate_rerank(j); validate_cancel_request_id(j);
    } catch (const std::exception&) {}
  }
  return 0;
}
