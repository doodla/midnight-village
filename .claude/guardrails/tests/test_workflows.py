"""The GitHub workflows are the merge wall, so they are held to four things:

- every `just <recipe>` a workflow runs is a recipe of the root, backend or frontend
  justfile (a renamed recipe fails here, not on the first pull request after);
- no `paths` / `paths-ignore` filter: a required check that never starts stays
  "pending" forever and blocks the merge;
- every job has a `name:` (the name is what branch protection requires) and
  `timeout-minutes` (a hung job must end, not hold a merge);
- the required checks in docs/dev/main-ruleset.json and in
  docs/dev/rulesets/spec-branches.json are exactly the jobs' names (a renamed or added job
  fails here until the ruleset files are updated), and a pull request into `spec/**` runs
  them as one into main does.

Editing a pull request's description reruns none of the heavy checks (owner, 10 Dec 2026:
a changed description is no reason to rerun tests). What reads the
description is one light workflow, pr-description.yml, the only one that runs on `edited` (see
TheDescriptionIsJudgedByOneLightCheck).

One workflow is not part of the wall: PUBLISHING (android-download.yml) builds the Android
app's download on pushes to main. It is held to its own rules (WorkflowPublishing): never on a
pull request, never a required check, `contents: write` on its one job only, a paths filter
(it is not required, so a filter cannot block a merge). It still has to name only real recipes.

AFTER_MERGE (deployed-check.yml) is not part of the wall either: it tests the deployment a
merge makes, so it can only run after it. Its rules (WorkflowAfterMerge): every push to main
with no paths filter, never on a pull request, never a required check, no write but the push
of the live branches, no secret but the key it pushes them with, and it runs tool/deployed_check.py against the same two addresses the Android
build uses.

No YAML library: the workflows are plain enough to read by indentation.
Run with: uv run --no-project python .claude/guardrails/tests/test_workflows.py
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tool"))
import by_path  # noqa: E402
import github_checks  # noqa: E402
import live_proof  # noqa: E402

PUBLISHING = ["android-download.yml"]
ALL_WORKFLOWS = sorted((ROOT / ".github" / "workflows").glob("*.yml"))
# The merge wall's workflows: every pull request runs them, their jobs are the required checks.
AFTER_MERGE = ["deployed-check.yml"]
# The recorded breaks, once a week: a red run opens the "main is red" issue.
WEEKLY = ["guards-weekly.yml"]
# Watches main's own runs and keeps the one "main is red" issue: not a check on anything.
WATCHING = ["main-red.yml"]
# The release's own: the rule's rehearsal and the watch on live (test_release_workflows.py).
RELEASE = ["live-rehearsal.yml", "live-watch.yml"]
WORKFLOWS = [
    w
    for w in ALL_WORKFLOWS
    if w.name not in PUBLISHING + AFTER_MERGE + WEEKLY + WATCHING + RELEASE
]
JUSTFILES = ["justfile", "backend/justfile", "frontend/justfile"]


def recipes():
    names = set()
    for j in JUSTFILES:
        out = subprocess.run(
            [
                "just",
                "--justfile",
                str(ROOT / j),
                "--working-directory",
                str(ROOT),
                "--summary",
            ],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        names.update(out.split())
    return names


def jobs_of(text):
    """{job id: its text}: the blocks one level under the top-level `jobs:`."""
    m = re.search(r"^jobs:\s*\n", text, re.M)
    body = text[m.end() :] if m else ""
    parts = re.split(r"^  ([A-Za-z0-9_-]+):\s*$", body, flags=re.M)
    return {parts[i]: parts[i + 1] for i in range(1, len(parts) - 1, 2)}


@unittest.skipUnless(shutil.which("just"), "just is not installed")
class WorkflowRecipes(unittest.TestCase):
    def test_every_recipe_a_workflow_runs_exists(self):
        known = recipes()
        self.assertTrue(WORKFLOWS, "no workflows found")
        for wf in ALL_WORKFLOWS:
            for n, line in enumerate(wf.read_text().splitlines(), 1):
                code = line.split("#", 1)[0]
                for m in re.finditer(r"(?:^|[\s\"'`(])just\s+([a-z][a-z0-9_-]*)", code):
                    self.assertIn(
                        m.group(1),
                        known,
                        f"{wf.name}:{n} runs `just {m.group(1)}`, which is not a recipe",
                    )


def needed_parts(text):
    """{job id of a part: job id of the gate that needs it}, for one workflow."""
    parts = {}
    for gate, body in jobs_of(text).items():
        m = re.search(r"^    needs:\s*\[([^\]]*)\]", body, re.M)
        if m:
            for part in (p.strip() for p in m.group(1).split(",")):
                # `proof` is no part: it says whether the round is skipped
                # (test_main_round_wiring.py)
                if part and part != "proof":
                    parts[part] = gate
    return parts


def job_names():
    """The check name of every job that stands for itself; a matrix job's
    `${{ matrix.x }}` is filled in for each value. A job another job `needs` is a
    part of that job: the required check is the one that needs it (`Gates` holds
    such a job to failing unless every part ran and passed)."""
    names = []
    for wf in WORKFLOWS:
        parts = needed_parts(wf.read_text())
        for job_id, text in jobs_of(wf.read_text()).items():
            if job_id in parts or job_id == "proof":
                continue
            m = re.search(r"^    name:\s*(.+?)\s*$", text, re.M)
            if not m:
                continue
            name = github_checks.off_a_draft(m.group(1))
            axis = re.search(r"\$\{\{\s*matrix\.(\w+)\s*\}\}", name)
            if not axis:
                names.append(name)
                continue
            listed = re.search(rf"^\s+{axis.group(1)}:\s*\[(.*?)\]", text, re.M)
            assert listed, f"{wf}: matrix axis {axis.group(1)} lists no values"
            values = listed.group(1)
            for v in (v.strip() for v in values.split(",")):
                names.append(re.sub(r"\$\{\{\s*matrix\.\w+\s*\}\}", v, name))
    return names


class RulesetMatchesWorkflows(unittest.TestCase):
    def test_required_checks_are_exactly_the_jobs(self):
        ruleset = json.loads((ROOT / "docs" / "dev" / "main-ruleset.json").read_text())
        rules = {r["type"]: r.get("parameters", {}) for r in ruleset["rules"]}
        required = [
            c["context"]
            for c in rules["required_status_checks"]["required_status_checks"]
        ]
        self.assertEqual(sorted(required), sorted(job_names()))
        self.assertEqual(ruleset["enforcement"], "active")
        self.assertEqual(ruleset["bypass_actors"], [])
        self.assertFalse(
            rules["required_status_checks"]["strict_required_status_checks_policy"]
        )
        self.assertEqual(rules["pull_request"]["allowed_merge_methods"], ["squash"])
        self.assertIn("non_fast_forward", rules)
        self.assertIn("deletion", rules)

    def test_a_spec_branch_requires_the_same_checks_and_takes_main_by_a_plain_merge(
        self,
    ):
        path = ROOT / "docs" / "dev" / "rulesets" / "spec-branches.json"
        ruleset = json.loads(path.read_text())
        rules = {r["type"]: r.get("parameters", {}) for r in ruleset["rules"]}
        required = [
            c["context"]
            for c in rules["required_status_checks"]["required_status_checks"]
        ]
        self.assertEqual(sorted(required), sorted(job_names()))
        self.assertEqual(
            ruleset["conditions"]["ref_name"]["include"], ["refs/heads/spec/**"]
        )
        self.assertEqual(ruleset["enforcement"], "active")
        self.assertEqual(ruleset["bypass_actors"], [])
        self.assertIn("merge", rules["pull_request"]["allowed_merge_methods"])
        self.assertIn("non_fast_forward", rules)


class Gates(unittest.TestCase):
    """A required check that stands for other jobs passes only when each of them
    ran and passed. A job whose need failed is SKIPPED unless it says `always()`,
    and GitHub counts a skipped required check as passed."""

    def gates(self):
        for wf in WORKFLOWS:
            jobs = jobs_of(wf.read_text())
            for part, gate in needed_parts(wf.read_text()).items():
                yield wf.name, part, gate, jobs

    def test_there_is_a_gate_and_its_parts_exist(self):
        found = list(self.gates())
        self.assertTrue(found)
        for name, part, gate, jobs in found:
            self.assertIn(
                part, jobs, f"{name}: {gate} needs {part}, which is not a job"
            )

    def test_a_gate_always_runs_and_passes_only_on_success_of_every_part(self):
        for name, part, gate, jobs in self.gates():
            body = "\n".join(line.split("#", 1)[0] for line in jobs[gate].splitlines())
            self.assertRegex(
                body,
                r"(?m)^    if: \$\{\{ always\(\) && \(needs\.proof\.result != 'success'"
                r" \|\| needs\.proof\.outputs\.proved != 'true'\) \}\}\s*$",
                f"{name}: {gate}",
            )
            # the parts' combined result is read, and only "success" passes:
            # "failure", "cancelled" and "skipped" (a part that did not run) do not
            self.assertIn(f"needs.{part}.result", body, f"{name}: {gate}")
            self.assertRegex(body, r'\[ "\$\w+" = "success" \]', f"{name}: {gate}")
            self.assertNotIn("continue-on-error", body)
            self.assertNotRegex(body, r"\|\|\s*true")

    def test_a_newer_merge_replaces_the_older_run_and_a_run_by_hand_replaces_nothing(
        self,
    ):
        for name in ("backend-tests.yml", "flutter-tests.yml"):
            text = (ROOT / ".github" / "workflows" / name).read_text()
            self.assertIn(
                "cancel-in-progress: ${{ github.event_name == 'pull_request' ||"
                " (github.event_name == 'push' && github.ref == 'refs/heads/main') }}",
                text,
                name,
            )

    def test_a_part_cannot_pass_by_being_allowed_to_fail(self):
        for name, part, _gate, jobs in self.gates():
            self.assertNotIn("continue-on-error", jobs[part], f"{name}: {part}")

    def test_the_widget_tests_parts_cover_the_whole_suite(self):
        text = (ROOT / ".github" / "workflows" / "flutter-tests.yml").read_text()
        (total,) = set(
            re.findall(r"just test-widgets \$\{\{ matrix\.part \}\} (\d+)", text)
        )
        (listed,) = re.findall(
            r"part: \[([\d, ]+)\]", jobs_of(text)["widget-tests-part"]
        )
        self.assertEqual(
            [int(n) for n in listed.split(",")], list(range(1, int(total) + 1))
        )
        recipe = (ROOT / "frontend" / "justfile").read_text()
        self.assertIn("test_parts.py files", recipe)
        self.assertIn("test_parts.py ran", recipe)
        lines = recipe.split("\ntest-widgets ")[1].split("\n\n")[0]
        self.assertNotRegex(lines, r"(?m)\|\| *(true|:|exit 0)|; *(true|exit 0)|^ *@?-")


class ThePrivacyGames(unittest.TestCase):
    """The viewers' two-deal games run on GitHub alone (tool/piece_check.py leaves them
    out): every change runs them there, and "Backend Checks" passes only on their success.
    What decides that is held word for word, as a list of forbidden words has holes."""

    TEXT = (ROOT / ".github" / "workflows" / "backend-tests.yml").read_text()
    RECIPES = (ROOT / "backend" / "justfile").read_text()
    STARTS = """\
