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

# cbsd ships no unit tests for its C helpers (tests/ is shunit2 against a live jail/bhyve host), so
# this oracle is a known-answer suite: every helper, built by build.sh with the normal flags into
# mayhem/out/test/, runs on each of its committed sample inputs (mayhem/<target>/testsuite/) with
# the same arguments its Mayhem target uses, and its stdout plus exit code must match the golden
# file mayhem/tests/expected/<target>/<input>.out byte for byte.
BIN="$SRC/mayhem/out/test"
EXP="$SRC/mayhem/tests/expected"
for b in elf_tables dump_iscsi_discovery dump_cpu_topology efivar sipcalc merge updateconf imghelper cbsdsh; do
  [ -x "$BIN/$b" ] || { echo "missing $BIN/$b: run mayhem/build.sh first" >&2; emit_ctrf cbsd-known-answer 0 1; exit 1; }
done

# target -> command line (the input file is appended), as in mayhem/Mayhemfile_<target>, except
# cbsdsh: its Mayhem target only parses the script (`-n`), the oracle executes it.
# cbsdsh refuses to start without a workdir; none is needed to run a plain script.
export workdir=/nonexistent
declare -A CMD=(
  [elf-tables]="elf_tables --osname --ver --freebsdver --arch --wordsize"
  [dump-iscsi-discovery]="dump_iscsi_discovery"
  [dump-cpu-topology]="dump_cpu_topology"
  [efivar]="efivar"
  [sipcalc]="sipcalc"
  [merge]="merge"
  [updateconf]="updateconf"
  [imghelper]="imghelper --start ___NCSTART_HEADER=1 --end ___NCSTOP_HEADER=1 --infile"
  [cbsdsh]="cbsdsh"
)

passed=0 failed=0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/cbsd-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
for t in elf-tables dump-iscsi-discovery dump-cpu-topology efivar sipcalc merge updateconf imghelper cbsdsh; do
  for exp in "$EXP/$t"/*.out; do
    [ -f "$exp" ] || continue
    in="$SRC/mayhem/$t/testsuite/$(basename "$exp" .out)"
    read -r -a argv <<< "${CMD[$t]}"
    exe="$BIN/${argv[0]}"
    ( cd "$tmp" && "$exe" "${argv[@]:1}" "$in" 2>/dev/null; echo "rc=$?" ) > "$tmp/got"
    if cmp -s "$exp" "$tmp/got"; then
      passed=$((passed + 1))
    else
      failed=$((failed + 1))
      echo "FAIL $t $(basename "$in")"; diff "$exp" "$tmp/got" | head -20
    fi
  done
done
echo "known-answer tests: $passed passed, $failed failed"
emit_ctrf cbsd-known-answer "$passed" "$failed"
