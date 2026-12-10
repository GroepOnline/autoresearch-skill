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
printf '%s\n' 'METRIC tsc_compile_ms=12.34 direction=lower'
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

for fixture in green red duplicate crash; do
  mkdir "$tmp/$fixture"
  cd "$tmp/$fixture"
  rc=0
  CASE="$fixture" bash "$script" > run.log 2>&1 || rc=$?
  if grep -REq 'sentinel-do-not-export|custom_secret' evidence run.log; then
    echo "raw benchmark output leaked in $fixture" >&2
    exit 1
  fi
  grep -Fqx 'METRIC tsc_compile_ms=12.34 direction=lower' evidence/sample-1.log
  case "$fixture" in
    green)
      [[ "$rc" == 0 ]]
      grep -Fqx 'benchmark=PASS' evidence/result.txt
      for sample in 1 2 3; do
        [[ "$(grep -c '=1 direction=higher$' "evidence/sample-$sample.log")" == 3 ]]
      done
      ;;
    red)
      [[ "$rc" != 0 && ! -e evidence/sample-2.log ]]
      grep -Fqx 'sample_1=FAILED_OR_MISSING_test_success' evidence/result.txt
      ;;
    duplicate|crash)
      [[ "$rc" != 0 && ! -e evidence/sample-2.log ]]
      grep -Fqx 'sample_1=COMMAND_OR_METRIC_STREAM_FAILED' evidence/result.txt
      ;;
  esac
  printf '%s: PASS\n' "$fixture"
done
