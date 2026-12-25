// How much of the page's thread the drawing takes: one laid-out folder (build.sh), played untouched
// with the live app's two isolation headers (a worker draws) and without them (the page's own thread
// draws, as on the private page).
// usage, from frontend/: ../tool/heavy.py --alone -- node tool/phone_truth/paths.cjs <folder> <out.json>
//
// THE RULE, written before the first run:
// - A top-level page both times, in Chromium at a phone's size, the page's thread slowed 4 times.
//   Three runs a side, in turns: own thread, worker, own thread, worker, ...
// - Three measures. (1) Share: 'whole' of meter.js, of 100 frames on time. (2) Longest wait: the
//   worst gap of each change. (3) Page-thread work of each change: the time the page's main thread
//   ran tasks (Chromium's own trace, the main thread's RunTask), from the change's step to the next step,
//   and that time per picture shown, since a side that shows fewer pictures also works less.
// - A measure differs only if all three runs of one side lie beyond all three of the other.
//   Otherwise the answer is "no difference shown", whatever the middle values say.
// - A run counts only if it played to the end without an error, on the path it was meant to take
//   (crossOriginIsolated and a started worker, or neither), with a sound rate. One that does not is
//   told and played again, at most three times in all.
// - The machine has no graphics chip: drawing is done by its processor. So this shows how much of
//   the page's thread the drawing takes, not how fast a phone is, and no number here is a phone's.
// - Whether the slowing reaches the worker is measured in each run (one sum, on the page and in a
//   worker). If it does not, (1) and (2) favour the worker side, and only (3) is a fair comparison.
'use strict';
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const RUNS = 3;
const TRIES = 3;
const SLOWED = 4;
const PHONE = { viewport: { width: 412, height: 915 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true };
const SIDE = { true: 'worker', false: 'own thread' };
const CHANGES = ['deal', 'night', 'talk', 'vote', 'end'];
const MOMENT = { deal: 'deal', night: 'card-night', talk: 'night-talk', vote: 'talk-vote', end: 'vote-end' };
const ISOLATED = { 'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'require-corp' };
const KINDS = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm',
  '.json': 'application/json', '.webp': 'image/webp', '.png': 'image/png',
};

const median = (values) => [...values].sort((a, b) => a - b)[values.length >> 1];

function serve(folder, headers) {
  const server = http.createServer((request, response) => {
    const file = path.join(folder, decodeURIComponent(request.url.split('?')[0]).replace(/\/$/, '/index.html'));
    if (!file.startsWith(folder) || !fs.existsSync(file)) return response.writeHead(404).end();
    response.writeHead(200, { 'content-type': KINDS[path.extname(file)] ?? 'application/octet-stream', ...headers });
    return fs.createReadStream(file).pipe(response);
  });
  return new Promise((ready) => server.listen(0, '127.0.0.1', () => ready(server)));
}

const SUM = `(() => { const t = performance.now(); let x = 0; for (let i = 0; i < 2e7; i++) x = (x + i * 7) % 1000003;
  return performance.now() - t + (x < 0 ? 1 : 0); })()`;

/** How many times longer the page's thread takes than a worker for the same sum. */
const slowing = (page) => page.evaluate(async (code) => {
  const url = URL.createObjectURL(new Blob([`postMessage(${code})`]));
  const inWorker = await new Promise((done) => { new Worker(url).onmessage = (event) => done(event.data); });
  return (0, eval)(code) / inWorker;
}, SUM);

/** Busy ms of the page's main thread between two steps, from Chromium's trace. */
function busyBetween({ traceEvents }) {
  const at = {};
  for (const event of traceEvents) if (event.name?.startsWith('step:')) at[event.name.slice(5)] = event;
  const { pid, tid } = at.deal;
  const tasks = traceEvents.filter((e) => e.pid === pid && e.tid === tid && e.ph === 'X' && e.name.endsWith('RunTask'))
    .sort((a, b) => a.ts - b.ts);
  if (!tasks.length) throw new Error("the trace holds no task of the page's main thread");
  return (from, to) => {
    let busy = 0;
    let done = at[from].ts;
    for (const { ts, dur } of tasks) {
      const start = Math.max(ts, done);
      const end = Math.min(ts + dur, at[to].ts);
      if (end <= start) continue;
      busy += end - start;
      done = end;
    }
    return busy / 1000;
  };
}

/** Opens the page in a fresh browser, on one path or the other, for what [then] does with it. */
async function visit(chromium, folder, worker, then) {
  const server = await serve(folder, worker ? ISOLATED : {});
  const browser = await chromium.launch();
  try {
    const page = await (await browser.newContext(PHONE)).newPage();
    const home = `http://127.0.0.1:${server.address().port}/`;
    const cdp = await page.context().newCDPSession(page);
    await cdp.send('Emulation.setCPUThrottlingRate', { rate: SLOWED });
    await page.goto(`${home}meter.js`);
    const slower = await slowing(page);
    await page.goto(home);
    return { side: SIDE[worker], slower, ...await then(page, browser) };
  } finally {
    await browser.close();
    server.close();
  }
}

/** Starts the page, waits for its end, and says what keeps the run from counting. */
async function toTheEnd(page, worker) {
  await page.click('#go');
  await page.waitForFunction(() => document.getElementById('line').textContent === 'Done.', null,
    { timeout: 240000, polling: 500 });
  const ran = await page.evaluate(() => ({ ...(self.truthRan ?? meter.result()), facts: truthFacts(), isolated: crossOriginIsolated }));
  const started = Number(ran.facts.match(/workers started (\d+)/)[1]);
  const wrong = [
    !ran.facts.includes('errors none') && 'errors on the page',
    (ran.isolated !== worker || (started > 0) !== worker) && 'not the path it was meant to take',
    !ran.rate.sound && 'no sound rate',
  ].filter(Boolean);
  return { ...ran, wrong };
}

const play = (chromium, folder, worker) => visit(chromium, folder, worker, async (page, browser) => {
  await page.evaluate(() => {
    const said = self.truthSaid;
    self.truthSaid = (step) => {
      performance.mark(`step:${step}`);
      said(step);
    };
  });
  await browser.startTracing(page, { categories: ['toplevel', 'blink.user_timing'] });
  const { moments, whole, facts, wrong } = await toTheEnd(page, worker);
  const busy = busyBetween(JSON.parse((await browser.stopTracing()).toString()));
  const changes = CHANGES.map((step, i) => {
    const moment = moments.find(({ name }) => name === MOMENT[step]);
    const work = busy(step, CHANGES[i + 1] ?? 'over');
    return { name: moment.name, longest: moment.worst, pictures: moment.shown, work, each: work / moment.shown };
  });
  return { wrong, share: whole.onTime, changes, moments, facts };
});

function told(runs) {
  const own = runs.filter((run) => run.side === SIDE.false);
  const worker = runs.filter((run) => run.side === SIDE.true);
  const row = (what, read, digits = 0) => {
    const [a, b] = [own.map(read), worker.map(read)];
    const apart = Math.min(...a) > Math.max(...b) || Math.max(...a) < Math.min(...b);
    const words = (values) => `${median(values).toFixed(digits)} (${values.map((v) => v.toFixed(digits)).join(', ')})`;
    return [what, words(a), words(b), apart ? 'differs' : 'no difference shown'];
  };
  const rows = [
    ['middle (each run)', 'own thread', 'worker', 'by the rule'],
    row('frames on time, of 100', (run) => run.share, 1),
    row('page slowed against a worker', (run) => run.slower, 1),
    ...own[0].changes.flatMap(({ name }, i) => [
      row(`${name}: longest wait ms`, (run) => run.changes[i].longest),
      row(`${name}: page-thread work ms`, (run) => run.changes[i].work),
      row(`${name}: work ms per picture`, (run) => run.changes[i].each, 1),
    ]),
  ];
  const wide = rows[0].map((_, i) => Math.max(...rows.map((cells) => cells[i].length)));
  return rows.map((cells) => cells.map((cell, i) => cell.padEnd(wide[i])).join('  ').trimEnd()).join('\n');
}

/** One run that counts by the rule; one that does not is told and played again. */
async function counted(once) {
  for (let tried = 1; ; tried++) {
    const run = await once();
    console.log(`${run.side}: ${run.wrong.length ? `thrown away, ${run.wrong.join(', ')}` : 'counts'}`);
    if (!run.wrong.length) return run;
    if (tried === TRIES) throw new Error(`${TRIES} runs in a row did not count\n${run.facts}`);
  }
}

async function main(folder, out) {
  const { chromium } = require('playwright');
  const runs = [];
  for (let turn = 0; turn < RUNS; turn++) {
    for (const worker of [false, true]) runs.push(await counted(() => play(chromium, path.resolve(folder), worker)));
  }
  fs.writeFileSync(out, JSON.stringify(runs, null, 1));
  console.log(told(runs));
}

module.exports = { counted, median, play, toTheEnd, visit };
if (require.main === module) {
  main(...process.argv.slice(2)).catch((error) => {
    console.error(error);
    process.exitCode = 1;
  });
}
