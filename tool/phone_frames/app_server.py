"""The app's side of `just phone-frames` (run.sh): which build it makes, the headers it
serves, and the file server.

    app_server.py plan <frontend> <rules.json>   the build's flutter flags, then what the
                                                 build is; each path's headers to rules.json
    app_server.py serve <web> <port> <rules.json>  a missing path is index.html; each
                                                 response carries its path's headers
    app_server.py check "<headers>"              exit 2 with the reason unless valid
    app_server.py link <try_it_build.sh> <name>  the link's flutter flags, then its headers

The build (`plan`) is the default as the deploy makes it, from the measured checkout's
own files, never a copy: the flags of the one `flutter build web` line of
frontend/tool/vercel_build.sh (less --release and the defines, which run.sh gives), and
each path's headers as frontend/vercel.json's `headers` give it.
PHONE_FRAMES_FLAGS / PHONE_FRAMES_HEADERS, when set, replace the flags / the headers
(those then on every response); set empty, there are none: PHONE_FRAMES_FLAGS=
PHONE_FRAMES_HEADERS= is the JavaScript build with CanvasKit, not isolated.
A line or a path pattern it cannot read cleanly stops the run with the reason.

Headers are "Name: value; Name: value", as frontend/tool/try_it_build.sh writes a link's:
a name is an HTTP token, a value is not empty and holds no line break and no `;` (it
separates headers, so a header whose value needs one, CSP or HSTS, cannot be sent).
"""

import http.server
import json
import os
import re
import shlex
import sys

TOKEN = re.compile(r"[!#$%&'*+.^_`|~0-9A-Za-z-]+")
LINK = re.compile(r'^\s*"([^"|]*)\|([^"|]*)\|([^"|]*)"\s*$')
BUILD = re.compile(r"^\s*flutter build web(\s.*)?$")
DEFINES = "${defines[@]}"
EVERY = "/(.*)"


def headers(said):
    """[(name, value)] from "Name: value; Name: value"; ValueError says what is wrong."""
    out = []
    for part in said.split(";"):
        if not part.strip():
            continue
        if "\r" in part or "\n" in part:
            raise ValueError(f"{part!r} holds a line break")
        name, colon, value = part.partition(":")
        name, value = name.strip(), value.strip()
        if not colon:
            raise ValueError(f"{part.strip()!r} has no ':'")
        if not TOKEN.fullmatch(name):
            raise ValueError(f"{part.strip()!r} has no header name before its ':'")
        if not value:
            raise ValueError(f"{part.strip()!r} has no value")
        out.append((name, value))
    return out


def link(script, name):
    """(flags, headers) of the link `name` in try_it_build.sh's `links=(...)`."""
    with open(script) as f:
        for line in f:
            m = LINK.match(line)
            if m and m[1].strip() == name:
                return m[2].strip(), m[3].strip()
    raise ValueError(f"{script} has no link named {name!r}")


def deployed_flags(script):
    """The flags of vercel_build.sh's one `flutter build web` line, less --release and
    its defines: ValueError unless there is exactly one and every word is plain."""
    with open(script) as f:
        lines = [line.rstrip("\n") for line in f if BUILD.match(line)]
    if len(lines) != 1:
        raise ValueError(
            f"{script}: {len(lines) or 'no'} line{'s' if len(lines) != 1 else ''}"
            " starting `flutter build web`, not one; Fix: tool/phone_frames/app_server.py"
        )
    if lines[0].rstrip().endswith("\\"):
        raise ValueError(
            f"{script}: its `flutter build web` line continues on the next"
        )
    words = shlex.split(lines[0])[3:]
    odd = [w for w in words if w != DEFINES and re.search(r"[$`\\]", w)]
    if odd:
        raise ValueError(
            f"{script}: `flutter build web` takes {' '.join(odd)}, which only the deploy"
            " knows; Fix: tool/phone_frames/app_server.py"
        )
    return " ".join(w for w in words if w not in ("--release", DEFINES))


