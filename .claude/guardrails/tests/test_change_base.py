"""A change is compared with the main it was built on, not with main as it is now
(tool/change_base.py). Main moving under a running check must not be blamed on the
change being checked.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import ast
import importlib.util
import itertools
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
GITHUB = ("GITHUB_EVENT_NAME", "GITHUB_BASE_REF", "GITHUB_HEAD_REF", "GITHUB_WORKSPACE")
GUARD = "// Guard file: a change here needs its line in the pull request.\nconst floor = 14;\n"


def where(text: str) -> int:
    """The line of tool/change_base.py that holds `text`, for a failure's message."""
    lines = (REPO / "tool" / "change_base.py").read_text().splitlines()
    return next(n for n, line in enumerate(lines, 1) if text in line)


def load(name: str, root: Path):
    spec = importlib.util.spec_from_file_location(name, REPO / "tool" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.ROOT = root
    return module


class Seeded(unittest.TestCase):
    """A remote with main, a clone on a branch, and main moving on afterwards."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        top = Path(self.tmp.name)
        self.remote, self.root = top / "remote", top / "work"
        self.remote.mkdir()
        self.git(self.remote, "init", "-q", "-b", "main")
        self.put(self.remote, "test/a_guard_test.dart", GUARD)
        self.put(self.remote, "test/other_guard_test.dart", GUARD)
        self.commit(self.remote, "main")
        self.git(top, "clone", "-q", str(self.remote), str(self.root))
        self.git(self.root, "checkout", "-q", "-b", "change")
        self.put(self.root, "lib/new.dart", "const x = 1;\n")
        self.commit(self.root, "the change")
        self.built_on = self.rev(self.root, "origin/main")
        # someone else's pull request merges: it edits a guard
        self.put(self.remote, "test/other_guard_test.dart", GUARD + "const more = 1;\n")
        self.commit(self.remote, "another change")
        self.git(self.root, "fetch", "-q", "origin")
        for name in (*GITHUB, "PR_BODY"):
            was = os.environ.pop(name, None)
            if was is not None:
                self.addCleanup(os.environ.__setitem__, name, was)
            self.addCleanup(os.environ.pop, name, None)

    def pull_request(self, into: str, checkout: Path, head: str = "a-branch") -> None:
        """The variables GitHub's job sets on a pull request, its checkout at `checkout`."""
        os.environ.update(
            GITHUB_EVENT_NAME="pull_request",
            GITHUB_BASE_REF=into,
            GITHUB_HEAD_REF=head,
            GITHUB_WORKSPACE=str(checkout),
        )

    def tearDown(self):
        self.tmp.cleanup()

    def git(self, where: Path, *args: str) -> str:
        return subprocess.run(
            [
                "git",
                "-C",
                str(where),
                "-c",
                "user.email=t@t",
                "-c",
                "user.name=t",
                *args,
            ],
            check=True,
            capture_output=True,
            text=True,
        ).stdout

    def put(self, where: Path, name: str, text: str) -> None:
        path = where / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def commit(self, where: Path, message: str) -> None:
        self.git(where, "add", "-A")
        self.git(where, "commit", "-q", "-m", message)

    def rev(self, where: Path, ref: str) -> str:
        return self.git(where, "rev-parse", ref).strip()


class ChangeBase(Seeded):
    def test_a_branch_behind_main_is_compared_with_where_it_left(self):
        base = load("change_base", self.root).change_base(self.root)
        self.assertEqual(base, self.built_on)
        self.assertNotEqual(base, self.rev(self.root, "origin/main"))

    def test_a_guard_edited_on_main_meanwhile_is_not_this_changes_edit(self):
        os.environ["PR_BODY"] = "nothing about guards"
        self.assertEqual(load("guard_edits", self.root).main([]), 0)

    def test_on_a_pull_request_it_is_the_merge_commits_first_parent(self):
        """GitHub's checkout: a shallow merge of the branch into the main of that
        moment; main has moved again by the time the check fetches it."""
        merged_into = self.rev(self.root, "origin/main")
        self.git(self.root, "checkout", "-q", "--detach", "origin/main")
        self.git(self.root, "merge", "-q", "--no-ff", "-m", "merge", "change")
        merge = self.rev(self.root, "HEAD")
        self.git(self.root, "push", "-q", "origin", f"{merge}:refs/heads/pull-merge")
        self.put(self.remote, "test/a_guard_test.dart", GUARD + "const later = 2;\n")
        self.git(self.remote, "checkout", "-q", "main")
        self.commit(self.remote, "main moves while the check runs")
        shallow = Path(self.tmp.name) / "shallow"
        self.git(
            Path(self.tmp.name),
            "clone",
            "-q",
            "--depth=1",
            "--branch",
            "pull-merge",
            self.remote.as_uri(),
            str(shallow),
        )
        self.pull_request("main", shallow)
        self.assertEqual(load("change_base", shallow).change_base(shallow), merged_into)
        os.environ["PR_BODY"] = "nothing about guards"
        self.assertEqual(load("guard_edits", shallow).main([]), 0)

    def test_the_changes_own_guard_edit_still_needs_its_line(self):
        self.put(self.root, "test/a_guard_test.dart", GUARD.replace("14", "12"))
        self.commit(self.root, "loosen")
        os.environ["PR_BODY"] = "nothing about guards"
        self.assertEqual(load("guard_edits", self.root).main([]), 1)
        os.environ["PR_BODY"] = (
            "Guards changed\n- a_guard_test.dart: the clock needs a smaller floor\n"
        )
        self.assertEqual(load("guard_edits", self.root).main([]), 0)

    def test_a_pull_requests_target_answers_only_for_the_checkout_github_made(self):
        """GitHub's variables are set for every step of its job, the guardrail tests'
        own temporary repositories included."""
        msg = (
            f"tool/change_base.py:{where('def _target')}: a pull request's target was used"
            " for a repository or commit GitHub did not check out. Fix: take the target"
            " only when root is GITHUB_WORKSPACE and head is HEAD."
        )
        tool = load("change_base", self.root)
        self.pull_request("spec/demo", REPO)
        self.assertEqual(tool.base_ref(self.root), tool.MAIN, msg)
        self.assertEqual(tool.change_base(self.root), self.built_on, msg)
        self.pull_request("spec/demo", self.root)
        self.assertEqual(tool.base_ref(self.root, "change"), tool.MAIN, msg)
        self.assertEqual(
            tool.change_base(self.root, None, "change"), self.built_on, msg
        )
        self.assertEqual(tool.base_ref(self.root), "origin/spec/demo")

    def test_no_main_anywhere_is_nothing_to_compare_with(self):
        self.assertIsNone(
            load("change_base", self.root).change_base(self.root, "nowhere/main")
        )


class SpecBranch(Seeded):
    """A spec branch `spec/demo` with two tickets cut from it; the first lands on it
    (squashed, as a pull request does) after the second was cut."""

    def setUp(self):
        super().setUp()
        self.git(self.remote, "checkout", "-q", "-b", "spec/demo")
        self.put(self.remote, "lib/spec.dart", "const spec = 1;\n")
        self.commit(self.remote, "the spec starts")
        self.git(self.remote, "checkout", "-q", "main")
        self.git(self.root, "fetch", "-q", "origin")
        self.cut = self.rev(self.root, "origin/spec/demo")
        self.ticket("ticket-1", "lib/one.dart")
        self.put(self.root, "test/a_guard_test.dart", GUARD.replace("14", "12"))
        self.commit(self.root, "ticket 1 loosens a guard")
        self.ticket("ticket-2", "lib/two.dart")
        self.git(self.root, "push", "-q", "origin", "ticket-1")
        self.git(self.remote, "checkout", "-q", "spec/demo")
        self.git(self.remote, "merge", "-q", "--squash", "ticket-1")
        self.git(self.remote, "commit", "-q", "-m", "ticket 1 (#1)")
        self.git(self.remote, "checkout", "-q", "main")
        self.git(self.root, "fetch", "-q", "origin")
        self.git(self.root, "checkout", "-q", "ticket-2")
        self.tool = load("change_base", self.root)

    def ticket(self, name: str, path: str) -> None:
        self.git(self.root, "checkout", "-q", "-b", name, "origin/spec/demo")
        self.put(self.root, path, "const t = 1;\n")
        self.commit(self.root, name)

    def changed(self) -> list[str]:
        base = self.tool.change_base(self.root)
        return self.git(self.root, "diff", "--name-only", base).split()

    def test_a_ticket_cut_from_a_spec_branch_that_moved_is_compared_with_where_it_left_it(
        self,
    ):
        self.assertNotEqual(self.rev(self.root, "origin/spec/demo"), self.cut)
        self.assertEqual(self.tool.base_ref(self.root), "origin/spec/demo")
        self.assertEqual(self.tool.change_base(self.root), self.cut)
        self.assertEqual(self.changed(), ["lib/two.dart"])

    def test_the_first_tickets_guard_edit_is_not_the_second_tickets(self):
        self.git(self.root, "merge", "-q", "--no-edit", "origin/spec/demo")
        os.environ["PR_BODY"] = "nothing about guards"
        self.assertEqual(load("guard_edits", self.root).main([]), 0)
        self.put(self.root, "test/other_guard_test.dart", GUARD.replace("14", "10"))
        self.commit(self.root, "ticket 2 loosens another")
        self.assertEqual(load("guard_edits", self.root).main([]), 1)

    def test_a_ticket_cut_from_main_after_the_spec_was_released_is_compared_with_main(
        self,
    ):
        self.git(
            self.remote,
            "merge",
            "-q",
            "--no-ff",
            "-m",
            "release spec/demo",
            "spec/demo",
        )
        self.git(self.root, "fetch", "-q", "origin")
        self.git(self.root, "checkout", "-q", "-b", "after", "origin/main")
        self.put(self.root, "lib/after.dart", "const a = 1;\n")
        self.commit(self.root, "after the release")
        self.assertEqual(self.tool.base_ref(self.root), "origin/main")
        self.assertEqual(
            self.tool.change_base(self.root), self.rev(self.root, "origin/main")
        )
        self.assertEqual(self.changed(), ["lib/after.dart"])

    def test_a_ticket_cut_from_main_beside_a_spec_branch_is_compared_with_main(self):
        self.git(self.root, "checkout", "-q", "-b", "elsewhere", "origin/main")
        self.put(self.root, "lib/elsewhere.dart", "const e = 1;\n")
        self.commit(self.root, "a tool change")
        self.assertEqual(self.tool.base_ref(self.root), "origin/main")
        self.assertEqual(self.changed(), ["lib/elsewhere.dart"])

    def test_the_spec_branch_itself_is_compared_with_main(self):
        self.git(self.root, "checkout", "-q", "-b", "spec/demo", "origin/spec/demo")
        self.assertEqual(self.tool.base_ref(self.root), "origin/main")
        self.assertEqual(
            self.tool.base_ref(self.root, "origin/spec/demo"), "origin/main"
        )
        self.assertIn("lib/one.dart", self.changed())

    def test_the_nearest_of_two_spec_branches_it_holds_is_the_one(self):
        self.git(
            self.root, "push", "-q", "origin", "origin/spec/demo:refs/heads/spec/inner"
        )
        self.git(self.remote, "checkout", "-q", "spec/inner")
        self.put(self.remote, "lib/inner.dart", "const i = 1;\n")
        self.commit(self.remote, "inner starts")
        self.git(self.root, "fetch", "-q", "origin")
        self.git(self.root, "checkout", "-q", "-b", "deep", "origin/spec/inner")
        self.put(self.root, "lib/deep.dart", "const d = 1;\n")
        self.commit(self.root, "deep")
        self.put(self.remote, "lib/inner.dart", "const i = 2;\n")
        self.commit(self.remote, "inner moves")
        self.git(self.remote, "checkout", "-q", "main")
        self.git(self.root, "fetch", "-q", "origin")
        self.assertEqual(self.tool.base_ref(self.root), "origin/spec/inner")
        self.assertEqual(self.changed(), ["lib/deep.dart"])

    def test_a_missing_spec_branch_named_is_fetched(self):
        self.git(self.root, "update-ref", "-d", "refs/remotes/origin/spec/demo")
        base = self.tool.change_base(self.root, "origin/spec/demo")
        self.assertEqual(base, self.cut)
        self.assertEqual(self.changed(), ["lib/two.dart"])

    def test_on_a_pull_request_into_the_spec_its_target_is_the_base_and_main_stays_main(
        self,
    ):
        spec_tip = self.rev(self.root, "origin/spec/demo")
        self.git(self.root, "checkout", "-q", "--detach", "origin/spec/demo")
        self.git(self.root, "merge", "-q", "--no-ff", "-m", "merge", "ticket-2")
        self.pull_request("spec/demo", self.root)
        self.assertEqual(self.tool.base_ref(self.root), "origin/spec/demo")
        self.assertEqual(self.tool.change_base(self.root), spec_tip)
        self.assertEqual(self.tool.change_base(self.root, "origin/spec/demo"), spec_tip)
        self.assertEqual(
            self.tool.change_base(self.root, self.tool.MAIN),
            self.rev(self.root, "origin/main"),
        )

    def compared_with_main(self, *own: str) -> None:
        """HEAD is compared with main, and what it holds of its own is its change."""
        msg = (
            f"tool/change_base.py:{where('own = _git(')}: origin/spec/demo holds this"
            " branch, so it is not what it was cut from. Fix: compare with main."
        )
        self.assertEqual(self.tool.base_ref(self.root), self.tool.MAIN, msg)
        changed = self.changed()
        for path in own:
            self.assertIn(path, changed, msg)

    def test_detached_at_the_spec_branch_its_work_is_its_change(self):
        self.git(self.root, "checkout", "-q", "--detach", "origin/spec/demo")
        self.compared_with_main("lib/spec.dart", "lib/one.dart")

    def test_a_branch_of_another_name_at_the_spec_tip_shows_the_whole_spec(self):
        self.git(
            self.root, "checkout", "-q", "-b", "worktree-agent-1", "origin/spec/demo"
        )
        self.compared_with_main("lib/spec.dart", "lib/one.dart")

    def test_the_spec_with_main_merged_in_its_release_shows_the_spec_not_main(self):
        self.put(self.remote, "lib/main.dart", "const m = 1;\n")
        self.commit(self.remote, "main moves")
        self.git(self.root, "fetch", "-q", "origin")
        self.git(self.root, "checkout", "-q", "-b", "release", "origin/spec/demo")
        self.git(self.root, "merge", "-q", "--no-edit", "origin/main")
        self.compared_with_main("lib/spec.dart", "lib/one.dart")
        self.assertNotIn("lib/main.dart", self.changed())

    def test_a_branch_for_main_the_spec_took_in_keeps_its_guard_edit(self):
        self.git(self.root, "checkout", "-q", "-b", "tool-fix", "origin/main")
        self.put(self.root, "test/other_guard_test.dart", GUARD.replace("14", "10"))
        self.commit(self.root, "a tool fix loosens a guard")
        self.git(self.root, "push", "-q", "origin", "tool-fix")
        self.git(self.remote, "checkout", "-q", "spec/demo")
        self.git(self.remote, "merge", "-q", "--no-edit", "tool-fix")
        self.git(self.remote, "checkout", "-q", "main")
        self.git(self.root, "fetch", "-q", "origin")
        self.compared_with_main("test/other_guard_test.dart")
        os.environ["PR_BODY"] = "nothing about guards"
        self.assertEqual(load("guard_edits", self.root).main([]), 1)
        self.put(self.root, "tool/fix.py", "x = 1\n")
        self.commit(self.root, "one more")
        self.compared_with_main("test/other_guard_test.dart", "tool/fix.py")

    def test_the_branch_a_spec_was_cut_from_shows_its_own_work(self):
        self.git(self.root, "checkout", "-q", "-b", "spec-doc", "origin/main")
        self.put(self.root, "docs/spec.md", "# the spec\n")
        self.commit(self.root, "the spec is written")
        self.git(self.root, "push", "-q", "origin", "spec-doc:spec/new")
        self.git(self.root, "fetch", "-q", "origin")
        self.compared_with_main("docs/spec.md")

    def test_of_two_specs_it_left_at_one_commit_it_is_the_one_that_has_not_moved_on(
        self,
    ):
        """spec/a was cut from spec/demo after ticket-2 left it: ticket-2 holds none of
        spec/a's own work, so it is spec/demo's, whatever the names."""
        self.git(
            self.root, "push", "-q", "origin", "origin/spec/demo:refs/heads/spec/a"
        )
        self.git(self.remote, "checkout", "-q", "spec/a")
        self.put(self.remote, "lib/a.dart", "const a = 1;\n")
        self.commit(self.remote, "spec a starts")
        self.git(self.remote, "checkout", "-q", "main")
        self.git(self.root, "fetch", "-q", "origin")
        self.assertEqual(self.tool.base_ref(self.root), "origin/spec/demo")

    def test_a_pull_request_of_main_into_the_spec_has_nothing_of_its_own(self):
        """It carries main: main's guard edits were explained on main's own pull requests."""
        self.put(
            self.remote, "test/other_guard_test.dart", GUARD + "const again = 3;\n"
        )
        self.commit(self.remote, "main edits a guard again")
        self.git(self.root, "fetch", "-q", "origin")
        self.git(self.root, "checkout", "-q", "--detach", "origin/spec/demo")
        self.git(self.root, "merge", "-q", "--no-ff", "-m", "merge", "origin/main")
        self.pull_request("spec/demo", self.root, head="main")
        self.assertEqual(self.tool.change_base(self.root), self.rev(self.root, "HEAD"))
        os.environ["PR_BODY"] = "nothing about guards"
        self.assertEqual(load("guard_edits", self.root).main([]), 0)


class PreviousBuildOfASpecTicket(Seeded):
    """GitHub's shallow checkout of a ticket's pull request into spec/x, after main
    gained a migration the spec does not hold yet."""

    MIGRATIONS = "backend/apps/onuw/migrations/"

    def setUp(self):
        super().setUp()
        (self.remote / "tool").mkdir()
        for name in ("change_base.py", "previous_build_check.sh"):
            shutil.copy2(REPO / "tool" / name, self.remote / "tool" / name)
        self.put(self.remote, self.MIGRATIONS + "0001_initial.py", "")
        self.commit(self.remote, "the tools and a migration")
        self.holds = self.rev(self.remote, "main")
        self.git(self.remote, "checkout", "-q", "-b", "spec/x")
        self.put(self.remote, "lib/x.dart", "const x = 1;\n")
        self.commit(self.remote, "the spec starts")
        self.git(self.remote, "checkout", "-q", "main")
        self.put(self.remote, self.MIGRATIONS + "0002_main_adds_field.py", "")
        self.commit(self.remote, "main gains a migration")
        for n in range(2):
            self.put(self.remote, f"lib/m{n}.dart", "const m = 1;\n")
            self.commit(self.remote, f"main moves {n}")
        self.git(self.root, "fetch", "-q", "origin")
        self.git(self.root, "checkout", "-q", "-b", "ticket", "origin/spec/x")
        self.put(self.root, "lib/ticket.dart", "const t = 1;\n")
        self.commit(self.root, "the ticket")
        self.git(self.root, "push", "-q", "origin", "ticket")
        self.git(self.remote, "checkout", "-q", "-b", "pull-merge", "spec/x")
        self.git(self.remote, "merge", "-q", "--no-ff", "-m", "merge", "ticket")
        self.git(self.remote, "checkout", "-q", "main")

    def shallow(self) -> Path:
        path = Path(self.tmp.name) / "pull"
        self.git(
            Path(self.tmp.name),
            "clone",
            "-q",
            "--depth=1",
            "--branch",
            "pull-merge",
            self.remote.as_uri(),
            str(path),
        )
        self.pull_request("spec/x", path)
        return path

    def test_the_previous_build_is_the_main_the_spec_holds_not_mains_tip(self):
        checkout = self.shallow()
        tool = load("change_base", checkout)
        self.assertEqual(tool.change_base(checkout, tool.MAIN), self.holds)
        run = subprocess.run(
            [str(checkout / "tool" / "previous_build_check.sh")],
            cwd=checkout,
            capture_output=True,
            text=True,
        )
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertIn("no migration in this change", run.stdout)

    def test_past_its_bound_it_stops_and_says_what_to_do_never_takes_the_tip(self):
        checkout = self.shallow()
        tool = load("change_base", checkout)
        tool.DEEPEN = (1,)
        with self.assertRaises(tool.NotHere) as stop:
            tool.change_base(checkout, tool.MAIN)
        self.assertIn("git fetch --unshallow origin", str(stop.exception.code))


MAIN_REF = (
    r"(refs/remotes/origin/main|refs/heads/main|origin/main|\.\.main\b|\bmain\.\.)"
)
MAIN_WRITTEN = re.compile(rf"^\S*{MAIN_REF}\S*$")
# In a shell line: a ref of main as a word, or `origin main` side by side.
MAIN_IN_SHELL = re.compile(rf"(?<![\w/-]){MAIN_REF}(?![\w/-])|\borigin main\b")
# A quoted string with a space and no command in it is words for a person, not a ref.
PROSE = re.compile(r'"[^"$]* [^"$]*"|' + r"'[^']* [^']*'")


def names_main(path: Path) -> list[str]:
    """`file:line` of each git ref of main written out in `path`: a string that is a
    ref (`"origin/main"`, `f"HEAD..origin/main"`), `"origin", "main"` side by side, or
    `"origin/" + "main"`; in a shell script or a justfile, such a word on a line that is
    not a comment and not inside a sentence in quotes."""
    rel = path.relative_to(REPO) if path.is_relative_to(REPO) else path.name
    if path.suffix != ".py":
        found = []
        for n, line in enumerate(path.read_text().splitlines(), 1):
            if not line.lstrip().startswith("#") and MAIN_IN_SHELL.search(
                PROSE.sub("", line)
            ):
                found.append(f"{rel}:{n}")
        return found
    tree = ast.parse(path.read_text(), str(path))
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, str):
            if MAIN_WRITTEN.match(node.value):
                found.append(f"{rel}:{node.lineno}")
        if (
            isinstance(node, ast.BinOp)
            and isinstance(node.op, ast.Add)
            and isinstance(node.left, ast.Constant)
            and isinstance(node.right, ast.Constant)
            and MAIN_WRITTEN.match(f"{node.left.value}{node.right.value}")
        ):
            found.append(f"{rel}:{node.lineno}")
        items = (
            node.args
            if isinstance(node, ast.Call)
            else node.elts
            if isinstance(node, (ast.List, ast.Tuple))
            else []
        )
        for a, b in itertools.pairwise(items):
            if (
                isinstance(a, ast.Constant)
                and a.value == "origin"
                and isinstance(b, ast.Constant)
                and b.value == "main"
            ):
                found.append(f"{rel}:{a.lineno}")
    return sorted(found, key=lambda hit: int(hit.rsplit(":", 1)[1]))


