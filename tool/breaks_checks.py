# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the fast checks `just check` runs (tool/check_file_sizes.py,
astral_only.py): part of breaks_tools.TOOLS (tool/prove_guards.py)."""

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

CHECKS: tuple[Break, ...] = (
    Break(
        name="file_size_limit_raised",
        promise="files-under-600",
        why="the size check allows 700 lines",
        edits=(Edit("tool/check_file_sizes.py", "LIMIT = 600", "LIMIT = 700"),),
        tests=(f"{GUARDRAILS}/test_file_sizes.py",),
    ),
    Break(
        name="a_replaced_python_tool_passes",
        promise="guards-hold",
        why="the Astral-only check finds a replaced linter or an install uv did not run"
        " and passes anyway",
        edits=(
            Edit(
                "tool/astral_only.py",
                "    return 1 if found else 0",
                "    return 0",
                within="main",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_astral_only.py",),
    ),
    Break(
        name="ty_skips_the_migrations",
        promise="guards-hold",
        why="ty.toml excludes backend/**/migrations: a hand-written data migration, which"
        " runs against the live database, has no type check",
        edits=(
            Edit(
                "ty.toml",
                'exclude = ["frontend/tool/layers/s04_layers2.py"',
                'exclude = ["backend/**/migrations", "frontend/tool/layers/s04_layers2.py"',
            ),
        ),
        tests=(f"{GUARDRAILS}/test_checkout_whole.py",),
    ),
    Break(
        name="the_guards_step_reads_no_description",
        promise="the-wall",
        why="the prove-guards step is not given the pull request's description: a pull"
        " request that removes a break and says why in it still fails (#332)",
        edits=(
            Edit(
                ".github/workflows/backend-tests.yml",
                "        env:\n          PR_BODY: ${{ github.event.pull_request.body }}\n"
                "        run: just prove-guards",
                "        run: just prove-guards",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::TheDescriptionReachesWhatReadsIt"
            ".test_every_step_that_reads_the_description_is_given_it",
        ),
    ),
    Break(
        name="no_pr_body_reads_as_not_on_github",
        promise="the-wall",
        why="a pull request's step not given PR_BODY is taken for a builder's machine:"
        " an edited guard or more words pass with a reminder",
        edits=(
            Edit(
                "tool/guard_edits.py",
                'return env.get("PR_BODY", ""), "" if "PR_BODY" in env else NOT_GIVEN',
                'return env.get("PR_BODY"), ""',
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_guard_edits.py::GuardEdits"
            ".test_a_pull_requests_step_not_given_the_description_fails",
            f"{GUARDRAILS}/test_words_added.py::WordsAdded"
            ".test_a_pull_requests_step_not_given_the_description_fails",
        ),
    ),
    Break(
        name="the_handover_leaves_out_a_removed_break",
        promise="the-wall",
        why="the hand-over lists only edited guard files: a removed break's line is"
        " learned from a red check on GitHub (#332)",
        edits=(
            Edit(
                "tool/handover_file.py",
                'breaks = found.get("breaks", [])',
                "breaks = []",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_handover.py::TheFile"
            ".test_a_removed_break_needs_its_line_like_a_guard",
        ),
    ),
    Break(
        name="try_it_build_touches_the_default_app",
        promise="the-wall",
        why="the try-it step deletes the default app's service worker instead of its own"
        " copy's: the live app changes for a link nobody opened",
        edits=(
            Edit(
                "frontend/tool/try_it_build.sh",
                'rm -f "$work/flutter_service_worker.js"',
                "rm -f build/web/flutter_service_worker.js",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_try_it_build.py",),
    ),
    Break(
        name="the_whole_app_cross_origin_isolated",
        promise="the-wall",
        why="vercel.json gives every address the try-it link's COOP and COEP headers:"
        " the default app's cross-origin pictures and scripts would be refused",
        edits=(Edit("frontend/vercel.json", '"/next{/(.*)}?"', '"/(.*)"'),),
        tests=(f"{GUARDRAILS}/test_vercel_routes.py",),
    ),
    Break(
        name="a_failed_try_it_link_stops_the_deploy",
        promise="the-wall",
        why="a try-it link that fails to build stops the whole deploy: the default app,"
        " already built, never reaches the players",
        edits=(
            Edit(
                "frontend/tool/try_it_build.sh",
                'left_out "$name" "flutter build web failed"\n    continue',
                "exit 1",
            ),
            Edit("frontend/tool/vercel_build.sh", ' || echo "TRY-IT FAILED:', ' #"'),
        ),
        tests=(
            f"{GUARDRAILS}/test_try_it_build.py::ALinkThatFailsToBuildIsLeftOut"
            ".test_the_default_deploys_without_it_and_the_other_links_with_it",
        ),
    ),
    Break(
        name="a_try_it_link_ships_the_debug_toolbar",
        promise="the-wall",
        why="a try-it link built with the /debug toolbar is served to anyone who opens it",
        edits=(
            Edit(
                "frontend/tool/try_it_build.sh",
                'if ! bash tool/check_release_has_no_debug.sh "$work"; then',
                "if false; then",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_try_it_build.py::ALinkWithTheDebugToolbarIsLeftOut"
            ".test_the_default_deploys_without_it",
        ),
    ),
    Break(
        name="the_try_it_check_takes_the_default_page",
        promise="the-wall",
        why="the check after a deploy passes a try-it link whose address answers the"
        " default app's page: a link that was never built looks fine",
        edits=(
            Edit(
                "tool/deployed_try_it.py",
                "if f'<base href=\"{base}\">'.encode() not in raw:",
                "if False:",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py"
            "::test_a_try_it_link_answered_with_the_default_apps_page_fails",
        ),
    ),
    Break(
        name="the_try_it_check_ignores_the_links_commit",
        promise="the-wall",
        why="the check after a deploy passes a try-it link built from another commit",
        edits=(
            Edit(
                "tool/deployed_try_it.py",
                "if status != 200 or served != commit:",
                "if status != 200:",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py"
            "::test_a_try_it_link_built_from_another_commit_fails",
        ),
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
    ),
    Break(
        name="mains_pictures_kept_across_flutters",
        promise="the-wall",
        why="main's pictures are kept under a key without its Flutter: a branch that"
        " moves Flutter compares against pictures another Flutter drew",
        edits=(
            Edit(
                "tool/drawn_from.py",
                "    digest.update(flutter_version(flutter_for(pin_at(root, commit))).encode())\n",
                "",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_handover_pictures.py::DrawnFrom"
            ".test_main_keeps_its_key_until_a_file_it_is_drawn_from_changes",
        ),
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
    ),
)
