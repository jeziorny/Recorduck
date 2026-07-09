#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-ml-isolation.XXXXXX")"
generated_project_dir="$work_dir/project"
derived_data_dir="$work_dir/DerivedData"
build_log="$work_dir/xcodebuild.log"

fail() {
  echo "ML dependency isolation smoke test failed: $1" >&2
  exit 1
}

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

for fragment in \
  "https://github.com/argmaxinc/argmax-oss-swift" \
  "exactVersion: 1.0.0" \
  "product: WhisperKit" \
  "product: SpeakerKit"; do
  rg --fixed-strings "$fragment" "$project_root/project.yml" >/dev/null \
    || fail "project.yml is missing: $fragment"
done

if rg -n 'product:[[:space:]]*(TTSKit|ArgmaxOSS)|products:.*(TTSKit|ArgmaxOSS)' \
  "$project_root/project.yml"; then
  fail "umbrella ArgmaxOSS or TTSKit product is linked"
fi

if rg -n '^[[:space:]]*import[[:space:]]+(WhisperKit|SpeakerKit|TTSKit|ArgmaxOSS)' \
  "$project_root/NagrywaczApp" \
  "$project_root/NagrywaczCore" \
  "$project_root/NagrywaczAudio" \
  "$project_root/NagrywaczAudioHAL" \
  "$project_root/Shared"; then
  fail "ML SDK is imported outside TranscriptionWorker"
fi

for module in WhisperKit SpeakerKit; do
  rg "^[[:space:]]*import[[:space:]]+$module" \
    "$project_root/TranscriptionWorker/Sources" >/dev/null \
    || fail "TranscriptionWorker does not import $module"
done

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
  -scheme Debug \
  -configuration Debug \
  -destination "generic/platform=macOS" \
  -derivedDataPath "$derived_data_dir" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build >"$build_log" 2>&1; then
  tail -200 "$build_log" >&2
  exit 1
fi

app_link_line="$(
  rg --fixed-strings 'Recorduck.app/Contents/MacOS/Recorduck' \
    "$build_log" \
    | rg '/usr/bin/clang ' \
    | tail -1 \
    || true
)"
xpc_link_line="$(
  rg --fixed-strings 'TranscriptionWorker.xpc/Contents/MacOS/TranscriptionWorker' \
    "$build_log" \
    | rg '/usr/bin/clang ' \
    | tail -1 \
    || true
)"

if [[ -z "$app_link_line" || -z "$xpc_link_line" ]]; then
  rg -n 'Ld |/usr/bin/clang ' "$build_log" | tail -30 >&2 || true
  [[ -n "$app_link_line" ]] || fail "application link command was not found"
  [[ -n "$xpc_link_line" ]] || fail "worker link command was not found"
fi

if rg 'WhisperKit|SpeakerKit|TTSKit|ArgmaxOSS' <<<"$app_link_line"; then
  fail "main application link command contains an ML product"
fi
rg 'WhisperKit' <<<"$xpc_link_line" >/dev/null \
  || fail "worker link command does not contain WhisperKit"
rg 'SpeakerKit' <<<"$xpc_link_line" >/dev/null \
  || fail "worker link command does not contain SpeakerKit"
if rg 'TTSKit|ArgmaxOSS' <<<"$xpc_link_line"; then
  fail "worker link command contains an excluded ML product"
fi

echo "ML dependency isolation smoke test passed."