def tools_and_hooks() -> list[Path]:
    """Every tool and hook, Python, shell and justfile; not tests, which build their own
    repositories, and not tool/change_base.py, the one place main is named."""
    listed = subprocess.run(
        ["git", "-C", str(REPO), "ls-files", "*.py", "*.sh", "*justfile"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.split()
    return [
        REPO / name
        for name in listed
        if (name.endswith((".sh", "justfile")) or name.startswith(PY_TOOLS))
        and not Path(name).name.startswith("test_")
        and not Path(name).stem.endswith("_test")
        and name != "tool/change_base.py"
        and (REPO / name).is_file()
    ]


PY_TOOLS = ("tool/", ".claude/hooks/", "frontend/tool/")


class MainOnlyThroughOneName(unittest.TestCase):
    """Every tool asks tool/change_base.py what a change is built on; one that means
    main itself (a release, main's own runs) takes its `MAIN`, a shell script its
    `--ref` or `--main`. Written out, a ref of main compares a spec branch's ticket
    with main and nobody sees it."""

    def test_no_tool_or_hook_writes_main_out(self):
        files = tools_and_hooks()
        self.assertTrue(any(p.suffix == ".sh" for p in files))
        self.assertTrue(any(p.name == "justfile" for p in files))
        found = [hit for path in files for hit in names_main(path)]
        self.assertEqual(
            found,
            [],
            "\n".join(
                f"{hit}: names main directly. Fix: `from change_base import base_ref, change_base`"
                " for what this change is built on, or `MAIN` for main itself (in a shell"
                " script, `tool/change_base.py --ref` or `--main`)."
                for hit in found
            ),
        )

    def test_each_way_of_writing_it_is_seen(self):
        with tempfile.TemporaryDirectory() as folder:
            sample = Path(folder) / "sample.py"
            sample.write_text(
                'a = "origin/main"\nb = f"HEAD..origin/main"\ngit("fetch", "origin", "main")\n'
                'c = "the ref to compare against (origin/main)"\nd = MAIN\n'
                'e = "origin/" + "main"\nf = "HEAD..main"\n'
            )
            script = Path(folder) / "sample.sh"
            script.write_text(
                'git fetch -q origin main\nn=$(git rev-list --count "HEAD..origin/main")\n'
                "# behind origin/main\n"
                'echo "it is behind origin/main, so say so"\n'
                'git diff "$(tool/change_base.py --main)"\n'
                "git merge-base refs/remotes/origin/main HEAD\n"
            )
            seen = {
                path.name: [hit.rsplit(":", 1)[1] for hit in names_main(path)]
                for path in (sample, script)
            }
            self.assertEqual(
                seen,
                {"sample.py": ["1", "2", "3", "6", "7"], "sample.sh": ["1", "2", "6"]},
            )


if __name__ == "__main__":
    unittest.main()
