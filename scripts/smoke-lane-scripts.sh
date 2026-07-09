#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-lane-scripts.XXXXXX")"
results_dir="$work_dir/TestResults"

fail() {
  echo "Lane script smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

for script in test-fast test-integration test-ml test-all test-lane.sh; do
  [[ -f "$project_root/scripts/$script" ]] \
    || fail "$script is missing"
done

source_digest() {
  find \
    "$project_root/NagrywaczApp" \
    "$project_root/TranscriptionWorker" \
    "$project_root/Shared" \
    "$project_root/NagrywaczCore" \
    "$project_root/NagrywaczAudio" \
    "$project_root/NagrywaczAudioHAL" \
    "$project_root/TestingSupport" \
    "$project_root/Tests" \
    -type f \
    -print0 \
    | sort -z \
    | xargs -0 shasum -a 256 \
    | shasum -a 256 \
    | awk '{ print $1 }'
}

digest_before="$(source_digest)"
NAGRYWACZ_TEST_RESULTS_DIR="$results_dir" \
  bash "$project_root/scripts/test-all"
digest_after="$(source_digest)"

[[ "$digest_before" == "$digest_after" ]] \
  || fail "test scripts modified source files"

result_count="$(
  find "$results_dir" -maxdepth 1 -type d -name '*.xcresult' | wc -l | tr -d ' '
)"
[[ "$result_count" -eq 3 ]] \
  || fail "expected 3 preserved xcresult bundles, found $result_count"

log_count="$(
  find "$results_dir" -maxdepth 1 -type f -name '*.log' | wc -l | tr -d ' '
)"
[[ "$log_count" -eq 3 ]] \
  || fail "expected 3 preserved logs, found $log_count"

if bash "$project_root/scripts/test-lane.sh" invalid >/dev/null 2>&1; then
  fail "invalid lane did not propagate a failure"
fi

echo "Lane script smoke test passed."
