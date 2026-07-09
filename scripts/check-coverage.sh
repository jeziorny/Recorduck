#!/usr/bin/env bash

set -euo pipefail

fail() {
  echo "Coverage gate failed: $1" >&2
  exit 1
}

[[ "$#" -ge 2 ]] \
  || fail "usage: check-coverage.sh RESULT.xcresult TARGET=PERCENT [...]"

result_bundle="$1"
shift

[[ -d "$result_bundle" ]] || fail "result bundle does not exist: $result_bundle"
command -v jq >/dev/null || fail "jq is required"

coverage_json="$(
  xcrun xccov view \
    --report \
    --json \
    "$result_bundle"
)" || fail "xccov could not read $result_bundle"

for rule in "$@"; do
  [[ "$rule" == *=* ]] || fail "invalid threshold rule: $rule"
  target_name="${rule%%=*}"
  threshold="${rule#*=}"

  [[ "$threshold" =~ ^[0-9]+([.][0-9]+)?$ ]] \
    || fail "invalid threshold value in $rule"

  target_json="$(
    jq -c \
      --arg target_name "$target_name" \
      '.targets[] | select(.name == $target_name)' \
      <<<"$coverage_json"
  )"
  [[ -n "$target_json" ]] || fail "target not found: $target_name"

  executable_lines="$(jq -r '.executableLines' <<<"$target_json")"
  if [[ "$executable_lines" -eq 0 ]]; then
    actual_coverage="100"
    display_coverage="N/A (no executable lines)"
  else
    actual_coverage="$(
      jq -r '.lineCoverage * 100' <<<"$target_json"
    )"
    display_coverage="$(
      awk -v value="$actual_coverage" 'BEGIN { printf "%.2f%%", value }'
    )"
  fi

  if ! awk \
    -v actual="$actual_coverage" \
    -v required="$threshold" \
    'BEGIN { exit !(actual >= required) }'; then
    fail "$target_name has $display_coverage; required ${threshold}%"
  fi

  echo "$target_name coverage: $display_coverage (required ${threshold}%)."
done
