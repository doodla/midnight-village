"""A spawn may not run on a model dearer than its definition names (haiku < sonnet < opus < fable).

Run with: uv run --no-project python .claude/guardrails/tests/test_model_ceiling.py
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_guardrails import IsolatedEnv, pre, workflow

ALL = {
    "rules": {
        "subagent_model_effort": {
            "mode": "enforce",
            "on_error": "closed",
            "allowed_models": ["haiku", "sonnet", "opus", "fable"],
        }
    }
}


class AgentCallCeilingTests(IsolatedEnv):
    def spawn(self, agent_type, model):
        return pre(
            "Agent",
            {
                "prompt": "x",
                "subagent_type": agent_type,
                "model": model,
                "effort": "low",
            },
        )

    def test_dearer_model_than_definition_refused_naming_its_model(self):
        self.define_agent("worker", model="sonnet", effort="low")
        reason = self.assertDenied(
            self.spawn("worker", "opus"), "'worker'", "sonnet", config=ALL
        )
        self.assertIn("dearer", reason)

    def test_every_dearer_step_refused(self):
        order = ["haiku", "sonnet", "opus", "fable"]
        for i, named in enumerate(order):
            self.define_agent("a", model=named, effort="low")
            for asked in order[i + 1 :]:
                self.assertDenied(
                    self.spawn("a", asked), f"names {named!r}", config=ALL
                )
            for asked in order[: i + 1]:
                self.assertSilent(self.spawn("a", asked), config=ALL)

    def test_full_model_ids_compared_by_family(self):
        self.define_agent("worker", model="claude-sonnet-5-5", effort="low")
        self.assertDenied(self.spawn("worker", "claude-opus-5-5"), "dearer", config=ALL)
        self.assertSilent(self.spawn("worker", "haiku"), config=ALL)

    def test_definition_without_model_not_restricted(self):
        self.define_agent("free", effort="low")
        self.assertSilent(self.spawn("free", "fable"), config=ALL)

    def test_definition_model_inherit_not_restricted(self):
        self.define_agent("free", model="inherit", effort="low")
        self.assertSilent(self.spawn("free", "opus"), config=ALL)

    def test_no_model_in_call_uses_definition(self):
        self.define_agent("worker", model="sonnet", effort="low")
        self.assertSilent(
            pre("Agent", {"prompt": "x", "subagent_type": "worker"}), config=ALL
        )

    def test_task_tool_name_held_too(self):
        self.define_agent("worker", model="haiku", effort="low")
        self.assertDenied(
            pre("Task", {"prompt": "x", "subagent_type": "worker", "model": "sonnet"}),
            "dearer",
            config=ALL,
        )


class WorkflowCeilingTests(IsolatedEnv):
    def test_inline_model_dearer_than_agent_type_refused(self):
        self.define_agent("scout", model="haiku", effort="low")
        self.assertDenied(
            workflow("await agent('a', {agentType: 'scout', model: 'opus'})"),
            "line 1",
            "'scout'",
            "'haiku'",
            config=ALL,
        )

    def test_inline_model_same_or_cheaper_passes(self):
        self.define_agent("rev", model="opus", effort="high")
        self.assertSilent(
            workflow("await agent('a', {agentType: 'rev', model: 'sonnet'})"),
            config=ALL,
        )
        self.assertSilent(
            workflow("await agent('a', {agentType: 'rev', model: 'opus'})"), config=ALL
        )


if __name__ == "__main__":
    unittest.main()
