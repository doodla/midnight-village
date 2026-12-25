"""A friend's way in by the table's link: the page's own name field where the build has one
(it stands before the app is there, and has no word of the app's), else the app's."""

import asyncio

import seats
from playwright.async_api import TimeoutError as Late

NAME, JOIN = "#mv-name input", "#mv-name button[type=submit]"


async def by_link(p, code):
    """`p` opens the link, says who they are and taps Join."""
    await p.page.goto(f"{p.app}/join/{code}", wait_until="commit")
    field = p.page.locator(NAME)
    try:
        await field.wait_for(state="visible", timeout=1500)
    except Late:  # an older build, or a phone the game knows
        await p.read_on()
        await p.type_name()
        await p.tap("^Join$")
        return
    await field.tap()
    await p.page.keyboard.type(p.shown, delay=15)
    held = await field.input_value()
    if held != p.shown:
        raise seats.Fault(f"{p.name}: the page's name field holds {held!r}")
    await p.page.locator(JOIN).tap()
    await field.wait_for(state="detached", timeout=60000)
    await asyncio.sleep(0.3)
    await p.read_on()
