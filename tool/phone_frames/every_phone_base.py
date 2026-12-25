"""A phone in WebKitGTK (or Chromium, EVE=chromium) for the every_phone_* evenings.

To run one: copy run.sh, let its last line name the evening instead of phone_frames.py, give
--shots <folder> --sizes 360x640x100 (width, height, text in percent), and set DRV and
PHONE_FRAMES_PORT to free ports. WebKitGTK also needs xvfb-run and WebKitWebDriver.
"""

import argparse
import asyncio
import base64
import json
import os
import re
import subprocess
import time
import urllib.error
import urllib.request

import phone_frames as pf

a = argparse.ArgumentParser()
for f in ("--build", "--thread", "--api", "--app", "--chrome", "--shots", "--sizes"):
    a.add_argument(f, default="")
A = a.parse_args()
api = A.api.rstrip("/") + "/api"
PORT = int(os.environ.get("DRV", "4480"))
NAME = "Rosalind Fairweather"
CH = os.environ.get("EVE") == "chromium"
drv = (
    None
    if CH
    else subprocess.Popen(
        ["WebKitWebDriver", f"--port={PORT}"], stderr=subprocess.DEVNULL
    )
)
time.sleep(1)


def raw(m, p, b=None):
    r = urllib.request.Request(
        f"http://127.0.0.1:{PORT}{p}",
        method=m,
        data=None if b is None else json.dumps(b).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        return json.load(urllib.request.urlopen(r, timeout=90))["value"]
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{p} {e.read()[:300]}") from e


class Phone:
    async def start(self, w, h, text, tag):
        self.w, self.h, self.text, self.tag, self.n = w, h, text, tag, 0
        s = raw(
            "POST",
            "/session",
            {
                "capabilities": {
                    "alwaysMatch": {
                        "webkitgtk:browserOptions": {
                            "binary": "/usr/lib/x86_64-linux-gnu/webkit2gtk-4.1/MiniBrowser",
                            "args": ["--automation"],
                        }
                    }
                }
            },
        )
        self.s = "/session/" + s["sessionId"]
        self.c("POST", "/window/rect", {"width": max(w + 40, 460), "height": h + 90})
        return self

    def c(self, m, p, b=None):
        return raw(m, self.s + p, b)

    async def js(self, code, *args):
        return self.c("POST", "/execute/sync", {"script": code, "args": list(args)})

    async def open(self, path):
        self.c("POST", "/url", {"url": A.app + "/manifest.json"})
        await self.js(
            """document.documentElement.innerHTML='<body style="margin:0;background:#888"></body>';
          const f=document.createElement('iframe');f.id='f';f.style.cssText=`border:0;display:block;width:${arguments[0]}px;height:${arguments[1]}px`;f.src=arguments[2];document.body.append(f)""",
            self.w,
            self.h,
            path,
        )
        await asyncio.sleep(1)
        self.c("POST", "/frame", {"id": 0})
        if self.text:
            await self.js(
                "document.documentElement.style.fontSize=arguments[0]+'%'", self.text
            )

    async def shot(self, name):
        self.n += 1
        p = f"{A.shots}/{self.tag}-{self.n:02d}-{name}.png"
        self.c("POST", "/frame", {"id": None})
        png = base64.b64decode(self.c("GET", "/screenshot"))
        self.c("POST", "/frame", {"id": 0})
        open(p, "wb").write(png)
        print("shot", p, flush=True)

    async def semantics(self):
        await self.js(
            "const p=document.querySelector('flt-semantics-placeholder');if(p)p.click()"
        )

    async def nodes(self):
        return await self.js("""return [...document.querySelectorAll('flt-semantics,input')].map(e=>{const r=e.getBoundingClientRect();
        const t=(e.getAttribute('aria-label')||[...e.childNodes].filter(n=>n.nodeType==3||n.tagName=='SPAN').map(n=>n.textContent).join(' ')||'').trim();
        return {t,role:e.getAttribute('role')||'',x:r.x,y:r.y,w:r.width,h:r.height}}).filter(n=>n.t&&n.w>1&&n.h>1)""")

    async def find(self, rx, most=25):
        end = time.time() + most
        while time.time() < end:
            hit = [n for n in await self.nodes() if re.search(rx, n["t"])]
            if hit:
                return min(hit, key=lambda n: n["w"] * n["h"])
            await asyncio.sleep(0.3)
        await self.shot("LOST")
        raise LookupError(f"{rx} not in {[n['t'] for n in await self.nodes()]}")

    async def tap(self, rx, hold=80, name=None, most=25):
        b = await self.find(rx, most)
        x, y = int(b["x"] + b["w"] / 2), int(b["y"] + b["h"] / 2)

        def ptr(acts):
            return self.c(
                "POST",
                "/actions",
                {
                    "actions": [
                        {
                            "type": "pointer",
                            "id": "m",
                            "parameters": {"pointerType": "mouse"},
                            "actions": acts,
                        }
                    ]
                },
            )

        ptr(
            [
                {"type": "pointerMove", "x": x, "y": y, "duration": 0},
                {"type": "pointerDown", "button": 0},
                {"type": "pause", "duration": hold},
            ]
        )
        if name:
            await self.shot(name)
            self.held = [n["t"] for n in await self.nodes()]
        ptr([{"type": "pointerUp", "button": 0}])

    async def type(self, text):
        self.c(
            "POST",
            "/actions",
            {
                "actions": [
                    {
                        "type": "key",
                        "id": "k",
                        "actions": [
                            d
                            for ch in text
                            for d in (
                                {"type": "keyDown", "value": ch},
                                {"type": "keyUp", "value": ch},
                            )
                        ],
                    }
                ]
            },
        )

    async def close(self):
        self.c("DELETE", "")


class Chrome(Phone):
    """The same phone in Chromium, by touch."""

    async def start(self, w, h, text, tag):
        from playwright.async_api import async_playwright

        self.w, self.h, self.text, self.tag, self.n = w, h, text, tag, 0
        self.pw = await async_playwright().start()
        self.b = await self.pw.chromium.launch(
            executable_path=A.chrome or None,
            args=[
                "--no-sandbox",
                "--enable-unsafe-swiftshader",
                "--ignore-gpu-blocklist",
            ],
        )
        c = await self.b.new_context(
            viewport={"width": w, "height": h},
            is_mobile=True,
            has_touch=True,
            user_agent=pf.UA,
            service_workers="block",
        )
        self.p = await c.new_page()
        self.cdp = await c.new_cdp_session(self.p)
        self.p.on("pageerror", lambda e: print("PAGE ERROR", str(e)[:300]))
        off = int(os.environ.get("EVE_OFF", "0")) * 60000
        if off:
            await self.p.add_init_script(
                "(()=>{const D=Date,o=__OFF__;class N extends D{constructor(...a){a.length?super(...a):super(D.now()+o)}static now(){return D.now()+o}};window.Date=N})()".replace(
                    "__OFF__", str(off)
                )
            )
        if text != 100:
            await self.p.add_init_script(
                "(()=>{const s=()=>document.documentElement&&(document.documentElement.style.fontSize='__TEXT__%');s();document.addEventListener('readystatechange',s)})()".replace(
                    "__TEXT__", str(text)
                )
            )
        return self

    async def open(self, path):
        await self.p.goto(A.app + path)

    async def js(self, code, *a):
        return await self.p.evaluate(
            "(a)=>(function(){" + code + "}).apply(null,a)", list(a)
        )

    async def shot(self, name):
        self.n += 1
        p = f"{A.shots}/{self.tag}-{self.n:02d}-{name}.png"
        await self.p.screenshot(path=p)
        print("shot", p, flush=True)

    async def tap(self, rx, hold=80, name=None, most=25):
        b = await self.find(rx, most)
        x, y = b["x"] + b["w"] / 2, b["y"] + b["h"] / 2
        await self.cdp.send(
            "Input.dispatchTouchEvent",
            {"type": "touchStart", "touchPoints": [{"x": x, "y": y}]},
        )
        await asyncio.sleep(hold / 1000)
        if name:
            await self.shot(name)
            self.held = [n["t"] for n in await self.nodes()]
        await self.cdp.send(
            "Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": []}
        )

    async def semantics(self):
        await self.p.touchscreen.tap(self.w / 2, self.h / 2)

    async def type(self, text):
        await self.p.keyboard.type(text, delay=30)

    async def close(self):
        await self.b.close()