on:
  push:
    branches: ["main", "spec/**", "release/**"]
  pull_request:
    branches: ["main", "spec/**"]
    types: [opened, synchronize, reopened, ready_for_review, converted_to_draft]
  workflow_dispatch:
"""
    # Only on main, after a merge, may a round of the very same files stand for this one: on
    # a pull request `proof` is skipped, so what needs it runs (test_main_round_wiring.py).
    ONLY_MAIN = """
    name: Backend files already passed
    if: ${{ github.event_name == 'push' && github.ref == 'refs/heads/main' && github.run_attempt == 1 }}
"""
    UNLESS_PROVED = """
    name: Backend privacy cases
    needs: [proof]
    if: ${{ !cancelled() && (needs.proof.result != 'success' || needs.proof.outputs.proved != 'true') }}
    runs-on: ubuntu-latest
"""
    PLAYED = """\
      - name: Install dependencies
        run: just install
      - name: The viewers' two-deal games
        env:
          PYTEST_ADDOPTS: --junitxml=build/junit.xml
        run: just test-privacy-wide
      - name: What failed
        if: failure()
        run: tool/failed_tests.py junit backend/build/junit.xml
"""
    DEMANDED = """\
    name: Backend Checks
    needs: [proof, static, backend, privacy-wide]
    if: ${{ always() && (needs.proof.result != 'success' || needs.proof.outputs.proved != 'true') }}
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - name: "draft: full round not run"
        if: ${{ github.event.pull_request.draft }}
        run: |
          echo "::error::draft: full round not run. Nothing to mend: once it is read and played, mark it ready."
          exit 1
      - name: Every part ran and passed
        env:
          STATIC: ${{ needs.static.result }}
          TESTS: ${{ needs.backend.result }}
          PRIVACY: ${{ needs.privacy-wide.result }}
        run: |
          echo "lint, format, types: $STATIC; tests: $TESTS; privacy cases: $PRIVACY"
          [ "$STATIC" = "success" ]
          [ "$TESTS" = "success" ]
          [ "$PRIVACY" = "success" ]
