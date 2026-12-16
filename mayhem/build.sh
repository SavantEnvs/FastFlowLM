#!/usr/bin/env bash
# mayhem/build.sh — FastFlowLM fuzz harnesses + host-only upstream test suite.
#
# The full `flm` binary needs XRT/NPU runtimes and prebuilt engine libraries, so (like upstream's
# own host-only tests in src/test/{chat_protocols,http_guard,d1_contract,d3_contract}) we compile the
# untrusted-input parsers directly from their sources. Every project source is compiled with
# $SANITIZER_FLAGS $DEBUG_FLAGS into the harness; the tests are built with normal flags.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${STANDALONE_FUZZ_MAIN:?STANDALONE_FUZZ_MAIN must be set (provided by the base image)}"

cd "$SRC"
S="$SRC/src"
C="$S/common"
OUT="$SRC/mayhem/out"           # gitignored (mayhem/.gitignore)
OBJ="$OUT/obj"
mkdir -p "$OUT" "$OBJ"

# Stubs dir first: shadows xrt headers pulled in by typedef.hpp (upstream's own trick).
INC=(-I"$S/test/model_frontend/stubs" -I"$S/include" -I"$S/server")
ARCH=(-mavx2 -mfma -mf16c)
CXXSTD=(-std=c++20 -w)
FUZZ_CXXFLAGS=($SANITIZER_FLAGS $DEBUG_FLAGS -O1 "${CXXSTD[@]}" "${ARCH[@]}" "${INC[@]}")

AUDIO_SRCS=("$C/audio/audio_reader.cpp" "$C/audio/audio_resampler.cpp" "$C/audio/audio_decoder.cpp")
AUDIO_LIBS=(-lopus -lvorbisfile -lvorbis -logg)
IMAGE_SRCS=("$C/image/image_reader.cpp" "$S/include/lodepng/lodepng.cpp")
IMAGE_LIBS=(-ljpeg -lwebp)
CHAT_SRCS=("$C/chat/chat_parser.cpp" "$C/chat/chat_args.cpp" "$C/chat/chat_format.cpp"
           "$C/chat/chat_msg.cpp" "$C/chat/chat_stream.cpp" "$C/chat/chat_continue.cpp")
D1_SRCS=("$C/decision/d1_text.cpp" "$C/decision/d1_parsing.cpp")
IMGPROC_SRCS=("$C/image_process_utils/imageproc.cpp" "$OBJ/imageprocAVX512.o")
MULTIPART_SRCS=("$S/server/multipart.cpp")
GRAMMAR_SRCS=("${CHAT_SRCS[@]}" "$C/chat/chat_constraint.cpp" "$C/chat/chat_gemma4_tools.cpp" "$C/chat/chat_grammar.cpp")

# xgrammar, vendored by the Dockerfile at third_party/xgrammar's pinned commit (read-only sources).
XG="${XGRAMMAR_DIR:-/opt/toolchains/deps/xgrammar/src}"
[ -f "$XG/include/xgrammar/xgrammar.h" ] || { echo "xgrammar sources missing at $XG" >&2; exit 1; }
XG_INC=(-I"$XG/include" -isystem "$XG/3rdparty/picojson" -isystem "$XG/3rdparty/dlpack/include"
        -DXGRAMMAR_ENABLE_CPPTRACE=0)

# Fuzz harness objects that every binary links.
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$OBJ/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OBJ/standalone_main.o"
# Project code compiled to objects (not at a harness's link step) gets libFuzzer's coverage
# instrumentation from -fsanitize=fuzzer-no-link; $LIB_FUZZING_ENGINE only instruments link-step sources.
# These objects are also linked into the -standalone binaries; the ASan runtime supplies the
# __sanitizer_cov_* callbacks there, so without ASan (e.g. SANITIZER_FLAGS= ) they are left uninstrumented.
FUZZ_NOLINK=()
case " $SANITIZER_FLAGS " in *-fsanitize=*address*) FUZZ_NOLINK=(-fsanitize=fuzzer-no-link) ;; esac
# AVX-512 kernels: upstream compiles this one file with AVX-512 flags; callers dispatch on has_avx512f().
$CXX "${FUZZ_CXXFLAGS[@]}" "${FUZZ_NOLINK[@]}" -fopenmp -mavx512f -mavx512dq -mavx512vl -mavx512bw \
     -c "$C/image_process_utils/imageprocAVX512.cpp" -o "$OBJ/imageprocAVX512.o"

# build_target <name> <extra-flags...> -- <sources...> -- <libs...>
PIDS=()
spawn() { "$@" & PIDS+=($!); }
join() { local rc=0 p; for p in "${PIDS[@]}"; do wait "$p" || rc=1; done; PIDS=(); [ $rc -eq 0 ] || { echo "build failed" >&2; exit 1; }; }

