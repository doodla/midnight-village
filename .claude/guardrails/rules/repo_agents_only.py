"""A subagent is one of this repo's own agents (.claude/agents/), never one with all tools.

The owner's rule: the connectors are not available to the agents. An agent with no
`tools:` list gets every tool the lead has, the owner's connectors (MCP servers) among
them (code.claude.com/docs/en/sub-agents: "Inherits every tool available to subagents if
omitted"; "Subagents inherit the built-in tools and MCP tools available in the main
conversation"). So are the built-in types (general-purpose, claude, Explore, Plan, ...), a
call with no type (general-purpose), and a fork, which is a copy of the lead with its tools.

So an Agent/Task call's `subagent_type`, and each workflow agent(...) call's `agentType`,
must name a definition in the project's .claude/agents/ whose `tools:` lists no `mcp__`
tool. The names are read from those files; nothing is listed here. The lead itself keeps
every connector (the owner's rule: the lead is not blocked).
"""

from agent_defs import repo_agents, tool_list

from rules.subagent_model_effort import agent_calls, workflow_script

EVENTS = {"PreToolUse"}
TOOLS = {"Agent", "Task", "Workflow"}
WHY = (
    "a built-in, user, plugin or forked agent, or one with no tools: list, gets every tool "
    "the lead has, the owner's connectors among them"
)


def usable(hook):
    """{name: description} of the repo agents with a tools: list and no connector in it."""
    return {
        name: fields.get("description", "")
        for name, fields in repo_agents(hook).items()
        if tool_list(fields)
        and not any(t.startswith("mcp__") for t in tool_list(fields))
    }


def refusal(where, agent_type, agents):
    said = f"{agent_type!r}" if agent_type else "no type (general-purpose)"
    if agent_type == "fork":
        said = "'fork' (a copy of this session, connectors and all)"
    menu = "\n".join(
        f"  - {n}: {d.split('. ')[0][:90]}" for n, d in sorted(agents.items())
    )
    return (
        f"{where}: {said} is not one of this repo's agents: {WHY}. Fix: set subagent_type "
        f"to one of .claude/agents/ (who does what: docs/dev/running-the-work.md):\n{menu}"
    )


def check(hook, opts):
    tool = hook.get("tool_name")
    tool_input = hook.get("tool_input") or {}
    agents = usable(hook)
    if tool in ("Agent", "Task"):
        agent_type = tool_input.get("subagent_type")
        return (
            []
            if agent_type in agents
            else [refusal(f"{tool} call", agent_type, agents)]
        )
    if tool == "Workflow":
        script = workflow_script(tool_input, hook)
        calls = agent_calls(script) if script else []
        bad = [(n, s, t) for n, s, _, _, t in calls if t not in agents]
        if not bad:
            return []
        lines = ", ".join(f"line {n} ({s})" for n, s, _ in bad)
        return [refusal(f"Workflow agentType at {lines}", bad[0][2], agents)]
    return []