"""
    RECIPE = (
        "\ntest-privacy-wide: _env\n"
        "    @../tool/jobs.py front test-privacy-wide -- ../tool/heavy.py --"
        " uv run pytest -n auto --no-cov -q -p no:cacheprovider -m privacy_wide\n\n"
    )

    def holes(self, text: str, recipes: str) -> list[str]:
        bare = re.sub(r"(?m)(^|[ \t])#.*$", "", text)
        bare = re.sub(r"[ \t]*\n\s*\n", "\n", bare)
        jobs = jobs_of(bare)
        games = jobs.get("privacy-wide", "")
        before = games.removeprefix(self.UNLESS_PROVED).removesuffix(self.PLAYED)
        keys = re.findall(r"(?m)^    ([\w-]+):", games)
        env = re.search(r"(?m)^    env:\n((?:      .*\n)*)", games)
        found = {
            "when it starts": self.STARTS not in bare,
            "a setting of the whole workflow": set(re.findall(r"(?m)^([\w-]+):", bare))
            != {"name", "on", "concurrency", "jobs"},
            "when they may be skipped": not (
                jobs.get("proof", "").startswith(self.ONLY_MAIN)
                and games.startswith(self.UNLESS_PROVED)
            ),
            "how the games are played": not games.endswith(self.PLAYED)
            or re.search(r"\bif:|continue-on-error|GITHUB_|\bref:", before)
            or keys
            != [
                "name",
                "needs",
                "if",
                "runs-on",
                "timeout-minutes",
                "services",
                "env",
                "steps",
            ]
            or not env
            or not all(line.startswith("      DB_") for line in env[1].splitlines()),
            "what the required check demands": jobs.get("backend-checks")
            != "\n" + self.DEMANDED,
            "the recipe": recipes.count(self.RECIPE) != 1,
        }
        return [what for what, wrong in found.items() if wrong]

    def test_github_runs_them_for_every_change_and_the_merge_needs_them(self):
        self.assertEqual(self.holes(self.TEXT, self.RECIPES), [])

    def test_each_way_to_lose_them_is_seen(self):
        start, played = "when it starts", "how the games are played"
        demanded, recipe = "what the required check demands", "the recipe"
        skipped, on = "when they may be skipped", "  pull_request:"
        games = "    name: Backend privacy cases\n    needs: [proof]\n    if: ${{ "
        first = "        uses: actions/checkout@v7\n"
        minutes = "    timeout-minutes: 25\n    services:\n      postgres:\n"
        game, run = (
            "      - name: The viewers' two-deal games\n",
            "run: just test-privacy-wide\n",
        )
        gate = "      - name: Every part ran and passed\n"
        success = '          [ "$PRIVACY" = "success" ]\n'
        for what, old, new in (
            (start, on, f"{on}\n    paths: [backend/**]"),
            (start, on, f"{on}\n    paths-ignore: [docs/**]"),
            (start, on, "  workflow_call:"),
            (start, ", ready_for_review, converted_to_draft]", "]"),
            (start, ", synchronize, reopened, ready", ", reopened, ready"),
            ("a setting of the whole workflow", "\njobs:", "\nenv:\n  A: b\njobs:"),
            (
                skipped,
                "github.event_name == 'push' && github.ref == 'refs/heads/main' && ",
                "",
            ),
            (skipped, games, f"{games}github.event_name == 'push' && "),
            (played, minutes, f"    continue-on-error: true\n{minutes}"),
            (played, game, f"{game}        if: failure()\n"),
            (played, run, "run: just check\n"),
            (played, first, f"{first}        with:\n          ref: main\n"),
            (played, first, f"{first}      - run: echo x >> $GITHUB_PATH\n"),
            (played, run, "run: just test-privacy-wide || true\n"),
            (played, run, f"{run}        continue-on-error: true\n"),
            (
                demanded,
                "needs: [proof, static, backend, privacy-wide]",
                "needs: [proof, static, backend]",
            ),
            (demanded, gate, f"{gate}        if: github.event_name == 'push'\n"),
            (demanded, success, ""),
            (demanded, success, success.replace('= "success"', '!= "failure"')),
            (demanded, success, success.replace("]\n", "] || true\n")),
            (demanded, success, f"          exit 0\n{success}"),
            (demanded, success, f"          PRIVACY=success\n{success}"),
            (
                recipe,
                "    @../tool/jobs.py front test-privacy",
                "    -@../tool/jobs.py front test-privacy",
            ),
            (recipe, "-m privacy_wide\n", "-m privacy_wide --collect-only\n"),
        ):
            with self.subTest(new):
                texts = [self.TEXT, self.RECIPES]
                at = 1 if what == recipe else 0
                cut = (
                    texts[at].index("\n  privacy-wide:")
                    if old in (minutes, first)
                    else 0
                )
                head, rest = texts[at][:cut], texts[at][cut:]
                self.assertEqual(rest.count(old), 1, old)
                texts[at] = head + rest.replace(old, new)
                self.assertIn(what, self.holes(*texts))
        some = self.TEXT.rindex("PYTEST_ADDOPTS: ")
        text = self.TEXT[:some] + "PYTEST_ADDOPTS: --collect-only " + self.TEXT[some:]
        self.assertEqual(self.holes(text, self.RECIPES), [played])


class TheServersTestsRun(unittest.TestCase):
    """What every run of the server's tests is started with (backend/pyproject.toml) is held
    as written: another `python_files` or `norecursedirs` leaves tests out unsaid. With `--collect-only` there pytest runs no test at all and prints that the
    coverage floor is not reached, but ends with 0: "Backend Checks" would be green."""

    ADDED = [
        *("-q", "--strict-markers", "--nomigrations", "--dist=worksteal"),
        *("--cov=apps", "--cov-report=", "--cov-report=html", "--cov-report=xml"),
        "--no-cov-on-fail",
    ]
    HELD = {
        "DJANGO_SETTINGS_MODULE": "config.settings.test",
        "python_files": ["test_*.py", "*_test.py"],
        "pythonpath": ["../tool"],
        "addopts": ADDED,
        "testpaths": ["tests"],
        "asyncio_mode": "auto",
        "asyncio_default_fixture_loop_scope": "function",
        "timeout": 120,
        "timeout_method": "signal",
    }

    def test_nothing_is_added_to_every_run(self):
        backend = ROOT / "backend"
        settings = tomllib.loads((backend / "pyproject.toml").read_text())
        held = settings["tool"]["pytest"]["ini_options"]
        del held["markers"]  # names only: a new one changes no run
        self.assertEqual(held, self.HELD)
        for name in ("pytest.ini", ".pytest.ini", "pytest.toml", ".pytest.toml"):
            self.assertFalse((backend / name).exists(), f"{name} would win over it")


class FlutterPin(unittest.TestCase):
    """Flutter's version is written once, in frontend/pubspec.yaml: a second copy is
    one an upgrade forgets, and the web app would ship on another Flutter than CI tested."""

    READER = ROOT / "frontend" / "tool" / "flutter_pin.sh"

    def read_pin(self, pubspec: Path) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["bash", str(self.READER), str(pubspec)], capture_output=True, text=True
        )

    def test_every_flutter_setup_reads_the_pubspec(self):
        problems, steps = [], 0
        for wf in ALL_WORKFLOWS:
            lines = wf.read_text().splitlines()
            for n, line in enumerate(lines):
                if "subosito/flutter-action" not in line:
                    continue
                steps += 1
                step = "\n".join(lines[n : n + 8])
                if "flutter-version-file: frontend/pubspec.yaml" not in step or (
                    "flutter-version:" in step
                ):
                    problems.append(
                        f"{wf.relative_to(ROOT)}:{n + 1} sets up Flutter without"
                        " `flutter-version-file: frontend/pubspec.yaml`. Fix: give it that"
                        " line and no `flutter-version:`."
                    )
        self.assertGreater(steps, 0)
        self.assertEqual(problems, [], "\n".join(problems))

    def test_the_pin_is_written_in_no_other_tracked_file(self):
        done = self.read_pin(ROOT / "frontend" / "pubspec.yaml")
        self.assertEqual(done.returncode, 0, done.stderr)
        pin = done.stdout.strip()
        found = subprocess.run(
            # the version wherever it stands, `v<pin>` and `flutter_linux_<pin>-` too,
            # but not inside a longer version
            ["git", "-C", str(ROOT), "grep", "-n", "-P"]
            + [rf"(?<![\d.]){re.escape(pin)}(?![\d])", "--", "."]
            + [f":!frontend/pubspec.{end}" for end in ("yaml", "lock")],
            capture_output=True,
            text=True,
        ).stdout.splitlines()
        self.assertEqual(
            found,
            [],
            f"Flutter {pin} is written outside frontend/pubspec.yaml:\n"
            + "\n".join(found)
            + "\nFix: read it from the pubspec (frontend/tool/flutter_pin.sh), or say"
            " `the pinned Flutter` in prose.",
        )

    def test_the_scripts_that_fetch_flutter_use_the_reader(self):
        """Each script's one FLUTTER_VERSION line, run as the script runs it: the pin
        it reads is the reader's, and a broken pin stops it (no fallback version)."""
        for script in ("frontend/tool/vercel_build.sh", "tool/bootstrap_container.sh"):
            lines = re.findall(r"(?m)^FLUTTER_VERSION=.*$", (ROOT / script).read_text())
            self.assertEqual(len(lines), 1, f"{script}: one FLUTTER_VERSION line")
            with tempfile.TemporaryDirectory() as tmp:
                frontend = Path(tmp) / "frontend"
                (frontend / "tool").mkdir(parents=True)
                shutil.copy2(self.READER, frontend / "tool" / "flutter_pin.sh")
                pubspec = frontend / "pubspec.yaml"

                def run(
                    text: str, line=lines[0], here=frontend, pubspec=pubspec
                ) -> subprocess.CompletedProcess:
                    pubspec.write_text(text)
                    return subprocess.run(
                        [
                            "bash",
                            "-c",
                            f'set -euo pipefail; root="{here.parent}"; {line};'
                            ' echo "$FLUTTER_VERSION"',
                        ],
                        cwd=here,
                        capture_output=True,
                        text=True,
                    )

                good = run("name: app\nenvironment:\n  flutter: 9.9.9\n")
                self.assertEqual(
                    good.stdout.strip(), "9.9.9", f"{script}: {good.stderr}"
                )
                broken = run("name: app\nenvironment:\n  flutter: stable\n")
                self.assertNotEqual(
                    broken.returncode, 0, f"{script} goes on past a broken pin"
                )

    def test_the_sdk_root_is_the_one_flutter_runs_here(self):
        """tool/flutter_root.sh names the SDK `flutter` runs: through the shim, the
        pubspec's pin; a plain `flutter`, the SDK it lives in (tools read Flutter's own
        sources and version from there)."""
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            pinned = base / "sdks" / "9.9.9" / "bin" / "flutter"
            plain = base / "plain" / "bin" / "flutter"
            for sdk in (pinned, plain):
                sdk.parent.mkdir(parents=True)
                sdk.write_text("#!/bin/sh\n")
                sdk.chmod(0o755)
            (base / "shim").mkdir()
            (base / "shim" / "flutter").symlink_to(ROOT / "tool" / "flutter_shim.sh")
            (base / "direct").mkdir()
            (base / "direct" / "flutter").symlink_to(plain)
            checkout = base / "checkout" / "frontend"
            checkout.mkdir(parents=True)
            (checkout / "pubspec.yaml").write_text(
                "name: app\nenvironment:\n  flutter: 9.9.9\n"
            )
            (checkout / "tool").mkdir()
            shutil.copy2(self.READER, checkout / "tool" / "flutter_pin.sh")
            for path, want in (("shim", pinned), ("direct", plain)):
                done = subprocess.run(
                    [str(ROOT / "tool" / "flutter_root.sh")],
                    cwd=checkout,
                    capture_output=True,
                    text=True,
                    env={
                        **os.environ,
                        "PATH": f"{base / path}:/usr/bin:/bin",
                        "FLUTTER_SDKS": str(base / "sdks"),
                    },
                )
                self.assertEqual(
                    done.stdout.strip(), str(want.parents[1]), f"{path}: {done.stderr}"
                )

    def test_the_shim_runs_the_checkouts_pin_and_refuses_a_bad_one(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            sdk = base / "sdks" / "9.9.9" / "bin"
            sdk.mkdir(parents=True)
            (sdk / "flutter").write_text('#!/bin/sh\necho "9.9.9 ran $*"\n')
            (sdk / "flutter").chmod(0o755)
            (base / "bin").mkdir()
            (base / "bin" / "flutter").symlink_to(ROOT / "tool" / "flutter_shim.sh")
            frontend = base / "checkout" / "frontend"
            (frontend / "tool").mkdir(parents=True)
            shutil.copy2(self.READER, frontend / "tool" / "flutter_pin.sh")
            env = {**os.environ, "FLUTTER_SDKS": str(base / "sdks")}

            def run(pin: str) -> subprocess.CompletedProcess:
                (frontend / "pubspec.yaml").write_text(
                    f"name: app\nenvironment:\n  flutter: {pin}\n"
                )
                return subprocess.run(
                    [str(base / "bin" / "flutter"), "test", "x"],
                    cwd=frontend / "tool",
                    capture_output=True,
                    text=True,
                    env=env,
                )

            self.assertEqual(run('"9.9.9"').stdout.strip(), "9.9.9 ran test x")
            missing = run("9.9.8")
            self.assertNotEqual(missing.returncode, 0)
            self.assertIn("tool/flutter_sdk.sh 9.9.8", missing.stderr)
            ranged = run('">=9.9.0"')
            self.assertNotEqual(ranged.returncode, 0)
            self.assertIn("must pin one exact Flutter", ranged.stderr)
            # an unpinned project inside the checkout (main, drawn in build/look/base)
            # runs the container's default, not the outer checkout's pin
            inner = frontend / "build" / "base" / "frontend"
            inner.mkdir(parents=True)
            (inner / "pubspec.yaml").write_text(
                "name: app\nenvironment:\n  sdk: ^3.0.0\n"
            )
            done = subprocess.run(
                [str(base / "bin" / "flutter")],
                cwd=inner,
                capture_output=True,
                text=True,
                env={**env, "FLUTTER_SHIM_ROOT": "1"},
            )
            self.assertEqual(done.stdout.strip(), "/opt/flutter", done.stderr)
            # an SDK whose own bin/flutter is the shim stops, never runs itself for ever
            looping = base / "sdks" / "9.9.7" / "bin"
            looping.mkdir(parents=True)
            (looping / "flutter").symlink_to(ROOT / "tool" / "flutter_shim.sh")
            loop = run("9.9.7")
            self.assertNotEqual(loop.returncode, 0)
            self.assertIn("is this shim", loop.stderr)

    def test_an_sdk_already_in_place_is_not_fetched_again(self):
        with tempfile.TemporaryDirectory() as tmp:
            sdk = Path(tmp) / "9.9.9" / "bin" / "flutter"
            sdk.parent.mkdir(parents=True)
            sdk.write_text("#!/bin/sh\n")
            sdk.chmod(0o755)
            done = subprocess.run(
                ["bash", str(ROOT / "tool" / "flutter_sdk.sh"), "9.9.9"],
                capture_output=True,
                text=True,
                env={**os.environ, "FLUTTER_SDKS": tmp, "PATH": "/usr/bin:/bin"},
            )
            self.assertEqual(done.stdout.strip(), str(sdk.parents[1]), done.stderr)

    def test_the_reader_takes_the_environment_pin_and_nothing_else(self):
        cases = {
            "below_deps.yaml": (
                "dependencies:\n  flutter:\n    sdk: flutter\n"
                "environment:\n  sdk: ^3.10.4\n  flutter: 7.1.0\n",
                "7.1.0",
            ),
            "quoted_comment_crlf.yaml": (
                'environment:\r\n  flutter: "7.1.0"  # pinned\r\n',
                "7.1.0",
            ),
            "missing.yaml": ("environment:\n  sdk: ^3.10.4\n", None),
            "range.yaml": ('environment:\n  flutter: ">=7.1.0"\n', None),
            "only_deps.yaml": ("dependencies:\n  flutter: 7.1.0\n", None),
        }
        with tempfile.TemporaryDirectory() as tmp:
            for name, (text, want) in cases.items():
                path = Path(tmp) / name
                path.write_bytes(text.encode())
                done = self.read_pin(path)
                if want is None:
                    self.assertNotEqual(done.returncode, 0, name)
                    self.assertIn("must pin one exact Flutter", done.stderr, name)
                else:
                    self.assertEqual(
                        done.stdout.strip(), want, f"{name}: {done.stderr}"
                    )


class ApkSignature(unittest.TestCase):
    """frontend/tool/apk_signed_by_release_key.sh ("Android build"): an APK passes only
    when its one signer is the key assetlinks.json names."""

    CHECK = ROOT / "frontend" / "tool" / "apk_signed_by_release_key.sh"

    def verdict(
        self,
        *signers: str,
        per_sdk: bool = False,
        per_scheme: bool = False,
        refuses: bool = False,
    ) -> subprocess.CompletedProcess:
        """The check, with an apksigner that names `signers` as `Signer #n` lines, or
        as `Signer (minSdkVersion=..)` lines (an APK with a signer per Android version),
        or refuses to verify."""
        with tempfile.TemporaryDirectory() as tmp:
            printed = "".join(
                (
                    f"Signer (minSdkVersion={24 + n}, maxSdkVersion=2147483647)"
                    if per_sdk
                    else f"V{n + 1} Signer:"
                    if per_scheme
                    else f"Signer #{n}"
                )
                + f" certificate SHA-256 digest: {s}\\n"
                for n, s in enumerate(signers, 1)
            )
            fake = Path(tmp) / "apksigner"
            fake.write_text(
                f'#!/bin/sh\nprintf "{printed}"\n' + ("exit 1\n" if refuses else "")
            )
            fake.chmod(0o755)
            return subprocess.run(
                ["bash", str(self.CHECK), "app.apk"],
                capture_output=True,
                text=True,
                env={**os.environ, "PATH": f"{tmp}:/usr/bin:/bin"},
            )

    def release_key(self) -> str:
        links = json.loads(
            (ROOT / "frontend" / "web" / ".well-known" / "assetlinks.json").read_text()
        )
        return (
            links[0]["target"]["sha256_cert_fingerprints"][0].replace(":", "").lower()
        )

    def test_the_release_key_alone_passes(self):
        done = self.verdict(self.release_key())
        self.assertEqual(done.returncode, 0, done.stderr)

    def test_another_key_or_a_second_signer_fails(self):
        self.assertNotEqual(self.verdict("ab" * 32).returncode, 0)
        both = self.verdict(self.release_key(), "ab" * 32)
        self.assertNotEqual(both.returncode, 0)
        self.assertIn("not the release key", both.stderr)

    def test_a_signer_per_android_version_is_read_and_each_must_be_the_key(self):
        key = self.release_key()
        done = self.verdict(key, key, per_sdk=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertNotEqual(self.verdict(key, "ab" * 32, per_sdk=True).returncode, 0)

    def test_one_line_per_signing_scheme_is_read(self):
        """What apksigner printed on GitHub's runner for the release APK."""
        key = self.release_key()
        done = self.verdict(key, key, per_scheme=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertNotEqual(self.verdict(key, "ab" * 32, per_scheme=True).returncode, 0)

    def test_an_apk_that_does_not_verify_fails_and_says_what_apksigner_said(self):
        done = self.verdict(self.release_key(), refuses=True)
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("does not verify", done.stderr)


class WorkflowShape(unittest.TestCase):
    def test_no_path_filters(self):
        for wf in WORKFLOWS:
            text = "\n".join(
                line.split("#", 1)[0] for line in wf.read_text().splitlines()
            )
            self.assertIsNone(
                re.search(r"^\s*paths(-ignore)?:", text, re.M),
                f"{wf.name} filters on paths: a required check that does not start blocks the merge",
            )

    def test_every_job_has_a_name_and_a_time_limit(self):
        for wf in WORKFLOWS:
            jobs = jobs_of(wf.read_text())
            self.assertTrue(jobs, f"{wf.name}: no jobs found")
            for job, text in jobs.items():
                self.assertRegex(
                    text, r"(?m)^    name:\s*\S", f"{wf.name} job {job} has no name"
                )
                self.assertRegex(
                    text,
                    r"(?m)^    timeout-minutes:\s*\d+",
                    f"{wf.name} job {job} has no timeout-minutes",
                )

    def test_job_names_are_unique(self):
        names = []
        for wf in WORKFLOWS:
            for text in jobs_of(wf.read_text()).values():
                m = re.search(r"^    name:\s*(.+?)\s*$", text, re.M)
                if m:
                    names.append(m.group(1))
        self.assertEqual(
            len(names), len(set(names)), f"two jobs share a name: {sorted(names)}"
        )

    def test_pull_requests_run_every_workflow(self):
        for wf in WORKFLOWS:
            self.assertRegex(
                wf.read_text(),
                r"(?m)^  pull_request:",
                f"{wf.name} does not run on pull requests",
            )

    def test_a_pull_request_into_a_spec_branch_runs_the_wall_and_nothing_else_runs_for_one(
        self,
    ):
        """A ticket aimed at `spec/<name>` meets the ten checks on its own pull request,
        and the spec branch's own run after each merge sees two tickets that break each
        other, as main's does; what deploys, publishes or watches stays main's alone."""
        for wf in ALL_WORKFLOWS:
            code = "\n".join(
                line.split("#", 1)[0] for line in wf.read_text().splitlines()
            )
            if wf in WORKFLOWS:
                # a push to `release/**` too: tool/release.py's joined branches
                joined = r'\["main", "spec/\*\*", "release/\*\*"\]'
                alone = r'\["main", "spec/\*\*"\]'
                for event, shape in (("push", joined), ("pull_request", alone)):
                    self.assertRegex(
                        code,
                        rf"(?m)^  {event}:\s*\n\s*branches: {shape}",
                        f"{wf.name}: a {event} to a spec branch must run it",
                    )
                code = re.sub(rf"(?m)^    branches: ({joined}|{alone})", "", code)
            self.assertNotIn("spec/", code, f"{wf.name} runs for a spec branch")
            self.assertNotIn("release/", code, f"{wf.name} runs for a joined branch")


DESCRIPTION_ENV = "PR_BODY: ${{ github.event.pull_request.body }}"


def reads_the_description(tool, seen=None):
    """`tool/<tool>` or a tool it imports reads `PR_BODY`."""
    seen = set() if seen is None else seen
    found = ROOT / "tool" / tool
    if tool in seen or not found.is_file():
        return False
    seen.add(tool)
    text = found.read_text()
    imported = re.findall(r"(?m)^\s*(?:from|import)\s+(\w+)", text)
    return "PR_BODY" in text or any(
        reads_the_description(f"{name}.py", seen) for name in imported
    )


def description_readers():
    """The recipes that run a tool reading the pull request's description (`PR_BODY`), or a
    recipe above them that does, from the justfiles and the tools: no list here."""
    readers = set()
    for j in JUSTFILES:
        recipe = None
        for line in (ROOT / j).read_text().splitlines():
            head = re.match(r"^@?([a-z][a-z0-9_-]*)\b[^:=]*:(?!=)", line)
            if head:
                recipe = head.group(1)
            elif recipe and line[:1] in (" ", "\t"):
                for tool in re.findall(r"\btool/(\w+\.py)\b", line):
                    if reads_the_description(tool):
                        readers.add(recipe)
                if readers & set(re.findall(r"\bjust ([a-z][a-z0-9-]*)", line)):
                    readers.add(recipe)
            elif line.strip() and not line.startswith("#"):
                recipe = None
    return readers


def reader_steps(text, readers):
    """(line, recipe, code without comments) for each step that runs a reader recipe."""
    for job in jobs_of(text).values():
        for step in re.split(r"(?m)^(?=      - )", job):
            code = "\n".join(line.split("#", 1)[0] for line in step.splitlines())
            ran = re.findall(r"(?:^|[\s\"'`(])just\s+([a-z][a-z0-9_-]*)", code)
            for recipe in sorted(set(ran) & readers):
                yield text[: text.index(step)].count("\n") + 1, recipe, code


def grab(pattern, text, group=1):
    """The first match of `pattern` in `text`, which must be there."""
    found = re.search(pattern, text)
    assert found, f"{pattern!r} is not in the text"
    return found.group(group)


def types_of(text):
    """The `pull_request` event types of one workflow, in any YAML form (`[a, b]`, a list
    wrapped over lines, or `- a` lines); a `types:` it cannot read fails, never reads as none."""
    event = re.search(r"(?m)^  pull_request:[ \t]*\n((?:    .*\n|[ \t]*\n)*)", text)
    if not event:
        return []
    lines = [ln.split("#", 1)[0].rstrip() for ln in event.group(1).splitlines()]
    for n, line in enumerate(lines):
        found = re.match(r"    types:\s*(.*)$", line)
        if not found:
            continue
        rest = found.group(1)
        if rest.startswith("["):
            for more in lines[n + 1 :]:
                if "]" in rest:
                    break
                rest += " " + more.strip()
            closed = re.match(r"\[(.*?)\]\s*$", rest)
            assert closed, f"cannot read `types:` of pull_request: {rest!r}"
            return [w.strip() for w in closed.group(1).split(",") if w.strip()]
        assert not rest, f"cannot read `types:` of pull_request: {rest!r}"
        listed = []
        for more in lines[n + 1 :]:
            item = re.match(r"\s+- (\w+)\s*$", more)
            if item:
                listed.append(item.group(1))
            elif more.strip():
                break
        assert listed, "cannot read `types:` of pull_request: it lists nothing"
        return listed
    return []


def description_problems(name, text, readers):
    """Every step that runs a recipe reading the description is given it, and the workflow
    runs again when the description is edited (fixing it is how such a step goes green).
    A step that does not read it is not given it, and its workflow does not run on an edit."""
    problems = []
    steps = list(reader_steps(text, readers))
    for n, recipe, code in steps:
        if DESCRIPTION_ENV not in code:
            problems.append(
                f"{name}:{n}: the step running `just {recipe}` is not given the"
                f" description. Fix: add `env:` with `{DESCRIPTION_ENV}`"
            )
        if "edited" not in types_of(text):
            problems.append(
                f"{name}:{n}: `just {recipe}` reads the description, but editing it"
                " does not run the workflow again. Fix: `types: [opened,"
                " synchronize, reopened, edited]` under `pull_request:`"
            )
    if not steps:
        if "edited" in types_of(text):
            problems.append(
                f"{name}: runs on `edited` but no step reads the description: every"
                " edit of it would rerun checks that cannot change. Fix: take `edited`"
                " out of `types:`"
            )
        if DESCRIPTION_ENV in "\n".join(
            ln.split("#", 1)[0] for ln in text.splitlines()
        ):
            problems.append(
                f"{name}: gives a step the description, but none reads it: that step"
                " would fail on text a description edit cannot rerun. Fix: take the"
                f" `{DESCRIPTION_ENV}` line out"
            )
    return problems


class TheDescriptionReachesWhatReadsIt(unittest.TestCase):
    """A step that judges a pull request by its description is given it (#332). Only the
    "PR description" check reads it, and a heavy check is given none."""

    def test_the_readers_are_found_in_the_code(self):
        self.assertLessEqual(
            {"guard-edits", "description-check"}, description_readers()
        )

    def test_every_step_that_reads_the_description_is_given_it(self):
        readers, seen = description_readers(), 0
        for wf in ALL_WORKFLOWS:
            text = wf.read_text()
            seen += len(list(reader_steps(text, readers)))
            with self.subTest(workflow=wf.name):
                self.assertEqual(description_problems(wf.name, text, readers), [])
        self.assertGreaterEqual(seen, 1)

    def test_a_deliberate_break_is_caught_and_says_the_fix(self):
        broken = (
            "on:\n  pull_request:\n    branches: [main]\n"
            "jobs:\n"
            "  tests:\n"
            "    name: Tests\n"
            "    steps:\n"
            "      - name: The description\n"
            "        run: just description-check\n"
            "      - name: Lint\n"
            "        run: just check\n"
        )
        problems = description_problems("x.yml", broken, {"description-check"})
        self.assertEqual(len(problems), 2, problems)
        self.assertTrue(problems[0].startswith("x.yml:8: "), problems[0])
        self.assertIn(DESCRIPTION_ENV, problems[0])
        self.assertIn("edited", problems[1])

    def test_a_heavy_step_given_the_description_or_run_on_an_edit_is_caught(self):
        heavy = (
            "on:\n  pull_request:\n    branches: [main]\n"
            "    types: [opened, synchronize, reopened, edited]\n"
            "jobs:\n"
            "  tests:\n"
            "    name: Tests\n"
            "    steps:\n"
            "      - name: Tests\n"
            "        env:\n"
            f"          {DESCRIPTION_ENV}\n"
            "        run: just test\n"
        )
        problems = description_problems("x.yml", heavy, {"description-check"})
        self.assertEqual(len(problems), 2, problems)
        self.assertIn("rerun checks that cannot change", problems[0])
        self.assertIn("would fail on text a description edit cannot rerun", problems[1])

    def test_the_event_types_are_read_in_every_form_and_an_unreadable_one_fails(self):
        head = "on:\n  pull_request:\n    branches: [main]\n"
        forms = {
            "one line": "    types: [opened, edited]\n",
            "wrapped": "    types: [opened,\n      edited]\n",
            "wrapped with a comment": "    types: [opened, # new\n      edited]  # fix\n",
            "block": "    types:\n      - opened\n      - edited\n",
            "block at the key's indent": "    types:\n    - opened\n    - edited\n",
            "block, a key after it": "    types:\n      - opened\n      - edited\n"
            "  push:\n    branches: [main]\n",
        }
        for form, written in forms.items():
            with self.subTest(form=form):
                self.assertEqual(types_of(head + written), ["opened", "edited"])
        self.assertEqual(types_of(head + "jobs:\n"), [])
        for broken in ("    types: opened\n", "    types:\n    branches: [main]\n"):
            with self.subTest(broken=broken), self.assertRaises(AssertionError):
                types_of(head + broken)


DESCRIPTION_WORKFLOW = "pr-description.yml"
DESCRIPTION_CHECK = "PR description"


class TheDescriptionIsJudgedByOneLightCheck(unittest.TestCase):
    """Owner, 10 Dec 2026: a changed description is no reason to rerun tests.
    Each edit reran ~15 jobs (13-16 minutes), the run in progress was cancelled and
    its jobs reported as failures. Now only one light, required check runs on an edit, and
    no heavy check judges the description (a wrong one at push time would leave a red check
    that fixing it cannot clear)."""

    def text(self, name=DESCRIPTION_WORKFLOW):
        return (ROOT / ".github" / "workflows" / name).read_text()

    def code(self, name=DESCRIPTION_WORKFLOW):
        return "\n".join(ln.split("#", 1)[0] for ln in self.text(name).splitlines())

    def test_only_the_description_workflow_runs_on_an_edit(self):
        for wf in ALL_WORKFLOWS:
            with self.subTest(workflow=wf.name):
                self.assertEqual(
                    "edited" in types_of(wf.read_text()),
                    wf.name == DESCRIPTION_WORKFLOW,
                    f"{wf.name}: `edited` belongs to {DESCRIPTION_WORKFLOW} alone",
                )

    def test_it_runs_on_every_pull_request_event_that_changes_what_it_reads(self):
        self.assertEqual(
            sorted(types_of(self.text())),
            ["edited", "opened", "reopened", "synchronize"],
        )

    def test_it_is_one_required_job_with_the_check_s_name(self):
        jobs = jobs_of(self.text())
        self.assertEqual(len(jobs), 1)
        self.assertIn(DESCRIPTION_CHECK, job_names())
        (body,) = jobs.values()
        self.assertEqual(grab(r"(?m)^    name:\s*(.+?)\s*$", body), DESCRIPTION_CHECK)
        limit = int(grab(r"(?m)^    timeout-minutes:\s*(\d+)", body))
        self.assertLessEqual(limit, 5, "a light check: minutes, not a heavy job's")

    def test_it_runs_the_one_recipe_that_judges_the_description_and_nothing_heavy(self):
        ran = set(
            re.findall(r"(?:^|[ \t\"'`(])just[ \t]+([a-z][a-z0-9_-]*)", self.code())
        )
        self.assertEqual(ran, {"description-check"})
        for heavy in ("Postgres", "postgres", "flutter", "subosito", "services:"):
            self.assertNotIn(heavy, self.code())

    def test_that_recipe_runs_every_reader_of_the_description(self):
        recipe = grab(
            r"(?m)^description-check\b[^\n]*\n((?:[ \t]+.*\n?|\n(?=[ \t]))*)",
            (ROOT / "justfile").read_text(),
        )
        for name in sorted(description_readers() - {"description-check"}):
            self.assertRegex(recipe, rf"\bjust {name}\b", f"does not run `just {name}`")

    def test_it_judges_the_title_the_squash_commit_will_have(self):
        self.assertIn("PR_TITLE: ${{ github.event.pull_request.title }}", self.code())
        recipe = (ROOT / "justfile").read_text().split("\nguard-edits ", 1)[1]
        recipe = recipe.split("\n\n", 1)[0]
        # its failure is kept, and is what the recipe ends with
        self.assertRegex(recipe, r"commit_msg\.py --title \|\| status=\$\?\n")
        self.assertTrue(recipe.endswith('exit "$status"'))

    def test_it_is_given_the_description_and_never_cancels_a_heavy_run(self):
        self.assertIn(DESCRIPTION_ENV, self.code())
        group = grab(r"(?m)^  group:\s*(.+?)\s*$", self.code())
        others = [
            grab(r"(?m)^  group:\s*(.+?)\s*$", wf.read_text())
            for wf in WORKFLOWS
            if wf.name != DESCRIPTION_WORKFLOW and "group:" in wf.read_text()
        ]
        self.assertTrue(others)
        for other in others:
            self.assertFalse(
                other.split("-${{")[0] == group.split("-${{")[0],
                f"the concurrency group {group} is {other}'s: an edit would cancel its run",
            )
        self.assertIn("pr-description", group)

    def test_it_also_runs_on_main_so_the_required_check_exists_on_a_merged_commit(self):
        """tool/promote_live.py waits for every required check on the merge commit."""
        self.assertRegex(
            self.code(),
            r'(?m)^  push:\s*\n\s*branches: \["main", "spec/\*\*", "release/\*\*"\]',
        )

    def test_the_heavy_workflows_hold_nothing_that_reads_the_description(self):
        readers = description_readers()
        for wf in WORKFLOWS:
            if wf.name == DESCRIPTION_WORKFLOW:
                continue
            with self.subTest(workflow=wf.name):
                self.assertEqual(list(reader_steps(wf.read_text(), readers)), [])
                self.assertNotIn("PR_BODY", self.code(wf.name))
                self.assertNotIn("guard-edits", self.code(wf.name))


class WorkflowPublishing(unittest.TestCase):
    """The Android download: a publisher, not a check."""

    def setUp(self):
        self.path = ROOT / ".github" / "workflows" / PUBLISHING[0]
        self.text = self.path.read_text()
        self.code = "\n".join(line.split("#", 1)[0] for line in self.text.splitlines())

    def test_exists_and_is_set_apart(self):
        self.assertIn(self.path, ALL_WORKFLOWS)
        self.assertNotIn(self.path, WORKFLOWS)

    def test_runs_on_main_pushes_to_the_app_and_by_hand_never_on_pull_requests(self):
        self.assertNotRegex(self.code, r"(?m)^  pull_request(_target)?:")
        self.assertRegex(self.code, r'(?m)^  push:\s*\n    branches: \["main"\]')
        self.assertRegex(self.code, r'(?m)^    paths: \["frontend/\*\*"\]')
        self.assertRegex(self.code, r"(?m)^  workflow_dispatch:")

    def test_is_not_a_required_check(self):
        ruleset = json.loads((ROOT / "docs" / "dev" / "main-ruleset.json").read_text())
        rules = {r["type"]: r.get("parameters", {}) for r in ruleset["rules"]}
        required = [
            c["context"]
            for c in rules["required_status_checks"]["required_status_checks"]
        ]
        names = re.findall(r"(?m)^    name:\s*(.+?)\s*$", self.text)
        self.assertTrue(names)
        for name in names:
            self.assertNotIn(name, required)

    def test_the_build_reads_and_only_the_publish_job_writes_with_no_code_of_others(
        self,
    ):
        """What is not ours (Java, Flutter, Gradle, packages) runs with a read token; the
        job that holds the write token runs only gh, on the file the build handed on."""
        top = self.code.split("\njobs:")[0]
        self.assertRegex(top, r"(?m)^permissions:\s*\n  contents: read\s*$")
        self.assertNotIn("write", top)
        jobs = jobs_of(self.code)
        self.assertEqual(sorted(jobs), ["build", "publish"])
        build, publish = jobs["build"], jobs["publish"]
        self.assertRegex(build, r"(?m)^    permissions:\s*\n      contents: read\s*$")
        self.assertNotIn("write", build)
        self.assertIn("persist-credentials: false", build)
        self.assertIn("tool/build_android.sh", build)
        self.assertRegex(
            publish, r"(?m)^    permissions:\s*\n      contents: write\s*$"
        )
        self.assertRegex(publish, r"(?m)^    needs: \[build\]")
        used = re.findall(r"uses:\s*(\S+)@", publish)
        self.assertEqual(used, ["actions/download-artifact"])
        self.assertNotIn("flutter", publish)
        for job in jobs.values():
            self.assertRegex(job, r"(?m)^    name:\s*\S")
            self.assertRegex(job, r"(?m)^    timeout-minutes:\s*\d+")

    def test_the_job_publishes_only_from_main(self):
        for job in jobs_of(self.text).values():
            self.assertRegex(
                job, r"(?m)^    if:\s*github\.ref == 'refs/heads/main'\s*$"
            )

    def test_builds_with_the_script_and_publishes_the_one_asset(self):
        self.assertIn("tool/build_android.sh", self.code)
        self.assertIn("TAG: android-latest", self.code)
        self.assertIn("midnight-village.apk", self.code)
        # Never an empty release: upload under another name, then swap by the API.
        self.assertNotIn("--clobber", self.code)
        self.assertIn("midnight-village-new.apk", self.code)
        self.assertIn("-X PATCH", self.code)
        self.assertIn("-X DELETE", self.code)
        self.assertRegex(self.code, r"for attempt in 1 2 3")
        self.assertIn("app-arm64-v8a-release.apk", self.code)
        self.assertIn(
            "PUBLIC_ORIGIN: https://midnight-village-app-anthelion.vercel.app",
            self.code,
        )

    def test_vercel_redirects_the_short_address_to_the_asset(self):
        cfg = json.loads((ROOT / "frontend" / "vercel.json").read_text())
        (redirect,) = cfg["redirects"]
        self.assertEqual(redirect["source"], "/app")
        self.assertIs(redirect["permanent"], False)
        self.assertEqual(
            redirect["destination"],
            "https://github.com/doodla/midnight-village/releases/download/"
            "android-latest/midnight-village.apk",
        )
        # The single-page rewrite stays; Vercel answers redirects before rewrites.
        (rewrite,) = cfg["rewrites"]
        self.assertEqual(rewrite["destination"], "/index.html")
        # Which paths it takes (app routes only; a removed picture is a 404) is
        # judged on what Vercel compiles from the file: frontend/tool/web_smoke/
        # routes.test.cjs, run by "Web page smoke".


class WorkflowAfterMerge(unittest.TestCase):
    """The deployed check: runs after every merge, reads public addresses only."""

    def setUp(self):
        self.path = ROOT / ".github" / "workflows" / AFTER_MERGE[0]
        self.text = self.path.read_text()
        self.code = "\n".join(line.split("#", 1)[0] for line in self.text.splitlines())

    def test_exists_and_is_set_apart(self):
        self.assertIn(self.path, ALL_WORKFLOWS)
        self.assertNotIn(self.path, WORKFLOWS)

    def test_runs_on_every_push_to_main_and_by_hand_never_on_pull_requests(self):
        self.assertNotRegex(self.code, r"(?m)^  pull_request(_target)?:")
        self.assertRegex(self.code, r'(?m)^  push:\s*\n    branches: \["main"\]')
        self.assertRegex(self.code, r"(?m)^  workflow_dispatch:")
        # every merge may deploy: no paths filter
        self.assertNotRegex(self.code, r"(?m)^\s*paths(-ignore)?:")

    def test_is_not_a_required_check(self):
        ruleset = json.loads((ROOT / "docs" / "dev" / "main-ruleset.json").read_text())
        rules = {r["type"]: r.get("parameters", {}) for r in ruleset["rules"]}
        required = [
            c["context"]
            for c in rules["required_status_checks"]["required_status_checks"]
        ]
        names = re.findall(r"(?m)^    name:\s*(.+?)\s*$", self.text)
        self.assertTrue(names)
        for name in names:
            self.assertNotIn(name, required)

    def test_its_one_write_is_moving_the_live_branches_and_it_holds_no_secret(self):
        self.assertRegex(self.code, r"(?m)^permissions:\s*\n  contents: read\s*$")
        # the job may push (the two live branches); nothing else is granted
        self.assertEqual(re.findall(r"(?m)^\s+(\S+): write\b", self.code), ["contents"])
        # its one secret: the key the live branches' rule lets through (docs/dev/rulesets/)
        self.assertEqual(re.findall(r"secrets\.(\w+)", self.code), ["LIVE_DEPLOY_KEY"])
        self.assertRegex(self.code, r"(?m)^    environment: live\s*$")
        self.assertNotRegex(self.code, r"\bgit push\b")  # only the script pushes
        script = (ROOT / "tool" / "promote_live.py").read_text()
        pushes = re.findall(r'"push",\s*"origin",\s*f?"([^"]+)"', script)
        self.assertEqual(pushes, ["{head}:refs/heads/{branch}"])
        self.assertEqual(
            sorted(re.findall(r'"(live-[a-z]+)"', script)), ["live-app", "live-server"]
        )

    def test_vercel_deploys_each_project_from_its_live_branch_only(self):
        for folder, branch in (("backend", "live-server"), ("frontend", "live-app")):
            config = json.loads((ROOT / folder / "vercel.json").read_text())
            self.assertEqual(
                config["git"]["deploymentEnabled"], {branch: True, "**": False}, folder
            )

    def test_its_two_jobs_have_a_name_a_time_limit_and_run_only_on_main(self):
        jobs = jobs_of(self.text)
        self.assertEqual(list(jobs), ["promote", "live-game"])
        for job in jobs.values():
            self.assertRegex(job, r"(?m)^    name:\s*\S")
            self.assertRegex(job, r"(?m)^    timeout-minutes:\s*\d+")
            self.assertRegex(job, r"(?m)^    if:\s*github\.ref == 'refs/heads/main'")

    def test_the_live_game_is_tried_by_a_job_of_its_own_only_when_it_is_due(self):
        """A try that was not due must show as skipped, never as a passed step: the release
        tools read this job by its name (tool/live_proof.py)."""
        promote, live = jobs_of(self.text).values()
        self.assertIn(f"    name: {live_proof.LIVE_JOB}\n", live)
        self.assertRegex(live, r"(?m)^    needs: promote$")
        self.assertRegex(
            live, r"(?m)^    if: .+ && needs\.promote\.outputs\.due == 'true'$"
        )
        self.assertIn("run: uv run tool/live_due.py", promote)
        # a failed build is seen after every release, tried or not
        self.assertRegex(
            promote,
            r"uv run tool/live_builds\.py\n"
            r' +"\$\{\{ steps\.live\.outputs\.server \}\}"'
            r' "\$\{\{ steps\.live\.outputs\.app \}\}"\n',
        )
        self.assertNotRegex(self.code, r"\|\| *(true|:)|continue-on-error")
        self.assertIn("BUILD_UNSURE: ${{ steps.builds.outputs.unsure }}", promote)
        self.assertLess(promote.index("id: builds"), promote.index("id: due"))
        # a release that failed names its suspects too
        self.assertRegex(promote, r"id: due\n +if: \$\{\{ !cancelled\(\) \}\}")
        # a step out of time fails; a job out of time is only cancelled, and forgotten
        limits = [int(n) for n in re.findall(r"timeout-minutes: (\d+)", live)]
        self.assertGreater(limits[0], limits[1])
        self.assertIn("suspects: ${{ steps.due.outputs.suspects }}", promote)
        # `just release` waits for this step by its name
        self.assertIn(f"- name: {live_proof.MOVE_STEP}\n        id: live\n", promote)
        self.assertRegex(promote, r"(?m)^      statuses: read\b")
        self.assertIn("due: ${{ steps.due.outputs.due }}", promote)
        self.assertNotIn("deployed_check.py", promote)
        # it needs no right and no key: the only job with either moves the branches
        for word in ("permissions:", "secrets.", "environment:", "continue-on-error"):
            self.assertNotIn(word, live)
        self.assertIn("persist-credentials: false", live)
        self.assertLess(live.index("$SUSPECTS"), live.index("tool/deployed_check.py"))

    def test_moves_the_branches_then_checks_each_side_against_its_own_commit(self):
        self.assertTrue((ROOT / "tool" / "deployed_check.py").is_file())
        moved = self.code.index("tool/promote_live.py")
        checked = self.code.index("tool/deployed_check.py")
        self.assertLess(moved, checked)
        for side in ("server", "app"):
            self.assertIn(f"{side}: ${{{{ steps.live.outputs.{side} }}}}", self.code)
            self.assertIn(f'"${{{{ needs.promote.outputs.{side} }}}}"', self.code)
        # the deal and a restart reach the other phones only by socket: the one
        # check that opens one against the live server stays switched on
        self.assertIn("--sockets", self.code)
        # ... and its timings are kept, so two merges can be compared
        self.assertIn("--timings deployed-timings.json", self.code)
        self.assertIn("path: deployed-timings.json", self.code)
        self.assertTrue((ROOT / "tool" / "deployed_sockets.py").is_file())
        android = (ROOT / ".github" / "workflows" / PUBLISHING[0]).read_text()
        for name in ("API_ORIGIN", "PUBLIC_ORIGIN"):
            (line,) = re.findall(rf"(?m)^  {name}: \S+$", self.code)
            self.assertIn(line, android)

    def test_the_promotion_can_see_mains_checks_the_server_and_the_floor(self):
        """tool/promote_live.py waits for main's checks (it needs `checks: read` and the
        token), for the server (it needs its address), and proves the floor (it needs the
        whole history); skipping the waits is a person's choice on a manual run only."""
        job = jobs_of(self.text)["promote"]
        self.assertRegex(job, r"(?m)^      checks: read\b")
        self.assertRegex(job, r"(?m)^          fetch-depth: 0\b")
        step = self.code[self.code.index("id: live") :].split("\n      - name:")[0]
        self.assertIn("GH_TOKEN: ${{ github.token }}", step)
        self.assertIn('tool/promote_live.py --api "$API_ORIGIN"', step)
        self.assertIn("inputs.skip_waits", step)
        self.assertRegex(
            self.code,
            r"(?m)^      skip_waits:\s*\n(?:        .*\n)*?        default: false",
        )

    def test_the_web_build_says_which_commit_it_is(self):
        build = (ROOT / "frontend" / "tool" / "vercel_build.sh").read_text()
        self.assertIn("build/web/commit.txt", build)
        self.assertIn("VERCEL_GIT_COMMIT_SHA", build)


def write_token_problems(name, text):
    """What is wrong with the jobs of one workflow that hold a write token: an action not
    pinned by commit (a moved tag would run new code with that token), a pin without
    its version beside it, a checkout that keeps the token on disk in a job that never
    pushes with git."""
    code = "\n".join(line.split("#", 1)[0] for line in text.splitlines())
    everyone_writes = bool(re.search(r": write\b", code.split("\njobs:")[0]))
    problems = []
    raw_jobs = jobs_of(text)
    for job, body in jobs_of(code).items():
        if not (everyone_writes or re.search(r"(?m)^\s+[a-z-]+: write\b", body)):
            continue
        for ref in re.findall(r"\buses:\s*(\S+)", body):
            if not ref.startswith("./") and not re.search(r"@[0-9a-f]{40}$", ref):
                problems.append(
                    f"{name} job {job} holds a write token and runs `{ref}`: pin it by commit,"
                    " `owner/action@<40-hex sha>  # vX.Y.Z` (the sha of the tag:"
                    " `git ls-remote --tags https://github.com/owner/action`)."
                )
        for line in raw_jobs.get(job, "").splitlines():
            if re.search(r"uses:\s*\S+@[0-9a-f]{40}", line) and not re.search(
                r"#\s*v\d", line
            ):
                problems.append(
                    f"{name} job {job}: say the version beside the pin: `{line.strip()}  # vX.Y.Z`."
                )
        # a job that pushes keeps what it pushes with: the token, or a key given to the checkout
        pushes = re.search(r"\bgit push\b|tool/promote_live\.py|ssh-key:", body)
        if (
            "actions/checkout@" in body
            and not pushes
            and "persist-credentials: false" not in body
        ):
            problems.append(
                f"{name} job {job} holds a write token and its checkout keeps it on disk"
                " for nothing: add `persist-credentials: false` under the checkout's `with:`."
            )
    return problems


class WriteTokens(unittest.TestCase):
    """A job that holds a write token runs only code that cannot move under it, and keeps
    no token on disk that it does not use. Read from the files: no list of jobs here."""

    def test_every_job_with_a_write_token_holds_to_it(self):
        writers = 0
        for wf in ALL_WORKFLOWS:
            text = wf.read_text()
            writers += len(re.findall(r"(?m)^\s+[a-z-]+: write\b", text))
            with self.subTest(workflow=wf.name):
                self.assertEqual(write_token_problems(wf.name, text), [])
        self.assertGreaterEqual(writers, 3)

    def test_a_deliberate_break_is_caught_and_says_the_fix(self):
        broken = (
            "permissions:\n  contents: read\n"
            "jobs:\n"
            "  publish:\n"
            "    name: Publish\n"
            "    permissions:\n      contents: write\n"
            "    steps:\n"
            "      - uses: actions/checkout@v4\n"
            "      - uses: some/action@0123456789012345678901234567890123456789\n"
            "  tests:\n"
            "    name: Tests\n"
            "    steps:\n"
            "      - uses: actions/checkout@v4\n"
        )
        problems = write_token_problems("x.yml", broken)
        self.assertEqual(len(problems), 3, problems)  # tests reads only: not judged
        self.assertIn("pin it by commit", problems[0])
        self.assertIn("say the version", problems[1])
        self.assertIn("persist-credentials: false", problems[2])


class TheBreaksRunOnceAWeek(unittest.TestCase):
    """The recorded breaks cost every pull request minutes and caught no bug there (#419)."""

    def setUp(self):
        self.path = ROOT / ".github" / "workflows" / WEEKLY[0]
        self.code = "\n".join(
            line.split("#", 1)[0] for line in self.path.read_text().splitlines()
        )

    def test_every_break_runs_by_the_clock_or_by_hand_only(self):
        self.assertRegex(
            self.code, r'(?m)^  schedule:\n    - cron: "\d+ \d+ \* \* \d"$'
        )
        self.assertRegex(self.code, r"(?m)^  workflow_dispatch:$")
        self.assertNotRegex(self.code, r"(?m)^  (push|pull_request(_target)?):")
        self.assertRegex(self.code, r"(?m)^ +run: just prove-guards$")

    def test_no_other_workflow_runs_a_break(self):
        for wf in ALL_WORKFLOWS:
            if wf != self.path:
                self.assertNotIn("just prove-guards", wf.read_text(), wf.name)

    def test_it_writes_nothing_and_holds_no_secret(self):
        self.assertNotIn("write", self.code)
        self.assertNotIn("secrets.", self.code)


class WorkflowMainIsRed(unittest.TestCase):
    """Main's own runs are watched, and one issue says when main is red."""

    def setUp(self):
        self.path = ROOT / ".github" / "workflows" / WATCHING[0]
        self.text = self.path.read_text()
        self.code = "\n".join(line.split("#", 1)[0] for line in self.text.splitlines())
        self.tool = by_path.load(ROOT / "tool" / "main_red.py")

    def test_exists_and_is_set_apart(self):
        self.assertIn(self.path, ALL_WORKFLOWS)
        self.assertNotIn(self.path, WORKFLOWS)

    def test_it_watches_every_workflow_that_runs_on_main_by_its_real_name(self):
        named = re.search(r"workflows: \[(.*?)\]", self.code)
        assert named, "the watcher names no workflows"
        watched = re.findall(r'"([^"]+)"', named.group(1))
        runs_on_main = []
        for wf in ALL_WORKFLOWS:
            text = wf.read_text()
            if wf.name in WATCHING or wf.name in PUBLISHING:
                continue
            if re.search(
                r"(?m)^  push:\s*\n(?:\s*#.*\n)*"
                r'    branches: \["main"(, "spec/\*\*", "release/\*\*")?\]',
                text,
            ) or (wf.name in WEEKLY):
                name = re.search(r"(?m)^name:\s*(.+?)\s*$", text)
                assert name, f"{wf}: no name"
                runs_on_main.append(name.group(1))
        self.assertEqual(sorted(watched), sorted(runs_on_main))
        self.assertEqual(sorted(self.tool.WATCHED), sorted(watched))

    def test_it_runs_only_after_mains_own_runs_never_on_a_pull_request(self):
        self.assertNotRegex(self.code, r"(?m)^  pull_request(_target)?:")
        self.assertNotRegex(self.code, r"(?m)^  push:")
        self.assertRegex(self.code, r'(?m)^    branches: \["main"\]')
        self.assertIn("github.event.workflow_run.event != 'pull_request'", self.code)

    def test_a_workflow_is_green_by_its_newest_run_on_main_whatever_started_it(self):
        passed = {"status": "completed", "conclusion": "success"}
        failed = {**passed, "conclusion": "failure"}
        for runs, green in (
            ([{**passed, "event": "push"}, {**failed, "event": "push"}], True),
            ([{**failed, "event": "schedule"}], False),
            ([{**passed, "event": "workflow_dispatch"}], True),
            ([{**passed, "event": "pull_request"}, {**failed, "event": "push"}], False),
            ([], True),
        ):
            with self.subTest(runs=runs):
                self.tool.gh = lambda *_a, runs=runs: json.dumps(runs)
                self.assertEqual(self.tool.newest_passed("Guards bite"), green)

    def test_a_run_by_hand_turns_no_other_workflow_green(self):
        runs = [
            {
                "status": "completed",
                "conclusion": "success",
                "event": "workflow_dispatch",
            },
            {"status": "completed", "conclusion": "failure", "event": "push"},
        ]
        self.tool.gh = lambda *_a: json.dumps(runs)
        self.assertFalse(self.tool.newest_passed("Flutter Tests"))

    def test_a_live_check_that_failed_by_hand_is_not_green_by_an_older_one(self):
        runs: list[dict] = [
            {
                "status": "completed",
                "conclusion": "failure",
                "event": "workflow_dispatch",
            },
            {"status": "completed", "conclusion": "success", "event": "push"},
        ]
        runs[1].update(databaseId=1)
        self.tool.gh = lambda *a: json.dumps({"jobs": []} if a[1] == "view" else runs)
        self.assertFalse(self.tool.newest_passed("Deployed Check"))
        self.assertTrue(self.tool.newest_passed("Flutter Tests"))
        runs[0].update(conclusion="cancelled", attempt=2)  # the red one, run again
        self.assertFalse(self.tool.newest_passed("Deployed Check"))
        runs[0].update(attempt=1)  # cut off before it could say anything
        self.assertTrue(self.tool.newest_passed("Deployed Check"))

    def test_a_red_live_check_says_where_its_suspects_are(self):
        said: list[tuple] = []
        self.tool.gh = lambda *a: said.append(a) or "[]"
        told = {
            "RUN_CONCLUSION": "failure",
            "RUN_WORKFLOW": "Deployed Check",
            "RUN_URL": "u",
            "RUN_SHA": "a" * 40,
        }
        with mock.patch.dict(os.environ, told):
            self.tool.main()
        self.assertIn("every change since the last try that passed", said[-1][-1])

    def test_a_red_weekly_run_blames_no_one_merge(self):
        weekly, merge = self.tool.opening(weekly=True), self.tool.opening(weekly=False)
        self.assertIn("since the last green weekly run", weekly)
        self.assertNotIn("the merge named above", weekly)
        self.assertIn("the merge named above", merge)

    def test_its_one_write_is_the_issue_and_it_holds_no_secret(self):
        writes = re.findall(r"(?m)^\s+([a-z-]+): write", self.code)
        self.assertEqual(writes, ["issues"])
        self.assertNotIn("secrets.", self.code)

    def test_is_not_a_required_check(self):
        ruleset = json.loads((ROOT / "docs" / "dev" / "main-ruleset.json").read_text())
        rules = {r["type"]: r.get("parameters", {}) for r in ruleset["rules"]}
        required = [
            c["context"]
            for c in rules["required_status_checks"]["required_status_checks"]
        ]
        for name in re.findall(r"(?m)^    name:\s*(.+?)\s*$", self.text):
            self.assertNotIn(name, required)

    def test_one_issue_opens_on_the_first_failure_and_closes_when_all_is_green(self):
        decide = self.tool.decide
        self.assertEqual(decide("failure", False, False), "open")
        self.assertEqual(decide("failure", True, False), "add")
        self.assertEqual(decide("success", True, True), "close")
        # one workflow passing while another is still red does not close it
        self.assertEqual(decide("success", True, False), "nothing")
        self.assertEqual(decide("success", False, True), "nothing")
        self.assertEqual(decide("cancelled", False, False), "nothing")
        # a run cut short proved nothing, and the next weekly one is a week away
        self.assertEqual(decide("timed_out", False, False), "open")
        self.assertEqual(decide("cancelled", False, False, weekly=True), "open")


def setup_uv_versions(text: str) -> list[str | None]:
    """The `version:` each setup-uv step asks for, None for a step that asks for none."""
    lines = text.splitlines()
    found: list[str | None] = []
    for i, line in enumerate(lines):
        if "uses: astral-sh/setup-uv@" not in line:
            continue
        indent = len(line) - len(line.lstrip())
        version = None
        for later in lines[i + 1 :]:
            if later.strip() and len(later) - len(later.lstrip()) < indent:
                break
            asked = re.match(r'\s+version:\s*"?([^"\s]+)"?\s*$', later)
            if asked:
                version = asked.group(1)
        found.append(version)
    return found


class OneUv(unittest.TestCase):
    """Every workflow installs the same exact uv, the one the repo's uv.toml allows."""

    def test_every_setup_uv_step_pins_one_exact_version(self):
        versions = {wf.name: setup_uv_versions(wf.read_text()) for wf in ALL_WORKFLOWS}
        asked = [v for vs in versions.values() for v in vs]
        self.assertGreaterEqual(len(asked), 9, versions)
        self.assertNotIn(None, asked, f"a setup-uv step pins no version: {versions}")
        self.assertEqual(len(set(asked)), 1, f"setup-uv versions differ: {versions}")
        self.assertRegex(asked[0] or "", r"^\d+\.\d+\.\d+$")

    def test_the_pinned_uv_meets_the_repo_s_required_version(self):
        floor = re.search(
            r'(?m)^required-version = ">=(\d+)\.(\d+)(?:\.(\d+))?"$',
            (ROOT / "uv.toml").read_text(),
        )
        assert floor, "uv.toml: no required-version floor"
        pinned = setup_uv_versions(
            (ROOT / ".github/workflows/backend-tests.yml").read_text()
        )[0]
        assert pinned, "backend-tests.yml: setup-uv pins no version"
        least = tuple(int(n or 0) for n in floor.groups())
        self.assertGreaterEqual(tuple(int(n) for n in pinned.split(".")), least)

    def test_a_step_without_a_version_is_seen(self):
        text = (
            "      - name: Install uv\n"
            "        uses: astral-sh/setup-uv@v5\n"
            "        with:\n"
            "          enable-cache: true\n"
            "      - name: Next\n"
            "        uses: astral-sh/setup-uv@v5\n"
            "        with:\n"
            '          version: "0.11.32"\n'
        )
        self.assertEqual(setup_uv_versions(text), [None, "0.11.32"])


class OneJust(unittest.TestCase):
    """One download that failed turned main red with no test run (#489): just comes from one
    shared step, pinned, that tries the download again and nothing else."""

    ACTION = ROOT / ".github/actions/install-just/action.yml"

    def install(self, fails: int) -> tuple[subprocess.CompletedProcess, int]:
        """The step's own script, with a uv that fails so many times first."""
        script = self.ACTION.read_text().split("run: |\n", 1)[1]
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            for name, body in {
                "uv": f"""echo "$@" >> {home}/asked
                    [ $(wc -l < {home}/asked) -gt {fails} ] || exit 2
                    printf '#!/bin/sh\\necho just\\n' > "$UV_TOOL_BIN_DIR/just"
                    chmod +x "$UV_TOOL_BIN_DIR/just" """,
                "sleep": ":",
            }.items():
                (home / name).write_text(f"#!/bin/bash\n{body}\n")
                (home / name).chmod(0o755)
            (home / ".local/bin").mkdir(parents=True)
            env = dict(os.environ, HOME=folder, JUST="1.2.3")
            env |= {"PATH": f"{home}:{env['PATH']}", "GITHUB_PATH": f"{home}/path"}
            done = subprocess.run(
                ["bash", "-e", "-c", script], env=env, capture_output=True, text=True
            )
            self.assertEqual((home / "path").read_text(), f"{home}/.local/bin\n")
            asked = (home / "asked").read_text().splitlines()
            self.assertTrue(all("rust-just==1.2.3" in a for a in asked), asked)
        return done, len(asked)

    def test_every_workflow_uses_the_one_step(self):
        for wf in ALL_WORKFLOWS:
            text = wf.read_text()
            with self.subTest(wf.name):
                self.assertNotIn("setup-just", text)
                self.assertEqual(
                    text.count("- name: Install just"),
                    text.count("uses: ./.github/actions/install-just"),
                )
        self.assertRegex(self.ACTION.read_text(), r'JUST: "\d+\.\d+\.\d+"')

    def test_a_download_that_fails_twice_is_tried_again(self):
        done, tries = self.install(fails=2)
        self.assertEqual((done.returncode, tries), (0, 3), done.stderr)

    def test_one_that_keeps_failing_is_red(self):
        done, tries = self.install(fails=9)
        self.assertEqual((done.returncode, tries), (1, 3), done.stderr)


if __name__ == "__main__":
    unittest.main()
