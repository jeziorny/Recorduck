#!/usr/bin/env bash

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_root="$project_root/.models/whisper.cpp-v1.9.1"
model_root="$project_root/.models/whisper.cpp-models"
repository="https://github.com/ggml-org/whisper.cpp.git"
version="v1.9.1"
revision="f049fff95a089aa9969deb009cdd4892b3e74916"

command -v cmake >/dev/null || {
  echo "CMake is required; install it with: brew install cmake" >&2
  exit 1
}

if [[ ! -d "$source_root/.git" ]]; then
  git clone \
    --depth 1 \
    --branch "$version" \
    "$repository" \
    "$source_root"
fi

actual_revision="$(git -C "$source_root" rev-parse HEAD)"
[[ "$actual_revision" == "$revision" ]] || {
  echo \
    "Unexpected whisper.cpp revision: $actual_revision (expected $revision)" \
    >&2
  exit 1
}

cmake \
  -S "$source_root" \
  -B "$source_root/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DWHISPER_BUILD_TESTS=OFF \
  -DWHISPER_BUILD_SERVER=OFF
cmake \
  --build "$source_root/build" \
  --config Release \
  --target whisper-cli \
  -j 8

mkdir -p "$model_root"
models=(
  "base|ggml-base.bin|60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"
  "small-q5_1|ggml-small-q5_1.bin|ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb"
)
for model_record in "${models[@]}"; do
  IFS="|" read -r model_name model_file expected_hash \
    <<< "$model_record"
  model_path="$model_root/$model_file"
  if [[ ! -s "$model_path" ]]; then
    bash "$source_root/models/download-ggml-model.sh" \
      "$model_name" \
      "$model_root"
  fi
  actual_hash="$(shasum -a 256 "$model_path" | awk '{print $1}')"
  [[ "$actual_hash" == "$expected_hash" ]] || {
    echo "Invalid SHA-256 for $model_file" >&2
    exit 1
  }
done

echo "whisper.cpp spike dependencies are ready."
