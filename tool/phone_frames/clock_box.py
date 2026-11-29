"""Where a screen's stage clock reads, from the app's own semantics label.

The map pass keeps the box on each screen at rest (moments.Run.rest); a still's
comparison leaves it out (beside.py), since the second it is caught at is the camera's.
"""

# A stage clock's reading as the app labels it (ClockBanner.format: "57 s", "2:57").
CLOCK = r"^\d+\s*s$|^\d+:\d\d$"
# The box of the deepest semantics node whose whole text is `re` (a plain label is
# drawn in a child span on the web, so its node's own text is read, not aria-label).
_FIND_WHOLE = r"""([re]) => {
  const host = document.querySelector('flt-semantics-host');
  if (!host) return null;
  const rx = new RegExp(re);
  let found = null;
  for (const e of host.querySelectorAll('flt-semantics')) {
    const label = (e.getAttribute('aria-label') || e.innerText || '').trim();
    const r = e.getBoundingClientRect();
    if (rx.test(label) && r.width >= 2 && r.height >= 2)
      found = {x: r.x, y: r.y, w: r.width, h: r.height};
  }
  return found;
}"""


async def clock_box(page):
    """The clock's box on `page` in CSS px, or None when the screen has no clock."""
    box = await page.evaluate(_FIND_WHOLE, [CLOCK])
    return box and {k: round(box[k], 1) for k in ("x", "y", "w", "h")}
