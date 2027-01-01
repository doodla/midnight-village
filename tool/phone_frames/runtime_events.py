"""Count browser events locally. Never retain exception objects or messages."""

_FIELDS = {"pageerror", "crash", "console_error"}


def watch(page):
    # Chromium forwards dedicated worker exceptions through pageerror too.
    # Console errors can include failed network requests or duplicate reports.
    # These are event counts. One failure may cause several events.
    counts = {"pageerror": 0, "crash": 0, "console_error": 0}

    def uncaught(_):
        counts["pageerror"] += 1

    def crashed(_):
        counts["crash"] += 1

    def console(message):
        if message.type == "error":
            counts["console_error"] += 1

    page.on("pageerror", uncaught)
    page.on("crash", crashed)
    page.on("console", console)
    return counts


async def close_page(run, ctx):
    """Include late worker errors through the last collection and page hide."""
    await ctx.close()
    run.rec["runtime_events"] = dict(run.P.runtime)
    if not run.measuring:
        events = [run.rec["runtime_events"]]
        if problem(events):
            raise RuntimeError("Map failed. " + describe(events))
        if events[0]["console_error"]:
            print("[phone-frames] map " + describe(events))


def expected(profile):
    """Every controlled link capture also used runtime counters."""
    return "runtime_counts" in profile or "api_link" in profile


def checked(rows, pages=None):
    """An incomplete or malformed new capture must not appear historical."""
    if not isinstance(rows, list) or not rows:
        return []
    if pages is not None and (type(pages) is not int or len(rows) != pages):
        return []
    for counts in rows:
        if (
            not isinstance(counts, dict)
            or counts.keys() != _FIELDS
            or any(type(n) is not int or n < 0 for n in counts.values())
        ):
            return []
    return rows


def problem(rows):
    if rows is not None:
        if not checked(rows):
            return "Incomplete or invalid runtime event counts."
        if any(c["pageerror"] or c["crash"] for c in rows):
            return "An uncaught exception or page crash invalidated this run."
    return None


def describe(rows):
    if rows is None:
        return "Runtime errors unobserved in this older recording."
    if not checked(rows):
        return "Runtime event coverage incomplete."
    return (
        f"Runtime events on {len(rows)} page(s) · "
        f"{sum(c['pageerror'] for c in rows)} uncaught exception events · "
        f"{sum(c['crash'] for c in rows)} crash events · "
        f"{sum(c['console_error'] for c in rows)} console errors (diagnostic only)."
    )
