import pathlib
import subprocess
import unittest


PROJECT_ROOT = pathlib.Path(__file__).resolve().parents[2]
CONFIG_SCRIPT = PROJECT_ROOT / "scripts" / "worker-model-config.sh"


class WorkerModelConfigTests(unittest.TestCase):
    def test_resolves_requested_model_tokenizer_and_result(self):
        command = r"""
source "$1"
resolve_worker_model_config "$2" "$3" "$4"
printf '%s\n' "$model_path" "$tokenizer_path" "$result_path"
"""
        completed = subprocess.run(
            [
                "bash",
                "-c",
                command,
                "worker-model-config-test",
                str(CONFIG_SCRIPT),
                str(PROJECT_ROOT),
                "large/model",
                "large-tokenizer",
            ],
            check=True,
            capture_output=True,
            text=True,
        )

        self.assertEqual(
            completed.stdout.splitlines(),
            [
                str(
                    PROJECT_ROOT
                    / ".models"
                    / "whisperkit-coreml"
                    / "large/model"
                ),
                str(
                    PROJECT_ROOT
                    / ".models"
                    / "tokenizers"
                    / "large-tokenizer"
                ),
                str(
                    PROJECT_ROOT
                    / ".models"
                    / "results"
                    / "worker-large-model.json"
                ),
            ],
        )

    def test_rejects_path_traversal(self):
        command = r"""
source "$1"
resolve_worker_model_config "$2" "$3" "$4"
"""
        completed = subprocess.run(
            [
                "bash",
                "-c",
                command,
                "worker-model-config-test",
                str(CONFIG_SCRIPT),
                str(PROJECT_ROOT),
                "../outside",
                "tokenizer",
            ],
            capture_output=True,
            text=True,
        )

        self.assertNotEqual(completed.returncode, 0)
        self.assertIn("invalid model variant", completed.stderr)


if __name__ == "__main__":
    unittest.main()
