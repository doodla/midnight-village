"""A change is compared with the main it was built on, not with main as it is now
(tool/change_base.py). Main moving under a running check must not be blamed on the
change being checked.

Run with: python3 -m unittest discover -s .claude/guardrails/tests
"""

import ast
import importlib.util
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
GUARD = "// Guard file: a change here needs its line in the pull request.\nconst floor = 14;\n"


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
        for name in ("GITHUB_EVENT_NAME", "PR_BODY"):
            self.addCleanup(os.environ.pop, name, None)
            os.environ.pop(name, None)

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
        os.environ["GITHUB_EVENT_NAME"] = "pull_request"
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
        for name in ("GITHUB_BASE_REF",):
            self.addCleanup(os.environ.pop, name, None)
            os.environ.pop(name, None)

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
        os.environ["GITHUB_EVENT_NAME"] = "pull_request"
        os.environ["GITHUB_BASE_REF"] = "spec/demo"
        self.assertEqual(self.tool.base_ref(self.root), "origin/spec/demo")
        self.assertEqual(self.tool.change_base(self.root), spec_tip)
        self.assertEqual(self.tool.change_base(self.root, "origin/spec/demo"), spec_tip)
        self.assertEqual(
            self.tool.change_base(self.root, self.tool.MAIN),
            self.rev(self.root, "origin/main"),
        )


MAIN_WRITTEN = re.compile(r"^\S*(origin/main|refs/heads/main)\S*$")


def names_main(path: Path) -> list[str]:
    """`file:line` of each git ref of main written out in `path`: a string that is a
    ref (`"origin/main"`, `f"HEAD..origin/main"`) or `"origin", "main"` side by side."""
    tree = ast.parse(path.read_text(), str(path))
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, str):
            if MAIN_WRITTEN.match(node.value):
                found.append(f"{path.relative_to(REPO)}:{node.lineno}")
        items = (
            node.args
            if isinstance(node, ast.Call)
            else node.elts
            if isinstance(node, (ast.List, ast.Tuple))
            else []
        )
        for a, b in zip(items, items[1:]):
            if (
                isinstance(a, ast.Constant)
                and a.value == "origin"
                and isinstance(b, ast.Constant)
                and b.value == "main"
            ):
                found.append(f"{path.relative_to(REPO)}:{a.lineno}")
    return sorted(found, key=lambda hit: int(hit.rsplit(":", 1)[1]))


class MainOnlyThroughOneName(unittest.TestCase):
    """Every tool asks tool/change_base.py what a change is built on; one that means
    main itself (a release, main's own runs) takes its `MAIN`. Written out, a ref of
    main compares a spec branch's ticket with main and nobody sees it."""

    def test_no_tool_or_hook_writes_main_out(self):
        files = [
            p
            for top in ("tool", ".claude/hooks")
            for p in (REPO / top).rglob("*.py")
            if p.name != "change_base.py"
        ]
        self.assertTrue(files)
        found = [hit for path in files for hit in names_main(path)]
        self.assertEqual(
            found,
            [],
            "\n".join(
                f"{hit}: names main directly. Fix: `from change_base import base_ref, change_base`"
                " for what this change is built on, or `MAIN` for main itself."
                for hit in found
            ),
        )

    def test_each_way_of_writing_it_is_seen(self):
        with tempfile.TemporaryDirectory(dir=REPO / "tool") as folder:
            sample = Path(folder) / "sample.py"
            sample.write_text(
                'a = "origin/main"\nb = f"HEAD..origin/main"\ngit("fetch", "origin", "main")\n'
                'c = "the ref to compare against (origin/main)"\nd = MAIN\n'
            )
            self.assertEqual(
                [hit.rsplit(":", 1)[1] for hit in names_main(sample)], ["1", "2", "3"]
            )


if __name__ == "__main__":
    unittest.main()
