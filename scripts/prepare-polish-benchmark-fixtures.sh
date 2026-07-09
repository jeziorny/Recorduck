#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_root="$project_root/.models/fleurs-pl-dev"
archive="$source_root/dev.tar.gz"
output="$project_root/Tests/Fixtures/v1/benchmark/pl"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/nagrywacz-fleurs.XXXXXX")"

cleanup() {
  rm -rf "$work_dir"
}
trap cleanup EXIT

[[ -f "$source_root/.complete" ]] \
  || {
    echo "FLEURS source is incomplete; run download-fleurs-polish-dev.sh" >&2
    exit 1
  }

source_ids=(
  "3814920372337551057"
  "12840445302622574116"
  "12159517746765388192"
  "6536521165848018040"
  "5821259287758286603"
  "15287214836730084554"
)

members=()
for source_id in "${source_ids[@]}"; do
  members+=("dev/$source_id.wav")
done
tar -xzf "$archive" -C "$work_dir" "${members[@]}"

mkdir -p "$output"

canonicalize() {
  local source="$1"
  local target="$2"
  ffmpeg \
    -hide_banner \
    -loglevel error \
    -y \
    -i "$source" \
    -ar 16000 \
    -ac 1 \
    -c:a pcm_s16le \
    "$target"
}

for source_id in "${source_ids[@]}"; do
  canonicalize \
    "$work_dir/dev/$source_id.wav" \
    "$work_dir/$source_id.wav"
done

female_wifi="$work_dir/3814920372337551057.wav"
male_wifi="$work_dir/12840445302622574116.wav"
female_names="$work_dir/12159517746765388192.wav"
male_population="$work_dir/6536521165848018040.wav"
female_population="$work_dir/5821259287758286603.wav"
male_bishkek="$work_dir/15287214836730084554.wav"

cp "$female_wifi" "$output/01-clean-female-wifi.wav"
cp "$male_wifi" "$output/02-clean-male-wifi.wav"
cp "$female_names" "$output/03-clean-female-names.wav"
cp "$male_bishkek" "$output/04-clean-male-bishkek.wav"

ffmpeg \
  -hide_banner \
  -loglevel error \
  -y \
  -i "$female_wifi" \
  -i "$male_population" \
  -filter_complex '[0:a][1:a]concat=n=2:v=0:a=1[out]' \
  -map '[out]' \
  -ar 16000 \
  -ac 1 \
  -c:a pcm_s16le \
  "$output/05-dialogue-two-speakers.wav"

ffmpeg \
  -hide_banner \
  -loglevel error \
  -y \
  -i "$female_wifi" \
  -i "$male_wifi" \
  -filter_complex \
    '[0:a]volume=0.7[a];[1:a]adelay=1200,volume=0.7[b];[a][b]amix=inputs=2:duration=longest:normalize=0[out]' \
  -map '[out]' \
  -ar 16000 \
  -ac 1 \
  -c:a pcm_s16le \
  "$output/06-overlap-two-speakers.wav"

ffmpeg \
  -hide_banner \
  -loglevel error \
  -y \
  -i "$female_wifi" \
  -i "$male_population" \
  -i "$female_population" \
  -filter_complex '[0:a][1:a][2:a]concat=n=3:v=0:a=1[out]' \
  -map '[out]' \
  -ar 16000 \
  -ac 1 \
  -c:a pcm_s16le \
  "$output/07-dialogue-three-speakers.wav"

ffmpeg \
  -hide_banner \
  -loglevel error \
  -y \
  -i "$output/05-dialogue-two-speakers.wav" \
  -f lavfi \
  -i 'anoisesrc=color=white:amplitude=0.015:seed=42:r=16000:d=30' \
  -filter_complex \
    '[0:a]volume=0.9[speech];[speech][1:a]amix=inputs=2:duration=first:normalize=0[out]' \
  -map '[out]' \
  -ar 16000 \
  -ac 1 \
  -c:a pcm_s16le \
  "$output/08-noisy-dialogue.wav"

ffmpeg \
  -hide_banner \
  -loglevel error \
  -y \
  -i "$male_wifi" \
  -af 'volume=0.18,highpass=f=300,lowpass=f=3400' \
  -ar 16000 \
  -ac 1 \
  -c:a pcm_s16le \
  "$output/09-quiet-telephone-male.wav"

ffmpeg \
  -hide_banner \
  -loglevel error \
  -y \
  -i "$female_names" \
  -i "$male_bishkek" \
  -filter_complex \
    '[0:a]volume=0.7[a];[1:a]adelay=2200,volume=0.7[b];[a][b]amix=inputs=2:duration=longest:normalize=0[out]' \
  -map '[out]' \
  -ar 16000 \
  -ac 1 \
  -c:a pcm_s16le \
  "$output/10-overlap-names-and-male.wav"

echo "Polish benchmark audio ready: $output"
du -sh "$output"
