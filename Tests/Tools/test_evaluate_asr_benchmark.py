import importlib.util
import json
import pathlib
import sys
import tempfile
import unittest


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[2]
MODULE_PATH = PROJECT_ROOT / "scripts" / "evaluate-asr-benchmark.py"
SPEC = importlib.util.spec_from_file_location("asr_evaluator", MODULE_PATH)
assert SPEC is not None and SPEC.loader is not None
EVALUATOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(EVALUATOR)


class ASRBenchmarkEvaluatorTests(unittest.TestCase):
    def test_normalization_preserves_polish_letters_and_removes_punctuation(
        self,
    ):
        self.assertEqual(
            EVALUATOR.normalize("  Żółć, Wi-Fi! [Cisza]  "),
            "żółć wi fi cisza",
        )

    def test_edit_distance_handles_insert_delete_and_substitute(self):
        self.assertEqual(
            EVALUATOR.edit_distance(
                ["ala", "ma", "kota"],
                ["ala", "miała", "psa", "dziś"],
            ),
            3,
        )

    def test_cli_generates_micro_wer_without_transcript_content(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            manifest = root / "manifest.json"
            results = root / "results"
            output = root / "report.json"
            results.mkdir()
            manifest.write_text(
                json.dumps(
                    {
                        "transcripts": {"expected": "Ala ma kota"},
                        "entries": [
                            {
                                "file": "fixture.wav",
                                "scenarios": ["clean"],
                                "speakers": [
                                    {
                                        "startSeconds": 0,
                                        "transcriptID": "expected",
                                    }
                                ],
                            }
                        ],
                    }
                )
            )
            (results / "fixture.json").write_text(
                json.dumps(
                    {
                        "text": "Ala ma psa",
                        "timings": {
                            "inputAudioSeconds": 2,
                            "fullPipeline": 0.5,
                            "modelLoading": 1,
                        },
                    }
                )
            )

            original_argv = sys.argv
            sys.argv = [
                "evaluate-asr-benchmark.py",
                "--manifest",
                str(manifest),
                "--results",
                str(results),
                "--output",
                str(output),
                "--wall-seconds",
                "2",
                "--peak-resident-bytes",
                "100",
            ]
            try:
                EVALUATOR.main()
            finally:
                sys.argv = original_argv

            report = json.loads(output.read_text())
            self.assertAlmostEqual(
                report["summary"]["microWordErrorRate"],
                1 / 3,
                places=6,
            )
            self.assertEqual(
                report["summary"]["inferenceRealTimeFactor"],
                0.25,
            )
            self.assertEqual(report["summary"]["peakResidentBytes"], 100)
            self.assertAlmostEqual(
                report["summaryByScenario"]["clean"][
                    "microWordErrorRate"
                ],
                1 / 3,
                places=6,
            )
            self.assertFalse(report["transcriptsStoredInReport"])
            self.assertNotIn("Ala ma kota", output.read_text())


if __name__ == "__main__":
    unittest.main()
