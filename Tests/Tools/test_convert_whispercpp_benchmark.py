import importlib.util
import pathlib
import unittest


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[2]
MODULE_PATH = PROJECT_ROOT / "scripts" / "convert-whispercpp-benchmark.py"
SPEC = importlib.util.spec_from_file_location(
    "whispercpp_converter",
    MODULE_PATH,
)
assert SPEC is not None and SPEC.loader is not None
CONVERTER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CONVERTER)


class WhisperCppBenchmarkConverterTests(unittest.TestCase):
    def test_extracts_and_joins_transcription_segments(self):
        self.assertEqual(
            CONVERTER.extract_text(
                {
                    "transcription": [
                        {"text": " Pierwsze zdanie."},
                        {"text": " Drugie zdanie."},
                    ]
                }
            ),
            "Pierwsze zdanie. Drugie zdanie.",
        )

    def test_parses_load_and_total_timings(self):
        stderr = """
whisper_print_timings:     load time =   123.50 ms
whisper_print_timings:    total time =  2123.75 ms
"""
        self.assertEqual(
            CONVERTER.parse_timings(stderr),
            {
                "modelLoadingSeconds": 0.1235,
                "pipelineSeconds": 2.00025,
            },
        )

    def test_rejects_missing_timing_lines(self):
        with self.assertRaisesRegex(ValueError, "timings"):
            CONVERTER.parse_timings("no timing report")


if __name__ == "__main__":
    unittest.main()
