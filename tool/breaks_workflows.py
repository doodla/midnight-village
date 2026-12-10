"""Deliberate breaks of the workflows' rules (test_workflows.py): part of
breaks_tools.TOOLS (tool/prove_guards.py), run on every change (the wall is every
change's)."""

import re
from pathlib import Path

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"
# Flutter's pin, read the way the guard reads it, so the break below still applies after
# the pin moves.
# This file is also read alone, outside the repository (tool/breaks_rules.py reads the
# base's list of breaks from a temporary folder): no pubspec there, and no pin is needed.
_PUBSPEC = Path(__file__).resolve().parents[1] / "frontend" / "pubspec.yaml"
PIN = re.search(
    r"(?m)^  flutter: (\d+\.\d+\.\d+)",
    _PUBSPEC.read_text() if _PUBSPEC.is_file() else "",
)

WORKFLOWS: tuple[Break, ...] = (
    Break(
        name="the_description_step_reads_no_description",
        promise="the-wall",
        why="the 'PR description' step is not given the pull request's description: a pull"
        " request that names a guard it edited or a break it removed still fails (#332)",
        edits=(
            Edit(
                ".github/workflows/pr-description.yml",
                "        env:\n          PR_BODY: ${{ github.event.pull_request.body }}\n"
                "        run: just description-check",
                "        run: just description-check",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::TheDescriptionReachesWhatReadsIt"
            ".test_every_step_that_reads_the_description_is_given_it",
        ),
        tier="every",
    ),
    Break(
        name="a_heavy_workflow_reruns_on_a_description_edit",
        promise="the-wall",
        why="a heavy workflow runs on `edited` again: every edit of the description reruns"
        " ~15 jobs (13-16 minutes) and cancels the run in progress (owner, 10 Dec 2026)",
        edits=(
            Edit(
                ".github/workflows/backend-tests.yml",
                "types: [opened, synchronize, reopened]",
                "types: [opened, synchronize, reopened, edited]",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::TheDescriptionIsJudgedByOneLightCheck"
            ".test_only_the_description_workflow_runs_on_an_edit",
        ),
        tier="every",
    ),
    Break(
        name="a_heavy_step_judges_the_description_again",
        promise="the-wall",
        why="a heavy step is given the description again: a wrong one at push time leaves a"
        " red required check that fixing the description cannot clear",
        edits=(
            Edit(
                ".github/workflows/flutter-tests.yml",
                "        run: just prove-guards --runner flutter --reached",
                "        env:\n          PR_BODY: ${{ github.event.pull_request.body }}\n"
                "        run: just prove-guards --runner flutter --reached",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::TheDescriptionIsJudgedByOneLightCheck"
            ".test_the_heavy_workflows_hold_nothing_that_reads_the_description",
        ),
        tier="every",
    ),
    Break(
        name="a_flutter_setup_with_its_own_version",
        promise="the-wall",
        why="a workflow sets up Flutter from its own version instead of the pubspec's pin:"
        " that job tests another Flutter than the app ships on",
        edits=(
            Edit(
                ".github/workflows/android-download.yml",
                "flutter-version-file: frontend/pubspec.yaml",
                'flutter-version: "stable"',
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_every_flutter_setup_reads_the_pubspec",
        ),
        tier="every",
    ),
    Break(
        name="the_web_build_reads_the_pin_its_own_way",
        promise="the-wall",
        why="the Vercel build reads Flutter's version with its own line instead of"
        " flutter_pin.sh: the first `flutter:` line of the pubspec, which may not be the pin",
        edits=(
            Edit(
                "frontend/tool/vercel_build.sh",
                "bash tool/flutter_pin.sh pubspec.yaml",
                "sed -n 's/^  flutter: *//p' pubspec.yaml",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_scripts_that_fetch_flutter_use_the_reader",
        ),
        tier="every",
    ),
    Break(
        name="the_pin_reader_takes_any_flutter_line",
        promise="the-wall",
        why="flutter_pin.sh reads a `flutter:` line outside `environment:` (the SDK"
        " dependency's): the pin it hands Vercel and the bootstrap may be no version",
        edits=(
            Edit(
                "frontend/tool/flutter_pin.sh",
                "inside && /^[[:space:]]+flutter:/",
                "/^[[:space:]]+flutter:/",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_reader_takes_the_environment_pin_and_nothing_else",
        ),
        tier="every",
    ),
    Break(
        name="the_sdk_root_skips_the_shim",
        promise="the-wall",
        why="tool/flutter_root.sh takes the shim's own folder for the SDK: the commit"
        " gate keys a pass on no Flutter, the tap/hold check reads no hold time",
        edits=(
            Edit(
                "tool/flutter_root.sh",
                'if [ "$(basename "$real")" = flutter_shim.sh ]; then',
                "if false; then",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_sdk_root_is_the_one_flutter_runs_here",
        ),
        tier="every",
    ),
    Break(
        name="an_apk_with_a_second_signer_passes",
        promise="the-wall",
        why="the Android build's signature check accepts an APK that a second key also"
        " signed",
        edits=(
            Edit(
                "frontend/tool/apk_signed_by_release_key.sh",
                "| tr 'A-F' 'a-f' | sort -u)\"",
                "| tr 'A-F' 'a-f' | sort -u | head -1)\"",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::ApkSignature"
            ".test_another_key_or_a_second_signer_fails",
        ),
        tier="every",
    ),
    Break(
        name="flutters_version_written_twice",
        promise="the-wall",
        why="a doc states the Flutter version beside the pin: the next upgrade moves the"
        " pin and leaves the doc saying the old one",
        edits=(
            Edit(
                "docs/dev/environment.md",
                None,
                f"\nThe container runs Flutter {PIN.group(1) if PIN else 'unknown'}.\n",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_pin_is_written_in_no_other_tracked_file",
        ),
        tier="every",
    ),
)
