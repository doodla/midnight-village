"""tool/gen_docs.py: the design system's map of files is made from the code, so it
cannot name a file that is gone.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tool"))
import by_path  # noqa: E402


def load():
    return by_path.load(REPO / "tool" / "gen_docs.py")


class TheKitsMap(unittest.TestCase):
    def setUp(self):
        self.tool = load()
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.tool.ROOT = Path(scratch.name)

    def part(self, path: str, source: str) -> None:
        file = self.tool.ROOT / self.tool.KIT / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(source)

    def test_a_folder_is_one_line_of_its_files(self):
        self.part(
            "primitives/vote_slip.dart",
            "/// A player on the vote's board (09).\nclass VoteSlip extends StatelessWidget {}\n",
        )
        self.part("primitives/seal.dart", "class Seal {}\n")
        self.assertEqual(
            self.tool.kit_parts(),
            "- `primitives/`: `seal`, `vote_slip`\n",
        )

    def test_a_file_with_no_public_part_is_not_listed(self):
        self.part("night/seat.dart", "class Seat {}\n")
        self.part("night/_private.dart", "class _Hidden {}\n")
        self.assertEqual(self.tool.kit_parts(), "- `night/`: `seat`\n")

    def test_folders_keep_the_maps_order_and_nested_files_their_path(self):
        self.part("night/seat.dart", "class Seat {}\n")
        self.part("night/deep/well.dart", "class Well {}\n")
        self.part("primitives/slip.dart", "class Slip {}\n")
        self.assertEqual(
            self.tool.kit_parts(),
            "- `primitives/`: `slip`\n- `night/`: `deep/well`, `seat`\n",
        )

    def test_generated_code_and_the_copy_library_are_not_parts(self):
        self.part("teach/learned_store.g.dart", "/// Made.\nclass LearnedProvider {}\n")
        self.part("copy/copy.dart", "/// Words.\nclass Words {}\n")
        self.assertEqual(self.tool.kit_parts(), "\n")

    def test_a_long_line_is_wrapped_under_the_prose_limit(self):
        for i in range(40):
            self.part(f"skin/piece_number_{i}.dart", f"class PieceNumber{i} {{}}\n")
        lines = self.tool.kit_parts().splitlines()
        self.assertGreater(len(lines), 3)
        self.assertTrue(all(len(line) <= self.tool.LONG for line in lines))
        self.assertTrue(all(line.startswith("  ") for line in lines[1:]))


if __name__ == "__main__":
    unittest.main()
