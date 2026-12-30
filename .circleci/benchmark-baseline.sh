#!/usr/bin/env bash
# Keep only the benchmark's numeric metrics; raw subprocess output is not evidence.
set -euo pipefail
export LC_ALL=C

run_samples() {
  local sample log rc
  for sample in 1 2 3; do
    log="evidence/sample-${sample}.log"
    rc=0
    npm run benchmark 2>&1 | awk '
      /^METRIC (tsc_success|test_success|test_ts_success)=[01] direction=higher$/ ||
      /^METRIC (tsc_compile_ms|test_execution_ms|test_ts_execution_ms)=[0-9]+\.[0-9][0-9] direction=lower$/ ||
      /^METRIC (ts_files|ts_lines)=[0-9]+ direction=neutral$/ ||
      /^METRIC (dependencies|dev_dependencies)=[0-9]+ direction=lower$/ ||
      /^METRIC test_files=[0-9]+ direction=higher$/ {
        split($2, kv, "=")
        if (length(kv[2]) > 15 || ++seen[kv[1]] > 1) invalid=1
        else print
        next
      }
      /^METRIC (tsc_compile_ms|test_execution_ms|test_ts_execution_ms)(=|[[:space:]]|$)/ {
        invalid=1
      }
      END { if (invalid) exit 2 }
    ' > "$log" || rc=$?
    if (( rc != 0 )); then
      printf 'sample_%d=COMMAND_OR_METRIC_STREAM_FAILED\n' "$sample" >> evidence/result.txt
      return 1
    fi
    local metric
    for metric in tsc_success test_success test_ts_success; do
      if ! grep -Fqx "METRIC ${metric}=1 direction=higher" "$log"; then
        printf 'sample_%d=FAILED_OR_MISSING_%s\n' "$sample" "$metric" >> evidence/result.txt
        return 1
      fi
    done
    for metric in tsc_compile_ms test_execution_ms test_ts_execution_ms; do
      if ! grep -Eq "^METRIC ${metric}=[0-9]+\.[0-9][0-9] direction=lower$" "$log"; then
        printf 'sample_%d=FAILED_OR_MISSING_%s\n' "$sample" "$metric" >> evidence/result.txt
        return 1
      fi
    done
    printf 'sample_%d=PASS\n' "$sample" >> evidence/result.txt
  done
}

if [[ ${1:-} == --samples ]]; then
  run_samples
  exit
fi
mkdir -p evidence
: > evidence/result.txt
rc=0
timeout --kill-after=5s 8m bash "$0" --samples || rc=$?
case "$rc" in
  0) printf 'benchmark=PASS\n' >> evidence/result.txt ;;
  124|137) printf 'benchmark=TIME_LIMIT_OR_KILLED\n' >> evidence/result.txt ;;
  *) printf 'benchmark=FAIL\n' >> evidence/result.txt ;;
esac
cat evidence/result.txt
exit "$rc"
