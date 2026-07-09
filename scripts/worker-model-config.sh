#!/usr/bin/env bash

resolve_worker_model_config() {
  local project_root="${1:?project root is required}"
  local model_variant="${2:?model variant is required}"
  local tokenizer_directory="${3:?tokenizer directory is required}"

  case "/$model_variant/" in
    *"/../"*|*"/./"*)
      echo "invalid model variant: $model_variant" >&2
      return 1
      ;;
  esac
  case "$model_variant" in
    /*)
      echo "invalid model variant: $model_variant" >&2
      return 1
      ;;
  esac
  case "/$tokenizer_directory/" in
    *"/../"*|*"/./"*)
      echo "invalid tokenizer directory: $tokenizer_directory" >&2
      return 1
      ;;
  esac
  case "$tokenizer_directory" in
    /*)
      echo "invalid tokenizer directory: $tokenizer_directory" >&2
      return 1
      ;;
  esac

  local result_slug="${model_variant//\//-}"
  model_path="$project_root/.models/whisperkit-coreml/$model_variant"
  tokenizer_path="$project_root/.models/tokenizers/$tokenizer_directory"
  result_path="$project_root/.models/results/worker-$result_slug.json"
}
