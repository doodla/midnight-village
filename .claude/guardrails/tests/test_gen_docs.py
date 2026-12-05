"""tool/gen_docs.py: the design system's map of parts is made from the code, so it
cannot say what the code does not.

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

    def test_a_part_is_its_file_its_names_and_its_own_first_sentence(self):
        self.part(
            "primitives/vote_slip.dart",
            "/// How a slip lies.\nenum SlipPose { flat, lifted }\n\n"
            "/// A player on the vote's board (09). Pressed, it sinks.\n"
            "///\n/// - picked: it lifts.\n@immutable\n"
            "class VoteSlip extends StatelessWidget {}\n"
            "class _Seal {}\n",
        )
        self.assertEqual(
            self.tool.kit_parts(),
            "In `frontend/lib/design_system/primitives/`:\n\n"
            "- `vote_slip.dart`: `SlipPose`, `VoteSlip`. A player on the vote's board (09).\n",
        )

    def test_a_part_with_no_doc_comment_is_only_its_names_and_path(self):
        self.part("night/seat.dart", "class Seat {}\nvoid seatOf(int at) {}\n")
        self.assertEqual(
            self.tool.kit_parts(),
            "In `frontend/lib/design_system/night/`:\n\n- `seat.dart`: `Seat`, `seatOf`\n",
        )

    def test_each_folder_is_named_once_above_its_files(self):
        self.part("night/seat.dart", "class Seat {}\n")
        self.part("night/deep/well.dart", "class Well {}\n")
        self.part("primitives/slip.dart", "class Slip {}\n")
        self.assertEqual(
            self.tool.kit_parts(),
            "In `frontend/lib/design_system/primitives/`:\n\n- `slip.dart`: `Slip`\n\n"
            "In `frontend/lib/design_system/night/`:\n\n"
            "- `deep/well.dart`: `Well`\n- `seat.dart`: `Seat`\n",
        )

    def test_generated_code_and_the_copy_library_are_not_parts(self):
        self.part("teach/learned_store.g.dart", "/// Made.\nclass LearnedProvider {}\n")
        self.part("copy/copy.dart", "/// Words.\nclass Words {}\n")
        self.assertEqual(self.tool.kit_parts(), "\n")

    def test_a_long_line_is_wrapped_under_the_prose_limit(self):
        names = "\n".join(f"class Piece{i} {{}}" for i in range(30))
        self.part("skin/pieces.dart", names)
        lines = self.tool.kit_parts().splitlines()
        self.assertGreater(len(lines), 3)
        self.assertTrue(all(len(line) <= self.tool.LONG for line in lines))
        self.assertTrue(all(line.startswith("  ") for line in lines[3:]))


if __name__ == "__main__":
    unittest.main()
