# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The owner's connectors (MCP servers) are not available to the agents; the lead keeps them.

Three locks, each tested here: every repo agent lists its tools with no `mcp__` tool in them;
only a repo agent may be spawned (a built-in, user, plugin or forked agent gets the lead's
connectors); a subagent's `mcp__` call is refused, the lead's is not.

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import json
import os
import re
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

GUARDRAILS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(GUARDRAILS))

import runner  # noqa: E402
from agent_defs import frontmatter, tool_list  # noqa: E402
from rules import repo_agents_only  # noqa: E402

from test_guardrails import IsolatedEnv, pre, workflow  # noqa: E402

AGENTS = GUARDRAILS.parent / "agents"
BUILT_INS = (
    "general-purpose",
    "claude",
    "Explore",
    "Plan",
    "claude-code-guide",
    "statusline-setup",
    "web-fetch",
)
RULES = {
    "rules": {
        n: {"mode": "enforce"} for n in ("repo_agents_only", "subagent_connectors")
    }
}


def agent_problems(agents_dir: Path) -> list[str]:
    """Why a definition would hand its agent a connector, as file:line with the fix."""
    problems = []
    for path in sorted(agents_dir.glob("*.md")):
        text = path.read_text()
        where = f".claude/agents/{path.name}"
        tools = re.search(r"^tools:.*$", text, re.M)
        if not tools:
            problems.append(
                f"{where}:1: no tools: line, so it gets every tool, connectors too. Fix: list its tools"
            )
            continue
        line = text[: tools.start()].count("\n") + 1
        for tool in tool_list(frontmatter(text)):
            if tool.startswith("mcp__") or tool == "*":
                problems.append(
                    f"{where}:{line}: lists {tool}, a connector. Fix: take it out"
                )
    return problems


class EveryRepoAgentListsItsToolsWithNoConnector(unittest.TestCase):
    def test_the_repo_agents(self):
        self.assertTrue(list(AGENTS.glob("*.md")))
        self.assertEqual(agent_problems(AGENTS), [])

    def test_each_repo_agent_may_be_spawned(self):
        names = {
            frontmatter(p.read_text()).get("name", p.stem) for p in AGENTS.glob("*.md")
        }
        with mock.patch.dict(
            os.environ, {"CLAUDE_PROJECT_DIR": str(GUARDRAILS.parents[1])}
        ):
            self.assertEqual(set(repo_agents_only.usable({})), names)

    def test_a_connector_or_a_missing_list_fails_with_the_fix(self):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            (d / "gains.md").write_text(
                "---\nname: gains\ntools: Read, mcp__Neon__run_sql\n---\n"
            )
            (d / "lost.md").write_text("---\nname: lost\nmodel: opus\n---\n")
            (d / "fine.md").write_text("---\nname: fine\ntools: Read, Bash\n---\n")
            self.assertEqual(
                agent_problems(d),
                [
                    ".claude/agents/gains.md:3: lists mcp__Neon__run_sql, a connector. Fix: take it out",
                    ".claude/agents/lost.md:1: no tools: line, so it gets every tool, connectors too. Fix: list its tools",
                ],
            )


class OnlyRepoAgentsMayBeSpawned(IsolatedEnv):
    def setUp(self):
        super().setUp()
        self.define_agent(
            "worker",
            description="Small exact jobs. Not for building.",
            tools="Read, Bash",
        )

    def test_a_repo_agent_goes(self):
        self.assertSilent(
            pre("Agent", {"prompt": "x", "subagent_type": "worker"}), RULES
        )
        self.assertSilent(
            pre("Task", {"prompt": "x", "subagent_type": "worker"}), RULES
        )

    def test_built_ins_an_omitted_type_and_a_fork_are_refused_naming_the_repo_agents(
        self,
    ):
        for t in (*BUILT_INS, None, "fork"):
            reason = self.assertDenied(
                pre("Agent", {"prompt": "x", "subagent_type": t}),
                "not one of this repo's agents",
                "connectors",
                "- worker: Small exact jobs",
                config=RULES,
            )
            self.assertIn("running-the-work.md", reason)

    def test_a_definition_without_a_tool_list_or_with_a_connector_is_refused(self):
        self.define_agent("open", tools="")
        self.define_agent("wired", tools="Read, mcp__github__get_me")
        for t in ("open", "wired"):
            self.assertDenied(
                pre("Agent", {"prompt": "x", "subagent_type": t}),
                "not one of",
                config=RULES,
            )

    def test_a_user_level_agent_is_not_a_repo_agent(self):
        self.define_agent("mine", where="home", tools="Read")
        self.assertDenied(
            pre("Agent", {"prompt": "x", "subagent_type": "mine"}),
            "'mine'",
            config=RULES,
        )

    def test_workflow_agent_calls_name_a_repo_agent(self):
        self.assertSilent(workflow("await agent('a', {agentType: 'worker'})"), RULES)
        reason = self.assertDenied(
            workflow("""
            await agent('a', {agentType: 'worker'})
            await agent('b', {model: 'opus'})
            await agent(build(agent('c', {agentType: 'worker'})), {agentType: 'Explore'})
        """),
            "line 3",
            "line 4",
            "- worker",
            config=RULES,
        )
        self.assertNotIn("line 2", reason)
        self.assertEqual(reason.count("- worker"), 1)


