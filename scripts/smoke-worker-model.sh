#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
model_variant="${1:-openai_whisper-small_216MB}"
tokenizer_directory="${2:-openai-whisper-small}"
language="${3:-en}"
fixture_dir="$project_root/.models/fixtures"
audio_path="$fixture_dir/jfk.wav"

source "$project_root/scripts/worker-model-config.sh"
resolve_worker_model_config \
  "$project_root" \
  "$model_variant" \
  "$tokenizer_directory"

fail() {
  echo "Worker model smoke test failed: $1" >&2
  exit 1
}

[[ -d "$model_path" ]] || fail "model is missing: $model_path"
[[ -f "$model_path/.complete" ]] \
  || fail "model download is incomplete"
[[ -f "$tokenizer_path/.complete" ]] \
  || fail "tokenizer is missing: $tokenizer_path"

mkdir -p "$fixture_dir"
if [[ ! -s "$audio_path" ]]; then
  curl \
    --fail \
    --location \
    --retry 3 \
    --silent \
    --show-error \
    "https://raw.githubusercontent.com/argmaxinc/argmax-oss-swift/v1.0.0/Tests/WhisperKitTests/Resources/jfk.wav" \
    --output "$audio_path"
fi

NAGRYWACZ_XPC_MODEL_PATH="$model_path" \
NAGRYWACZ_XPC_TOKENIZER_PATH="$tokenizer_path" \
NAGRYWACZ_XPC_AUDIO_PATH="$audio_path" \
NAGRYWACZ_XPC_LANGUAGE="$language" \
NAGRYWACZ_XPC_RESULT_OUTPUT="$result_path" \
  bash "$project_root/scripts/smoke-xpc-target.sh"

echo "Raw worker result: $result_path"
