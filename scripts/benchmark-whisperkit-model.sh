#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
model_variant="${1:?usage: benchmark-whisperkit-model.sh MODEL_VARIANT TOKENIZER_DIRECTORY}"
tokenizer_directory="${2:?usage: benchmark-whisperkit-model.sh MODEL_VARIANT TOKENIZER_DIRECTORY}"
model_path="$project_root/.models/whisperkit-coreml/$model_variant"
tokenizer_path="$project_root/.models/tokenizers/$tokenizer_directory"
fixture_path="$project_root/Tests/Fixtures/v1/benchmark/pl"
manifest_path="$fixture_path/manifest.json"
result_path="$project_root/.models/results/$model_variant-polish"
metrics_path="$project_root/.models/results/$model_variant-polish-metrics.json"
time_path="$project_root/.models/results/$model_variant-polish-time.txt"

[[ -f "$model_path/.complete" ]] \
  || {
    echo "Model is incomplete: $model_path" >&2
    exit 1
  }
[[ -f "$tokenizer_path/.complete" ]] \
  || {
    echo "Tokenizer is incomplete: $tokenizer_path" >&2
    exit 1
  }

argmax_root="${ARGMAX_OSS_ROOT:-}"
if [[ -z "$argmax_root" ]]; then
  argmax_root="$(
    find "$HOME/Library/Developer/Xcode/DerivedData" \
      -path '*/SourcePackages/checkouts/argmax-oss-swift' \
      -type d \
      -print \
      -quit
  )"
fi
[[ -d "$argmax_root" ]] \
  || {
    echo "Set ARGMAX_OSS_ROOT to the argmax-oss-swift checkout" >&2
    exit 1
  }

binary="$argmax_root/.build/release/argmax-cli"
if [[ ! -x "$binary" ]]; then
  swift build \
    --package-path "$argmax_root" \
    -c release \
    --product argmax-cli
fi

rm -rf "$result_path"
mkdir -p "$result_path" "$(dirname "$metrics_path")"

/usr/bin/time \
  -l \
  -o "$time_path" \
  "$binary" transcribe \
    --model-path "$model_path" \
    --download-tokenizer-path "$tokenizer_path" \
    --audio-folder "$fixture_path" \
    --language pl \
    --skip-special-tokens \
    --word-timestamps \
    --concurrent-worker-count 1 \
    --chunking-strategy none \
    --report \
    --report-path "$result_path"

wall_seconds="$(
  awk '/ real / { print $1; exit }' "$time_path"
)"
peak_resident_bytes="$(
  awk '/maximum resident set size/ { print $1; exit }' "$time_path"
)"

python3 "$project_root/scripts/evaluate-asr-benchmark.py" \
  --manifest "$manifest_path" \
  --results "$result_path" \
  --output "$metrics_path" \
  --wall-seconds "$wall_seconds" \
  --peak-resident-bytes "$peak_resident_bytes"

echo "Benchmark metrics: $metrics_path"
jq '.summary, .summaryByScenario' "$metrics_path"
