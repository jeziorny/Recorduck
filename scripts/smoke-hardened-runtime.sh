#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-hardened-runtime.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
build_log="$work_dir/xcodebuild.log"

fail() {
  echo "Hardened runtime smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

mkdir -p "$generated_project_dir"
for source_dir in NagrywaczApp TranscriptionWorker Shared NagrywaczCore NagrywaczAudio NagrywaczAudioHAL TestingSupport Tests TestPlans; do
  ln -s "$project_root/$source_dir" "$generated_project_dir/$source_dir"
done

xcodegen \
  --spec "$project_root/project.yml" \
  --project "$generated_project_dir" \
  --project-root "$project_root" \
  --quiet

if ! xcodebuild \
  -project "$generated_project_dir/Nagrywacz.xcodeproj" \
  -scheme Release \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -derivedDataPath "$derived_data_dir" \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGNING_REQUIRED=YES \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY=- \
  DEVELOPMENT_TEAM= \
  build >"$build_log" 2>&1; then
  tail -200 "$build_log" >&2
  exit 1
fi

app_path="$derived_data_dir/Build/Products/Release/Recorduck.app"
xpc_path="$app_path/Contents/XPCServices/TranscriptionWorker.xpc"

for bundle in "$app_path" "$xpc_path"; do
  [[ -d "$bundle" ]] || fail "signed bundle is missing: $bundle"

  signature_details="$(codesign -dvv "$bundle" 2>&1)"
  rg 'flags=.*runtime' <<<"$signature_details" >/dev/null \
    || fail "hardened runtime is not active for $bundle"

  entitlements="$(codesign -d --entitlements :- "$bundle" 2>/dev/null || true)"
  if rg --fixed-strings 'com.apple.security.app-sandbox' <<<"$entitlements"; then
    fail "App Sandbox entitlement is present in $bundle"
  fi
done

echo "Hardened runtime smoke test passed."