class ASubagentMayNotCallAConnector(IsolatedEnv):
    def test_a_subagent_call_is_refused_and_the_lead_call_goes(self):
        self.assertDenied(
            pre("mcp__Neon__run_sql", {}, agent_id="a1", agent_type="worker"),
            "mcp__Neon__run_sql: worker is a subagent",
            config=RULES,
        )
        self.assertSilent(pre("mcp__github__create_pull_request", {}), RULES)
        self.assertSilent(
            pre("mcp__Vercel__request_rollback", {}, agent_type="worker"), RULES
        )

    def test_other_tools_of_a_subagent_are_left_alone(self):
        self.assertSilent(pre("Bash", {"command": "ls"}, agent_id="a1"), RULES)

    def test_settings_route_every_connector_to_the_runner(self):
        settings = json.loads((GUARDRAILS.parent / "settings.json").read_text())
        routed = [
            g["matcher"]
            for g in settings["hooks"]["PreToolUse"]
            if any("guardrails/runner.py" in h["command"] for h in g["hooks"])
        ]
        for tool in ("mcp__Neon__run_sql", "mcp__claude_ai_Gmail__send_message"):
            self.assertTrue(any(re.search(m, tool) for m in routed), tool)
        self.assertFalse(
            any(re.search(m, "ListMcpResources") for m in routed if "mcp" in m)
        )

    def run_runner(self, hook, **env):
        full = {
            **os.environ,
            "GUARDRAILS_OFF": "",
            "GUARDRAILS_LOG": str(runner.LOG_PATH),
            **env,
        }
        return subprocess.run(
            [sys.executable, str(GUARDRAILS / "runner.py")],
            input=json.dumps(hook),
            capture_output=True,
            text=True,
            env=full,
        )

    def test_end_to_end_with_the_real_config(self):
        lead = self.run_runner(pre("mcp__github__get_me", {}))
        self.assertEqual((lead.returncode, lead.stdout), (0, ""), lead.stderr)
        sub = self.run_runner(
            pre("mcp__github__get_me", {}, agent_id="a1", agent_type="worker")
        )
        self.assertEqual(
            json.loads(sub.stdout)["hookSpecificOutput"]["permissionDecision"], "deny"
        )

    def test_a_crashed_runner_still_lets_the_lead_use_its_connectors(self):
        broken = {
            "GUARDRAILS_LOG": str(runner.LOG_PATH),
            "PYTHONPATH": str(self.project),
        }
        (self.project / "tomllib.py").write_text(
            "raise ImportError('broken on purpose')\n"
        )
        lead = self.run_runner(pre("mcp__github__get_me", {}), **broken)
        self.assertEqual(lead.returncode, 0, lead.stderr)
        self.assertIn("goes through", lead.stderr)
        sub = self.run_runner(pre("mcp__github__get_me", {}, agent_id="a1"), **broken)
        self.assertEqual(sub.returncode, 2)


class TheRealConfigEnforcesBoth(unittest.TestCase):
    def test_both_rules_enforce(self):
        rules = runner.load_config()["rules"]
        for name in ("repo_agents_only", "subagent_connectors"):
            self.assertEqual(rules[name]["mode"], "enforce", name)


if __name__ == "__main__":
    unittest.main()
