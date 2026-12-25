// What a screen of the app costs at a change when it is built there, and when it was ready before
// (slide_scene.dart): today's talk with ten players, and the end board, sliding in as one.
// usage, from frontend/: ../tool/heavy.py --alone -- node tool/phone_truth/slide.cjs <folder> <out.json>
//
// THE RULE, written before the first run:
// - The same folder, browser and phone as paths.cjs, slowed 4 times. Each run is a fresh page that
//   plays one slide. Five runs a side, in turns: built at the change, ready before; for the talk,
//   then the end board; on the page's own thread, then with the worker.
// - Two measures. (1) The worst frame's script ms: the largest script ms meter.js gives the slide,
//   the page's own count. (2) The worst frame's build, layout and paint, by Flutter's own clock.
//   Neither holds the drawing itself (the raster), whichever thread does it.
// - Told: the median and the range of the five. Two sides differ only if all five of one lie beyond
//   all five of the other. A run counts as in paths.cjs.
// - A fresh page has played no game, so its code is colder than a phone's at its first talk. The same
//   script ms from the whole game (paths.cjs, `moments`) stands beside it.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { counted, median, toTheEnd, visit } = require('./paths.cjs');

const RUNS = 5;
const SCREENS = ['talk', 'end'];
const WAYS = ['change', 'ready'];

const slide = (chromium, folder, worker, scene) => visit(chromium, folder, worker, async (page) => {
  await page.evaluate((name) => { self.truthScene = name; }, scene);
  const { moments, facts, wrong } = await toTheEnd(page, worker);
  const [moment] = moments;
  const frames = await page.evaluate(() => JSON.parse(self.truthFrames));
  return { scene, wrong, script: moment.script.worst, build: Math.max(...frames), frames, moment, facts };
});

function told(runs) {
  const of = (side, scene, read) => runs.filter((run) => run.side === side && run.scene === scene).map(read);
  const words = (values) => `${median(values).toFixed(0)} (${Math.min(...values).toFixed(0)} to ${Math.max(...values).toFixed(0)})`;
  const lines = [];
  for (const side of new Set(runs.map((run) => run.side))) {
    for (const screen of SCREENS) {
      for (const [what, read] of [['script ms', (run) => run.script], ['build, layout, paint ms', (run) => run.build]]) {
        const [change, ready] = WAYS.map((way) => of(side, `${screen}-${way}`, read));
        const apart = Math.min(...change) > Math.max(...ready) || Math.max(...change) < Math.min(...ready);
        lines.push(`${side}, ${screen}, worst frame's ${what}: at the change ${words(change)}, ready ${words(ready)}: `
          + (apart ? 'differs' : 'no difference shown'));
      }
    }
  }
  return lines.join('\n');
}

async function main(folder, out) {
  const { chromium } = require('playwright');
  const runs = [];
  for (const worker of [false, true]) {
    for (const screen of SCREENS) {
      for (let turn = 0; turn < RUNS; turn++) {
        for (const way of WAYS) {
          runs.push(await counted(() => slide(chromium, path.resolve(folder), worker, `${screen}-${way}`)));
        }
      }
    }
  }
  fs.writeFileSync(out, JSON.stringify(runs, null, 1));
  console.log(told(runs));
}

module.exports = { slide };
if (require.main === module) {
  main(...process.argv.slice(2)).catch((error) => {
    console.error(error);
    process.exitCode = 1;
  });
}
