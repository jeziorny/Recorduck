#!/usr/bin/env python3

import argparse
import json
import pathlib
import re


LOAD_PATTERN = re.compile(
    r"whisper_print_timings:\s+load time\s*=\s*([0-9.]+)\s*ms"
)
TOTAL_PATTERN = re.compile(
    r"whisper_print_timings:\s+total time\s*=\s*([0-9.]+)\s*ms"
)


def extract_text(report: dict) -> str:
    segments = report.get("transcription")
    if not isinstance(segments, list):
        raise ValueError("whisper.cpp report has no transcription array")
    return " ".join(
        str(segment.get("text", "")).strip()
        for segment in segments
        if str(segment.get("text", "")).strip()
    )


def parse_timings(stderr: str) -> dict[str, float]:
    load_matches = LOAD_PATTERN.findall(stderr)
    total_matches = TOTAL_PATTERN.findall(stderr)
    if not load_matches or not total_matches:
        raise ValueError("whisper.cpp timings are missing")

    load_seconds = float(load_matches[-1]) / 1000
    total_seconds = float(total_matches[-1]) / 1000
    return {
        "modelLoadingSeconds": load_seconds,
        "pipelineSeconds": max(total_seconds - load_seconds, 0),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=pathlib.Path, required=True)
    parser.add_argument("--raw-results", type=pathlib.Path, required=True)
    parser.add_argument("--stderr", type=pathlib.Path, required=True)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    args = parser.parse_args()

    manifest = json.loads(args.manifest.read_text())
    timings = parse_timings(args.stderr.read_text())
    entries = manifest["entries"]
    total_audio_seconds = sum(
        float(entry["durationSeconds"]) for entry in entries
    )
    if total_audio_seconds <= 0:
        raise ValueError("fixture audio duration must be positive")

    args.output.mkdir(parents=True, exist_ok=True)
    for entry in entries:
        source = args.raw_results / (
            pathlib.Path(entry["file"]).stem + ".json"
        )
        report = json.loads(source.read_text())
        duration = float(entry["durationSeconds"])
        allocated_pipeline = (
            timings["pipelineSeconds"] * duration / total_audio_seconds
        )
        normalized = {
            "text": extract_text(report),
            "timings": {
                "inputAudioSeconds": duration,
                "fullPipeline": allocated_pipeline,
                "modelLoading": timings["modelLoadingSeconds"],
                "allocation": "proportionalByAudioDuration",
            },
        }
        destination = args.output / source.name
        destination.write_text(
            json.dumps(
                normalized,
                ensure_ascii=False,
                indent=2,
                sort_keys=True,
            )
            + "\n"
        )


if __name__ == "__main__":
    main()
