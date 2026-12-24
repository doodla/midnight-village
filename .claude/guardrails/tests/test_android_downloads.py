"""The Android build fetches gigabytes from other people's servers; a busy one held a release
back (#505). Held here: what it fetched is kept by one shared step that asks twice, a hanging
answer is given up after minutes, and Gradle is told to try again by names it really reads.

Run with: uv run --no-project python .claude/guardrails/tests/test_android_downloads.py
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
STEP = ROOT / ".github/actions/android-tools/action.yml"
ANDROID = ROOT / "frontend/android"
BUILDS = ("flutter-tests.yml", "android-download.yml")
# The names this Gradle reads, found in its own files (any other is ignored in silence:
# `max.retries` stood here for weeks and tried nothing again).
GRADLE = "9.9.3"
READS = {
    "repository.max.tentatives": "6",
    "repository.initial.backoff": "2000",
    "network.retry.max.attempts": "6",
    "network.retry.initial.backOff": "2000",
}


class AndroidDownloads(unittest.TestCase):
    def test_gradle_is_told_to_try_again_by_names_it_reads(self):
        said = re.findall(
            r"(?m)^systemProp\.org\.gradle\.internal\.(\S+)=(\S+)$",
            (ANDROID / "gradle.properties").read_text(),
        )
        self.assertEqual(dict(said), READS)
        wrapper = (ANDROID / "gradle/wrapper/gradle-wrapper.properties").read_text()
        self.assertIn(
            f"/gradle-{GRADLE}-",
            wrapper,
            "a new Gradle: look for the names in READS in its lib/**/gradle-dependency-"
            "management-*.jar (unzip -p <jar> | strings | grep org.gradle.internal), correct"
            " frontend/android/gradle.properties if they changed, then GRADLE and READS here",
        )

    def test_every_android_build_uses_the_one_step_and_gives_up_on_a_hanging_answer(
        self,
    ):
        for path in sorted((ROOT / ".github/workflows").glob("*.yml")):
            text = path.read_text()
            with self.subTest(path.name):
                self.assertNotIn("actions/setup-java", text, "use android-tools")
                builds = "uses: ./.github/actions/android-tools" in text
                self.assertEqual(builds, path.name in BUILDS)
                if builds:
                    top = text.split("\njobs:\n")[0]
                    self.assertRegex(
                        top, r'(?m)^  SEGMENT_DOWNLOAD_TIMEOUT_MINS: "[1-5]"$'
                    )

    def test_a_busy_store_is_asked_a_second_time_for_the_same_files(self):
        java = re.split(r"(?m)^    - name: ", STEP.read_text())[1:3]
        asked = [re.search(r"uses: actions/setup-java(?s:.*?)\n\n", s) for s in java]
        self.assertTrue(all(asked), java)
        first, second = (a.group().strip() for a in asked if a)
        self.assertEqual(first, second)
        self.assertIn("if: steps.java.outputs.cache-hit != 'true'", java[1])
        self.assertIn("id: java", java[0])


if __name__ == "__main__":
    unittest.main()
