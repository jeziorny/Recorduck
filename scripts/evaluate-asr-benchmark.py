#!/usr/bin/env python3

import argparse
import json
import pathlib
import unicodedata


def normalize(text: str) -> str:
    normalized = unicodedata.normalize("NFKC", text).lower()
    characters = [
        character if character.isalnum() else " "
        for character in normalized
    ]
    return " ".join("".join(characters).split())


def edit_distance(reference: list[str], hypothesis: list[str]) -> int:
    previous = list(range(len(hypothesis) + 1))
    for reference_index, reference_item in enumerate(reference, start=1):
        current = [reference_index]
        for hypothesis_index, hypothesis_item in enumerate(
            hypothesis,
            start=1,
        ):
            substitution_cost = int(reference_item != hypothesis_item)
            current.append(
                min(
                    current[-1] + 1,
                    previous[hypothesis_index] + 1,
                    previous[hypothesis_index - 1] + substitution_cost,
                )
            )
        previous = current
    return previous[-1]


def rounded(value: float) -> float:
    return round(value, 6)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", required=True, type=pathlib.Path)
    parser.add_argument("--results", required=True, type=pathlib.Path)
    parser.add_argument("--output", required=True, type=pathlib.Path)
    parser.add_argument("--wall-seconds", type=float)
    parser.add_argument("--peak-resident-bytes", type=int)
    arguments = parser.parse_args()

    manifest = json.loads(arguments.manifest.read_text())
    entries = []
    total_word_edits = 0
    total_reference_words = 0
    total_character_edits = 0
    total_reference_characters = 0
    total_audio_seconds = 0.0
    total_pipeline_seconds = 0.0
    model_loading_seconds = 0.0
    scenario_totals = {}

    for fixture in manifest["entries"]:
        result_path = arguments.results / (
            pathlib.Path(fixture["file"]).stem + ".json"
        )
        result = json.loads(result_path.read_text())
        ordered_speakers = sorted(
            fixture["speakers"],
            key=lambda speaker: speaker["startSeconds"],
        )
        expected = " ".join(
            manifest["transcripts"][speaker["transcriptID"]]
            for speaker in ordered_speakers
        )
        normalized_reference = normalize(expected)
        normalized_hypothesis = normalize(result["text"])
        reference_words = normalized_reference.split()
        hypothesis_words = normalized_hypothesis.split()
        reference_characters = list(
            normalized_reference.replace(" ", "")
        )
        hypothesis_characters = list(
            normalized_hypothesis.replace(" ", "")
        )
        word_edits = edit_distance(reference_words, hypothesis_words)
        character_edits = edit_distance(
            reference_characters,
            hypothesis_characters,
        )
        timings = result["timings"]
        audio_seconds = float(timings["inputAudioSeconds"])
        pipeline_seconds = float(timings["fullPipeline"])

        total_word_edits += word_edits
        total_reference_words += len(reference_words)
        total_character_edits += character_edits
        total_reference_characters += len(reference_characters)
        total_audio_seconds += audio_seconds
        total_pipeline_seconds += pipeline_seconds
        model_loading_seconds = max(
            model_loading_seconds,
            float(timings["modelLoading"]),
        )
        for scenario in fixture["scenarios"]:
            totals = scenario_totals.setdefault(
                scenario,
                {
                    "fileCount": 0,
                    "wordEdits": 0,
                    "referenceWords": 0,
                    "characterEdits": 0,
                    "referenceCharacters": 0,
                    "audioSeconds": 0.0,
                    "pipelineSeconds": 0.0,
                },
            )
            totals["fileCount"] += 1
            totals["wordEdits"] += word_edits
            totals["referenceWords"] += len(reference_words)
            totals["characterEdits"] += character_edits
            totals["referenceCharacters"] += len(reference_characters)
            totals["audioSeconds"] += audio_seconds
            totals["pipelineSeconds"] += pipeline_seconds

        entries.append(
            {
                "file": fixture["file"],
                "scenarios": fixture["scenarios"],
                "referenceWordCount": len(reference_words),
                "hypothesisWordCount": len(hypothesis_words),
                "wordEditDistance": word_edits,
                "wordErrorRate": rounded(
                    word_edits / max(len(reference_words), 1)
                ),
                "referenceCharacterCount": len(reference_characters),
                "hypothesisCharacterCount": len(hypothesis_characters),
                "characterEditDistance": character_edits,
                "characterErrorRate": rounded(
                    character_edits
                    / max(len(reference_characters), 1)
                ),
                "audioSeconds": rounded(audio_seconds),
                "pipelineSeconds": rounded(pipeline_seconds),
                "realTimeFactor": rounded(
                    pipeline_seconds / max(audio_seconds, 1e-9)
                ),
            }
        )

    report = {
        "schemaVersion": 1,
        "fixtureManifest": str(arguments.manifest),
        "transcriptsStoredInReport": False,
        "summary": {
            "fileCount": len(entries),
            "audioSeconds": rounded(total_audio_seconds),
            "pipelineSeconds": rounded(total_pipeline_seconds),
            "inferenceRealTimeFactor": rounded(
                total_pipeline_seconds / total_audio_seconds
            ),
            "modelLoadingSeconds": rounded(model_loading_seconds),
            "microWordErrorRate": rounded(
                total_word_edits / total_reference_words
            ),
            "microCharacterErrorRate": rounded(
                total_character_edits / total_reference_characters
            ),
        },
        "summaryByScenario": {
            scenario: {
                "fileCount": totals["fileCount"],
                "microWordErrorRate": rounded(
                    totals["wordEdits"] / totals["referenceWords"]
                ),
                "microCharacterErrorRate": rounded(
                    totals["characterEdits"]
                    / totals["referenceCharacters"]
                ),
                "realTimeFactor": rounded(
                    totals["pipelineSeconds"]
                    / totals["audioSeconds"]
                ),
            }
            for scenario, totals in sorted(scenario_totals.items())
        },
        "entries": entries,
    }
    if arguments.wall_seconds is not None:
        report["summary"]["wallSeconds"] = arguments.wall_seconds
        report["summary"]["wallRealTimeFactor"] = rounded(
            arguments.wall_seconds / total_audio_seconds
        )
    if arguments.peak_resident_bytes is not None:
        report["summary"][
            "peakResidentBytes"
        ] = arguments.peak_resident_bytes

    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    )


if __name__ == "__main__":
    main()
