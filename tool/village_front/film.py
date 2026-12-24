#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = ["playwright==1.65.3", "websockets==15.0.1", "pillow==12.3.0"]
# ///
"""One scan filmed: the friend's phone beside the host's, both the real app, on one clock.

    film.py <folder> [--way dream|today] [--seconds 7]

(up.sh --net table is running.) Writes scan.mp4 (no sound), poster.jpg and the friend's own
frames round the handover, each named by its milliseconds. What lies between the first seconds
(`--first`) and the second before the handover is left out; the clock shows the jump. The friend's processor is slowed 4
times, the host's is not. The clock over the friend's phone starts at the opening of the link.
"""

import argparse
import asyncio
import base64
import glob
import io
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from playwright.async_api import async_playwright

import bench

FPS, WIDE, TALL, GAP, HEAD = 30, 390, 868, 24, 56
FONT = (
    Path(__file__).resolve().parents[2]
    / "frontend/assets/fonts/figtree/Figtree-Bold.ttf"
)


async def phone(browser, slowed):
    context = await browser.new_context(
        viewport={"width": 411, "height": 915},
        device_scale_factor=2,
        is_mobile=True,
        has_touch=True,
        user_agent=bench.UA,
    )
    page = await context.new_page()
    await page.add_init_script(bench.PROBE)
    cdp = await context.new_cdp_session(page)
    if slowed:
        await cdp.send("Emulation.setCPUThrottlingRate", {"rate": 4})
    return page, cdp


async def record(cdp):
    frames, acks = [], set()

    def got(f):
        frames.append((f["metadata"]["timestamp"] * 1000, base64.b64decode(f["data"])))
        ack = asyncio.ensure_future(
            cdp.send("Page.screencastFrameAck", {"sessionId": f["sessionId"]})
        )
        acks.add(ack)
        ack.add_done_callback(acks.discard)

    cdp.on("Page.screencastFrame", got)
    await cdp.send("Page.startScreencast", {"format": "jpeg", "quality": 92})
    return frames


def at(frames, when):
    past = [data for t, data in frames if t <= when]
    return past[-1] if past else frames[0][1]


def pictured(data):
    if data is None:
        return Image.new("RGB", (WIDE, TALL), "#0b0b10")
    return (
        Image.open(io.BytesIO(data)).convert("RGB").resize((WIDE, TALL), Image.LANCZOS)
    )


async def film(args):
    folder = Path(args.folder)
    folder.mkdir(parents=True, exist_ok=True)
    async with async_playwright() as p:
        chrome = sorted(glob.glob("/opt/pw-browsers/chromium-*/chrome-linux*/chrome"))[
            -1
        ]
        browser = await p.chromium.launch(
            executable_path=chrome,
            args=["--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"],
        )
        host, host_cdp = await phone(browser, False)
        async with bench.Table() as table:
            await table.sockets[0].close()
            await host.goto(f"{bench.APP}/")
            await host.evaluate(
                KEEP,
                [
                    table.host["access"],
                    table.host["refresh"],
                    str(table.host["user"]["id"]),
                    "Ada",
                ],
            )
            await host.goto(f"{bench.APP}/")
            await bench.place(host, "table")
            await host.wait_for_timeout(2500)
            hosts = await record(host_cdp)
            friend, cdp = await phone(browser, True)
            friends = await record(cdp)
            query = "?today" if args.way == "today" else ""
            await friend.goto(
                f"{bench.APP}/join/{table.code}{query}", wait_until="commit"
            )
            if args.way == "today":
                await friend.wait_for_timeout(9000)
                await friend.touchscreen.tap(*bench.FIELD)
                await friend.wait_for_timeout(300)
                await friend.keyboard.type("Dora", delay=900)
                await friend.keyboard.press("Enter")
            else:
                await friend.wait_for_function("mvFront.fade", timeout=60000)
            await friend.wait_for_timeout(args.seconds * 500)
            zero = await friend.evaluate("performance.timeOrigin")
            fade = await friend.evaluate("window.mvFront ? mvFront.fade : 0") or 0
            print(
                "handover at",
                round(fade),
                "ms; front:",
                await friend.evaluate("window.mvFront"),
            )
        await browser.close()

    font = ImageFont.truetype(str(FONT), 22)
    size = (2 * WIDE + 3 * GAP, TALL + HEAD + GAP)
    size = (size[0] + size[0] % 2, size[1] + size[1] % 2)
    shots = folder / "frames"
    shots.mkdir(exist_ok=True)
    for old in shots.glob("*.jpg"):
        old.unlink()
    lead = 500
    jump = max(0, fade - 1000 - args.first * 1000) if fade else 0
    for i in range(int((args.seconds + lead / 1000) * FPS)):
        now = i * 1000 / FPS - lead
        if now > args.first * 1000:
            now += jump
        sheet = Image.new("RGB", size, "#24242b")
        ink = ImageDraw.Draw(sheet)
        sheet.paste(
            pictured(at(friends, zero + now) if now >= 0 else None), (GAP, HEAD)
        )
        sheet.paste(pictured(at(hosts, zero + now)), (2 * GAP + WIDE, HEAD))
        ink.text(
            (GAP, 16),
            f"The friend's phone   {max(0, now) / 1000:.1f} s",
            font=font,
            fill="#e9e2d0",
        )
        ink.text((2 * GAP + WIDE, 16), "The host's phone", font=font, fill="#e9e2d0")
        sheet.save(shots / f"{i:04d}.jpg", quality=95)
        if i == int((lead + 2000) / 1000 * FPS):
            sheet.save(folder / "poster.jpg", quality=88)
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-loglevel",
            "error",
            "-framerate",
            str(FPS),
            "-i",
            str(shots / "%04d.jpg"),
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
            "-crf",
            "23",
            "-preset",
            "slow",
            "-movflags",
            "+faststart",
            "-an",
            str(folder / "scan.mp4"),
        ],
        check=True,
    )
    near = folder / "handover"
    near.mkdir(exist_ok=True)
    for old in near.glob("*.jpg"):
        old.unlink()
    for t, data in friends:
        if fade and -900 <= t - zero - fade <= 900:
            (near / f"{round(t - zero):05d}.jpg").write_bytes(data)
    print(
        "frames of the friend's:",
        len(friends),
        " near the handover:",
        len(list(near.glob("*.jpg"))),
    )


KEEP = """async ([access, refresh, id, name]) => {
  const b64 = (b) => btoa(String.fromCharCode(...new Uint8Array(b)));
  const aes = {name: 'AES-GCM', length: 256};
  const key = await crypto.subtle.generateKey(aes, true, ['encrypt']);
  localStorage.setItem('FlutterSecureStorage', b64(await crypto.subtle.exportKey('raw', key)));
  const all = {access_token: access, refresh_token: refresh, user_id: id, display_name: name};
  for (const [k, v] of Object.entries(all)) {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const shut = await crypto.subtle.encrypt({name: 'AES-GCM', iv}, key, new TextEncoder().encode(v));
    localStorage.setItem('FlutterSecureStorage.' + k, b64(iv) + '.' + b64(shut));
  }
}"""

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder")
    parser.add_argument("--way", default="dream")
    parser.add_argument("--seconds", type=float, default=7)
    parser.add_argument("--first", type=float, default=3.5)
    asyncio.run(film(parser.parse_args()))
