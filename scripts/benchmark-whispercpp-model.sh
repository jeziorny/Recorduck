#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
model_file="${1:?usage: benchmark-whispercpp-model.sh MODEL_FILE REPORT_SLUG}"
report_slug="${2:?usage: benchmark-whispercpp-model.sh MODEL_FILE REPORT_SLUG}"
whispercpp_root="$project_root/.models/whisper.cpp-v1.9.1"
binary="$whispercpp_root/build/bin/whisper-cli"
model_path="$project_root/.models/whisper.cpp-models/$model_file"
fixture_path="$project_root/Tests/Fixtures/v1/benchmark/pl"
manifest_path="$fixture_path/manifest.json"
result_root="$project_root/.models/results/$report_slug-polish"
raw_result_path="$result_root/raw"
normalized_result_path="$result_root/normalized"
stderr_path="$result_root/whisper-cli.stderr"
stdout_path="$result_root/whisper-cli.stdout"
time_path="$result_root/time.txt"
metrics_path="$project_root/.models/results/$report_slug-polish-metrics.json"

[[ -x "$binary" ]] || {
  echo "whisper-cli is missing: $binary" >&2
  exit 1
}
[[ -s "$model_path" ]] || {
  echo "whisper.cpp model is missing: $model_path" >&2
  exit 1
}

rm -rf "$result_root"
mkdir -p "$raw_result_path" "$normalized_result_path"

command=(
  "$binary"
  --model "$model_path"
  --language pl
  --threads 4
  --output-json
)
while IFS= read -r fixture_file; do
  stem="${fixture_file%.wav}"
  command+=(
    --file "$fixture_path/$fixture_file"
    --output-file "$raw_result_path/$stem"
  )
done < <(jq -r '.entries[].file' "$manifest_path")

/usr/bin/time \
  -l \
  -o "$time_path" \
  "${command[@]}" \
  >"$stdout_path" \
  2>"$stderr_path"

python3 "$project_root/scripts/convert-whispercpp-benchmark.py" \
  --manifest "$manifest_path" \
  --raw-results "$raw_result_path" \
  --stderr "$stderr_path" \
  --output "$normalized_result_path"

wall_seconds="$(
  awk '/ real / { print $1; exit }' "$time_path"
)"
peak_resident_bytes="$(
  awk '/maximum resident set size/ { print $1; exit }' "$time_path"
)"

python3 "$project_root/scripts/evaluate-asr-benchmark.py" \
  --manifest "$manifest_path" \
  --results "$normalized_result_path" \
  --output "$metrics_path" \
  --wall-seconds "$wall_seconds" \
  --peak-resident-bytes "$peak_resident_bytes"

echo "Benchmark metrics: $metrics_path"
jq '.summary, .summaryByScenario' "$metrics_path"
