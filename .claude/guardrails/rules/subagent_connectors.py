"""A subagent may not call a connector (an MCP tool): the last line behind the agents' tool lists.

Hooks from settings run inside subagents too, and only there does the input carry
`agent_id`: "Unique identifier for the subagent or in-process teammate the hook fires in"
(code.claude.com/docs/en/hooks, "Common input fields"; seen live: the lead's own call has
none, a general-purpose subagent's has one). So a call of an `mcp__` tool with an
`agent_id` is refused, and the lead keeps every connector (the owner's rule: the lead is not blocked).
"""

EVENTS = {"PreToolUse"}
# Tool names this rule applies to (a regular expression); settings.json routes them here.
TOOL_PATTERN = r"mcp__.*"


def check(hook, opts):
    tool = hook.get("tool_name") or ""
    if not tool.startswith("mcp__") or not hook.get("agent_id"):
        return []
    who = hook.get("agent_type") or "a subagent"
    return [
        f"{tool}: {who} is a subagent, and the owner's connectors are not for agents. Fix: do it "
        "with your own tools, or hand back what you need and the lead makes this call."
    ]
