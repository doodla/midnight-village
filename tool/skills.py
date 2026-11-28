"""Our skills under .claude/skills/: every skill there is ours.

There is no list: a skill is measured (tool/context_budget.py) and link-checked
(tool/check_instruction_links.py) from its first commit, and every Markdown file in its
folder with it (a reviewer prompt beside it).
"""

import re

SKILLS = ".claude/skills/"


def front_matter(text: str) -> dict[str, str]:
    """The top-level `key: value` lines between the opening `---` lines."""
    m = re.match(r"---\s*\n(.*?)\n---", text, re.S)
    found = {}
    for line in m[1].splitlines() if m else []:
        key, sep, value = line.partition(":")
        if sep and key and not key[0].isspace():
            found[key.strip()] = value.strip()
    return found


def invocable(skill_md: str) -> bool:
    """An agent can load it: not hidden from the model (`disable-model-invocation`)."""
    return front_matter(skill_md).get("disable-model-invocation", "") != "true"


def ours(paths: list[str]) -> list[str]:
    """The Markdown files of `paths` that sit in a skill's folder."""
    return [p for p in paths if p.startswith(SKILLS) and p.endswith(".md")]
