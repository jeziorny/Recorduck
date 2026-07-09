#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
workflow="$project_root/.github/workflows/ci.yml"

fail() {
  echo "CI configuration smoke test failed: $1" >&2
  exit 1
}

[[ -f "$workflow" ]] || fail "GitHub Actions workflow is missing"

ruby -e 'require "yaml"; YAML.load_file(ARGV.fetch(0))' "$workflow" \
  || fail "workflow YAML is invalid"

for required_fragment in \
  "runs-on: macos-26" \
  "actions/checkout@" \
  "bash scripts/test-fast" \
  "bash scripts/test-integration" \
  "actions/upload-artifact@" \
  "TestResults" \
  ".xcresult" \
  "coverage"; do
  rg --fixed-strings "$required_fragment" "$workflow" >/dev/null \
    || fail "workflow is missing: $required_fragment"
done

if rg -n 'pull_request_target|persist-credentials:[[:space:]]*true' "$workflow"; then
  fail "workflow contains an unsafe trigger or checkout setting"
fi

echo "CI configuration smoke test passed."
