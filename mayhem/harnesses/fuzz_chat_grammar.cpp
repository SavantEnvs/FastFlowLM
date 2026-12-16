// Client tools / tool_choice / response_format -> chat_constraint_request_from_openai -> chat_structural_tag
// -> xgrammar compile (chat_grammar_engine::make) -> accepts(model output), the constrained-decoding path
// every chat request with tools or a JSON schema takes (automodel.cpp -> chat_make_constraint).
// Input: byte 0 picks the model's output format; then the request JSON up to the first '\n'; the rest is
// the model output the grammar is checked against.
// The engine is built per input over a 126-token single-character vocabulary (the same fixture as
// upstream's src/test/chat_tools), so no compiled-grammar cache survives between inputs. The only state
// kept is that tokenizer.json, written once and never changed.
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <exception>
#include <fstream>
#include <string>
#include <unistd.h>
#include <nlohmann/json.hpp>
#include "chat/chat_constraint.hpp"
#include "chat/chat_format.hpp"
#include "chat/chat_grammar.hpp"

using json = nlohmann::ordered_json;
static std::string g_tokenizer_path;

extern "C" int LLVMFuzzerInitialize(int*, char***) {
  const char* tmp = getenv("TMPDIR");
  std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/flm_fuzz_tokenizer_XXXXXX";
  int fd = mkstemp(tmpl.data());
  if (fd < 0) abort();
  close(fd);
  json vocab = json::object();
  for (int c = 1; c < 127; c++) vocab[std::string(1, static_cast<char>(c))] = c;
  json tokenizer = {{"model", {{"type", "BPE"}, {"vocab", vocab}}},
                    {"decoder", {{"type", "Fuse"}}},
                    {"added_tokens", json::array()}};
  std::ofstream(tmpl) << tokenizer.dump();
  g_tokenizer_path = tmpl;
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  if (size < 2) return -1;
  static const chat_format_kind kinds[] = {
      chat_format_kind::CONTENT_ONLY, chat_format_kind::HERMES_JSON, chat_format_kind::QWEN_XML,
      chat_format_kind::LFM2_PYTHONIC, chat_format_kind::GEMMA4,     chat_format_kind::HARMONY,
      chat_format_kind::GLM_XML,      chat_format_kind::INKLING,     chat_format_kind::MINICPM_XML};
  const chat_format_spec spec = chat_format_make(kinds[(data[0] >> 1) % 9], data[0] & 1);
  std::string in(reinterpret_cast<const char*>(data) + 1, size - 1);
  size_t nl = in.find('\n');
  if (nl == std::string::npos) return -1;
  json request = json::parse(in.substr(0, nl), nullptr, /*allow_exceptions=*/false);
  if (request.is_discarded() || !request.is_object()) return -1;  // the server answers 400 before this
  const std::string text = in.substr(nl + 1);
  const json tools = request.contains("tools") ? request["tools"] : json();
  chat_constraint_request req;
  std::string error;
  if (!chat_constraint_request_from_openai(request, tools, req, error)) return 0;
  try {
    if (chat_structural_tag(spec, req).is_null()) return 0;
    chat_vocab vocab;
    vocab.size = 128;
    vocab.tokenizer_json = g_tokenizer_path;
    chat_grammar_engine engine(vocab, spec);
    engine.accepts(spec, req, "", text, error);
  } catch (const std::exception&) {
    // a schema the grammar can't express: the request handler answers it with an error response.
  }
  return 0;
}
