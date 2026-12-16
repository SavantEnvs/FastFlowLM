#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Upstream's host-only test programs (built by mayhem/build.sh with normal flags). Each one checks
# known-answer outputs itself (golden SSE/JSON streams, 11k D1 text-parsing cases, guard decisions) and
# prints a summary line; a test passes only if it exits 0 AND prints that summary.
T="$SRC/mayhem/out/tests"
S="$SRC/src"
passed=0; failed=0
run_test() {  # run_test <name> <expected-summary-regex> [args...]
  local name="$1" want="$2"; shift 2
  if [ ! -x "$T/$name" ]; then echo "FAIL $name: binary missing (build.sh bug)"; failed=$((failed+1)); return; fi
  local out rc
  out=$(cd "$T" && "./$name" "$@" 2>&1); rc=$?
  if [ $rc -eq 0 ] && printf '%s\n' "$out" | grep -Eq "$want"; then
    echo "PASS $name"; passed=$((passed+1))
  else
    printf '%s\n' "$out" | tail -20; echo "FAIL $name (rc=$rc)"; failed=$((failed+1))
  fi
}
run_test test_chat_protocols '^chat protocol tests passed$'
run_test test_http_guard '^all passed$'
run_test test_d1_text '^[1-9][0-9]* cases, 0 failures$' "$S/test/d1_contract/fixtures/text.jsonl"
run_test test_chat_continue '^all checks passed$'
run_test test_chat_tools '^all checks passed$'
run_test test_top_k '^test_top_k: PASS$'
run_test test_message_roles '^all message role checks passed$'
run_test test_prompt_reuse '^all passed$'
run_test test_whisper_window '^PASS all whisper window tests$'
run_test test_auto_route '^PASS all auto_route tests$'
run_test test_sampler_scalar '^0 of [1-9][0-9]* tests failed$'
run_test test_sampler_avx2 '^0 of [1-9][0-9]* tests failed$'

# Suites built by upstream's own CMakeLists (build.sh): ctest must report every test passed.
run_ctest() {  # run_ctest <suite>
  local d="$T/cmake/$1" out rc
  if [ ! -f "$d/CTestTestfile.cmake" ]; then echo "FAIL $1: not built (build.sh bug)"; failed=$((failed+1)); return; fi
  out=$(ctest --test-dir "$d" --output-on-failure 2>&1); rc=$?
  if [ $rc -eq 0 ] && printf '%s\n' "$out" | grep -Eq '^100% tests passed, 0 tests failed out of [1-9][0-9]*$'; then
    echo "PASS $1"; passed=$((passed+1))
  else
    printf '%s\n' "$out" | tail -20; echo "FAIL $1 (rc=$rc)"; failed=$((failed+1))
  fi
}
for d in cli_switches device_load error_model gemma4_12b_thought http_session local_model_npu \
         local_model_oga log_privacy model_config_tolerance model_list_path model_list_platform \
         model_residency oga_hipep_linux prefix_slot_cache raw_rgb8; do
  run_ctest "$d"
done

emit_ctrf "flm-host-tests" "$passed" "$failed" 0