def _pattern(source):
    """vercel.json's `source` (path-to-regexp: text, `(regex)`, `{group}`, `?` after
    either) as a regex of the whole path; ValueError for any other syntax."""
    out, i = [], 0
    while i < len(source):
        c = source[i]
        if c == "(":
            j, depth = i, 0
            while j < len(source):
                if source[j] == "\\":
                    j += 1
                elif source[j] == "(":
                    depth += 1
                elif source[j] == ")":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            if j >= len(source):
                raise ValueError(f"vercel.json source {source!r}: a '(' is not closed")
            out.append(source[i : j + 1])
            i = j + 1
        elif c in "{}":
            out.append("(?:" if c == "{" else ")")
            i += 1
        elif c == "?" and source[i - 1 : i] in (")", "}"):
            out.append("?")
            i += 1
        elif c in ":*+?":
            raise ValueError(
                f"vercel.json source {source!r}: {c!r} is path syntax this bench does not"
                " read; Fix: tool/phone_frames/app_server.py"
            )
        else:
            out.append(re.escape(c))
            i += 1
    try:
        return re.compile("^" + "".join(out) + "/?$")
    except re.error as e:
        raise ValueError(f"vercel.json source {source!r}: {e}") from e


def vercel_rules(config):
    """[(regex, [(name, value)])] of vercel.json's `headers`, in its order."""
    return [
        (_pattern(rule["source"]), [(h["key"], h["value"]) for h in rule["headers"]])
        for rule in config.get("headers", [])
    ]


def deployed_headers(path):
    with open(path) as f:
        return vercel_rules(json.load(f))


def headers_for(rules, path):
    """The headers of a path: every rule that matches, a later one's value winning."""
    out = {}
    for pattern, said in rules:
        if pattern.match(path):
            for name, value in said:
                out.pop(name.lower(), None)
                out[name.lower()] = (name, value)
    return list(out.values())


def plan(front, env):
    """(flags, rules, what the build is) for the build run.sh makes (module doc)."""
    what = []
    if "PHONE_FRAMES_FLAGS" in env:
        flags = env["PHONE_FRAMES_FLAGS"]
        what.append(
            f"flags from PHONE_FRAMES_FLAGS{'' if flags.strip() else ' (none)'}"
        )
    else:
        flags = deployed_flags(os.path.join(front, "tool", "vercel_build.sh"))
        what.append("flags as deployed (tool/vercel_build.sh)")
    if "PHONE_FRAMES_HEADERS" in env:
        said = env["PHONE_FRAMES_HEADERS"]
        rules = [(_pattern(EVERY), headers(said))]
        what.append(
            f"headers from PHONE_FRAMES_HEADERS{'' if said.strip() else ' (none)'}"
        )
    else:
        rules = deployed_headers(os.path.join(front, "vercel.json"))
        what.append("headers as deployed (vercel.json)")
    flags = " ".join(flags.split())
    said = f"flutter build web {flags + ' ' if flags else ''}--release"
    return flags, rules, f"{'; '.join(what)}: {said}"


def save_rules(rules, path):
    with open(path, "w") as f:
        json.dump([[p.pattern, said] for p, said in rules], f)


def load_rules(path):
    with open(path) as f:
        return [(re.compile(p), [tuple(h) for h in said]) for p, said in json.load(f)]


def server(web, port, rules):
    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **k):
            super().__init__(*a, directory=web, **k)

        def send_head(self):
            self.asked = self.path.split("?", 1)[0].split("#", 1)[0]
            if not os.path.exists(self.translate_path(self.path)):
                self.path = "/index.html"
            return super().send_head()

        def end_headers(self):
            for name, value in headers_for(rules, getattr(self, "asked", self.path)):
                self.send_header(name, value)
            super().end_headers()

        def log_message(self, *args, **kwargs):
            pass

    return http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)


def main(argv, env=os.environ):
    try:
        if argv[0] == "check":
            headers(argv[1])
        elif argv[0] == "link":
            print("\n".join(link(argv[1], argv[2])))
        elif argv[0] == "plan":
            flags, rules, what = plan(argv[1], env)
            save_rules(rules, argv[2])
            print(f"{flags}\n{what}")
        elif argv[0] == "serve":
            server(argv[1], int(argv[2]), load_rules(argv[3])).serve_forever()
        else:
            raise ValueError(f"no such command {argv[0]!r}")
    except (ValueError, OSError) as e:
        if argv[0] in ("check",):
            print(
                f'[phone-frames] PHONE_FRAMES_HEADERS is "Name: value; Name: value": {e}'
            )
        else:
            print(f"[phone-frames] the build to measure: {e}")
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
