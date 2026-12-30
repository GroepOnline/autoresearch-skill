#!/usr/bin/env bash
# No network, dependencies, Docker, credentials, or real benchmark calls.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/benchmark-baseline.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat > "$tmp/bin/npm" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ "$*" == "run benchmark" ]]
printf '%s\n' 'synthetic secret-like diagnostic: sentinel-do-not-export' >&2
printf '%s\n' 'METRIC custom_secret=1234 direction=neutral'
if [[ "$CASE" != missing_compile ]]; then
  printf '%s\n' 'METRIC tsc_compile_ms=12.34 direction=lower'
fi
if [[ "$CASE" != missing_execution ]]; then
  printf '%s\n' 'METRIC test_execution_ms=23.45 direction=lower'
fi
# In the late-missing case, the first invocation is complete, the second is not.
if [[ "$CASE" != missing_ts && ( "$CASE" != late_missing || ! -e .sample-seen ) ]]; then
  printf '%s\n' 'METRIC test_ts_execution_ms=34.56 direction=lower'
fi
touch .sample-seen
if [[ "$CASE" == malformed_timing ]]; then
  printf '%s\n' 'METRIC test_execution_ms=not-a-number direction=lower'
fi
if [[ "$CASE" == duplicate_timing ]]; then
  printf '%s\n' 'METRIC test_execution_ms=23.45 direction=lower'
fi
printf '%s\n' 'METRIC tsc_success=1 direction=higher'
if [[ "$CASE" == duplicate ]]; then
  printf '%s\n' 'METRIC tsc_success=0 direction=higher'
fi
printf 'METRIC test_success=%s direction=higher\n' "$([[ "$CASE" == red ]] && echo 0 || echo 1)"
printf '%s\n' 'METRIC test_ts_success=1 direction=higher'
if [[ "$CASE" == crash ]]; then exit 7; fi
STUB
chmod +x "$tmp/bin/npm"
export PATH="$tmp/bin:$PATH"

for fixture in green red duplicate crash missing_compile missing_execution missing_ts late_missing malformed_timing duplicate_timing; do
  mkdir "$tmp/$fixture"
  cd "$tmp/$fixture" || exit 1
  rc=0
  CASE="$fixture" bash "$script" > run.log 2>&1 || rc=$?
  if grep -REq 'sentinel-do-not-export|custom_secret' evidence run.log; then
    echo "raw benchmark output leaked in $fixture" >&2
    exit 1
  fi
  case "$fixture" in
    green)
      [[ "$rc" == 0 ]]
      grep -Fqx 'benchmark=PASS' evidence/result.txt
      for sample in 1 2 3; do
        [[ "$(grep -c '=1 direction=higher$' "evidence/sample-$sample.log")" == 3 ]]
        grep -Fqx 'METRIC tsc_compile_ms=12.34 direction=lower' "evidence/sample-$sample.log"
        grep -Fqx 'METRIC test_execution_ms=23.45 direction=lower' "evidence/sample-$sample.log"
        grep -Fqx 'METRIC test_ts_execution_ms=34.56 direction=lower' "evidence/sample-$sample.log"
        grep -Fqx "sample_${sample}=PASS" evidence/result.txt
      done
      ;;
    missing_compile|missing_execution|missing_ts|late_missing)
      if [[ "$rc" == 0 ]]; then
        echo "incomplete timing evidence passed in $fixture" >&2
        exit 1
      fi
      case "$fixture" in
        missing_compile) metric=tsc_compile_ms; sample=1 ;;
        missing_execution) metric=test_execution_ms; sample=1 ;;
        missing_ts) metric=test_ts_execution_ms; sample=1 ;;
        late_missing) metric=test_ts_execution_ms; sample=2 ;;
      esac
      grep -Fqx "sample_${sample}=FAILED_OR_MISSING_${metric}" evidence/result.txt
      [[ ! -e "evidence/sample-$((sample + 1)).log" ]]
      ;;
    red)
      [[ "$rc" != 0 && ! -e evidence/sample-2.log ]]
      grep -Fqx 'sample_1=FAILED_OR_MISSING_test_success' evidence/result.txt
      ;;
    duplicate|crash|malformed_timing|duplicate_timing)
      [[ "$rc" != 0 && ! -e evidence/sample-2.log ]]
      grep -Fqx 'sample_1=COMMAND_OR_METRIC_STREAM_FAILED' evidence/result.txt
      ;;
  esac
  if [[ "$fixture" != green ]]; then
    grep -Fqx 'benchmark=FAIL' evidence/result.txt
  fi
  printf '%s: PASS\n' "$fixture"
done