# xgrammar objects (as upstream's chat_sources.cmake: every cpp/**/*.cc except tvm_ffi), instrumented.
mkdir -p "$OBJ/xgrammar"
XG_OBJS=()
xg_compile() {
  local rel="${1#"$XG"/cpp/}"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "${FUZZ_NOLINK[@]}" -O1 -std=c++17 -w "${XG_INC[@]}" -c "$1" -o "$OBJ/xgrammar/${rel//\//_}.o"
}
while IFS= read -r f; do
  rel="${f#"$XG"/cpp/}"; XG_OBJS+=("$OBJ/xgrammar/${rel//\//_}.o")
  spawn xg_compile "$f"
done < <(find "$XG/cpp" -name '*.cc' -not -path '*/tvm_ffi/*' | LC_ALL=C sort)
join


build_target() {
  local name="$1"; shift
  local extra=() srcs=() libs=()
  while [ "$1" != "--" ]; do extra+=("$1"); shift; done; shift
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do srcs+=("$1"); shift; done
  [ $# -gt 0 ] && shift
  libs=("$@")
  local h="$SRC/mayhem/harnesses/$name.cpp"
  $CXX "${FUZZ_CXXFLAGS[@]}" "${extra[@]}" $LIB_FUZZING_ENGINE "$h" "${srcs[@]}" "$OBJ/lsan_off.o" \
       "${libs[@]}" -o "$OUT/$name"
  $CXX "${FUZZ_CXXFLAGS[@]}" "${extra[@]}" "$h" "${srcs[@]}" "$OBJ/lsan_off.o" "$OBJ/standalone_main.o" \
       "${libs[@]}" -o "$OUT/$name-standalone"
}

spawn build_target fuzz_audio_reader        -- "${AUDIO_SRCS[@]}" -- "${AUDIO_LIBS[@]}"
spawn build_target fuzz_image_reader        -- "${IMAGE_SRCS[@]}" -- "${IMAGE_LIBS[@]}"
spawn build_target fuzz_chat_parse          -- "${CHAT_SRCS[@]}"
spawn build_target fuzz_anthropic_request   -- "$SRC/mayhem/harnesses/empty.cpp"
spawn build_target fuzz_responses_request   -- "$SRC/mayhem/harnesses/empty.cpp"
join
spawn build_target fuzz_d1_text             -- "${D1_SRCS[@]}"
spawn build_target fuzz_http_guard          -- "$SRC/mayhem/harnesses/empty.cpp"
spawn build_target fuzz_transcript          -- "$SRC/mayhem/harnesses/empty.cpp"
spawn build_target fuzz_imgproc -fopenmp    -- "${IMGPROC_SRCS[@]}"
join
spawn build_target fuzz_gemma4_tools        -- "$C/chat/chat_gemma4_tools.cpp"
spawn build_target fuzz_stream_utf8         -- "${CHAT_SRCS[@]}"
spawn build_target fuzz_multipart -I"$S/pull" -- "${MULTIPART_SRCS[@]}"
spawn build_target fuzz_chat_grammar "${XG_INC[@]}" -- "${GRAMMAR_SRCS[@]}" "${XG_OBJS[@]}"
join
for t in fuzz_audio_reader fuzz_image_reader fuzz_chat_parse fuzz_anthropic_request fuzz_responses_request \
         fuzz_d1_text fuzz_http_guard fuzz_transcript fuzz_imgproc \
         fuzz_gemma4_tools fuzz_stream_utf8 fuzz_multipart fuzz_chat_grammar; do
  [ -x "$OUT/$t" ] && [ -x "$OUT/$t-standalone" ] || { echo "missing $t" >&2; exit 1; }
done

# Upstream host-only test suite, normal flags: the suites of upstream's CPU CI (.github/workflows/
# cpu-tests.yml) that build without an NPU, XRT, network or Rust, with the source sets their
# src/test/*/CMakeLists.txt list.
T="$OUT/tests"; mkdir -p "$T" "$T/xgrammar"
TFLAGS=(-O1 -std=c++20 -w $COVERAGE_FLAGS -I"$S/include")
# Sampler: the stubs dir must come before src/include (shadows xrt headers), as in its CMakeLists.
SFLAGS=(-O1 -std=c++20 -w $COVERAGE_FLAGS -I"$S/test/model_frontend/stubs" -I"$S/include")
FLM_CHAT_SOURCES=("${CHAT_SRCS[@]}" "$C/chat/chat_constraint.cpp" "$C/chat/chat_gemma4_tools.cpp" "$C/chat/chat_grammar.cpp")
# xgrammar again, uninstrumented, for test_chat_tools (upstream links it as flm_xgrammar).
XG_TOBJS=()
xg_tcompile() {
  local rel="${1#"$XG"/cpp/}"
  $CXX -O1 -std=c++17 -w "${XG_INC[@]}" -c "$1" -o "$T/xgrammar/${rel//\//_}.o"
}
while IFS= read -r f; do
  rel="${f#"$XG"/cpp/}"; XG_TOBJS+=("$T/xgrammar/${rel//\//_}.o")
  spawn xg_tcompile "$f"
done < <(find "$XG/cpp" -name '*.cc' -not -path '*/tvm_ffi/*' | LC_ALL=C sort)
spawn $CXX "${TFLAGS[@]}" -I"$S/server" -DGOLDEN_DIR="\"$S/test/chat_protocols/golden\"" \
     "$S/test/chat_protocols/test_chat_protocols.cpp" "$S/test/chat_protocols/test_anthropic.cpp" \
     "${CHAT_SRCS[@]}" -o "$T/test_chat_protocols"
spawn $CXX "${TFLAGS[@]}" -I"$S/server" -DFLM_SERVER_CPP="\"$S/server/server_routes.cpp\"" \
     "$S/test/http_guard/test_http_guard.cpp" -pthread -o "$T/test_http_guard"
spawn $CXX "${TFLAGS[@]}" "$S/test/d1_contract/test_d1_text.cpp" "${D1_SRCS[@]}" -o "$T/test_d1_text"
spawn $CXX "${TFLAGS[@]}" "$S/test/chat_continue/test_chat_continue.cpp" "${CHAT_SRCS[@]}" -o "$T/test_chat_continue"
spawn $CXX "${TFLAGS[@]}" "$S/test/top_k/test_top_k.cpp" -o "$T/test_top_k"
spawn $CXX "${TFLAGS[@]}" -DMESSAGE_ROLES_TEMPLATE_DIR="\"$S/test/message_roles/templates\"" \
     "$S/test/message_roles/test_message_roles.cpp" -o "$T/test_message_roles"
spawn $CXX "${TFLAGS[@]}" "$S/test/prompt_reuse/test_prompt_reuse.cpp" -o "$T/test_prompt_reuse"
spawn $CXX "${TFLAGS[@]}" "$S/test/whisper_window/test_whisper_window.cpp" "$S/include/lodepng/lodepng.cpp" \
     -o "$T/test_whisper_window"
spawn $CXX "${TFLAGS[@]}" "$S/test/auto_route/test_auto_route.cpp" "$C/route/auto_route.cpp" -o "$T/test_auto_route"
spawn $CXX "${SFLAGS[@]}" "$S/test/sampler/test_sampler.cpp" \
     "$C/modules/sampler.cpp" -o "$T/test_sampler_scalar"
spawn $CXX "${SFLAGS[@]}" -DUSEAVX2=1 -mavx2 "$S/test/sampler/test_sampler.cpp" \
     "$C/modules/sampler.cpp" -o "$T/test_sampler_avx2"
join
$CXX "${TFLAGS[@]}" "${XG_INC[@]}" "$S/test/chat_tools/test_chat_tools.cpp" "${FLM_CHAT_SOURCES[@]}" \
     "${XG_TOBJS[@]}" -o "$T/test_chat_tools"
for t in test_chat_protocols test_http_guard test_d1_text test_chat_continue test_chat_tools test_top_k \
         test_message_roles test_prompt_reuse test_whisper_window test_auto_route test_sampler_scalar \
         test_sampler_avx2; do
  [ -x "$T/$t" ] || { echo "missing test $t" >&2; exit 1; }
done

# The other CPU-CI suites whose own CMakeLists build offline here: built by upstream's CMake (CMake takes
# $CC/$CXX; Release, as cpu-tests.yml does) into mayhem/out/tests/cmake/<suite>; test.sh runs ctest there.
CMAKE_SUITES=(cli_switches device_load error_model gemma4_12b_thought http_session local_model_npu
              local_model_oga log_privacy model_config_tolerance model_list_path model_list_platform
              model_residency oga_hipep_linux prefix_slot_cache raw_rgb8)
cmake_suite() {
  cmake -S "$S/test/$1" -B "$T/cmake/$1" -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_FLAGS="$COVERAGE_FLAGS" >/dev/null
  cmake --build "$T/cmake/$1" -j2 >/dev/null
}
for d in "${CMAKE_SUITES[@]}"; do spawn cmake_suite "$d"; done
join
echo "build.sh: done"
