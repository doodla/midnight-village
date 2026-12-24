// meter.js on a page made of a clock: every number it gives is worked out by hand here.
// `node --test tool/phone_truth/meter.test.cjs`; run by `just web-smoke` before the build.
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const makeMeter = require('./meter.js');

const BEAT = 10;

function page() {
  const heard = { page: {}, document: {} };
  const waiting = [];
  let clock = 0;
  const fake = {
    performance: { now: () => clock },
    requestAnimationFrame: (callback) => waiting.push(callback),
    addEventListener: (type, listener) => { heard.page[type] = listener; },
    document: {
      visibilityState: 'visible',
      addEventListener: (type, listener) => { heard.document[type] = listener; },
    },
  };
  const meter = makeMeter(fake);
  return {
    meter,
    fake,
    waiting,
    pass: (ms) => { clock += ms; },
    frame(ms = BEAT) {
      clock += ms;
      const at = clock;
      for (const callback of waiting.splice(0)) callback(at);
    },
    pictures(...gaps) {
      for (const gap of gaps) {
        clock += gap;
        meter.picture();
      }
    },
    touch(at = clock, target = null) {
      heard.page.pointerdown({ timeStamp: at, target });
    },
    show(state) {
      fake.document.visibilityState = state;
      heard.document.visibilitychange();
    },
    async rested() {
      const rest = meter.rest();
      while (waiting.length) this.frame();
      return rest;
    },
    moment: (name) => meter.result().moments.find((m) => m.name === name),
  };
}

test('the rate is the median of 60 gaps with nothing drawn', async () => {
  const p = page();
  assert.equal(await p.rested(), BEAT);
  const { rate } = p.meter.result();
  assert.deepEqual([rate.hz, rate.measured, rate.disturbed], [100, true, false]);
});

test('a picture while the rate is measured starts the count again', async () => {
  const p = page();
  const rest = p.meter.rest();
  for (let i = 0; i < 30; i++) p.frame(25);
  p.meter.picture();
  while (p.waiting.length) p.frame();
  assert.equal(await rest, BEAT);
});

test('a page that never rests still ends its count, and says so', async () => {
  const p = page();
  const rest = p.meter.rest();
  while (p.waiting.length) {
    p.meter.picture();
    p.frame(20);
  }
  assert.equal(await rest, 20);
  assert.equal(p.meter.result().rate.disturbed, true);
});

test('a late picture counts the frames it missed, the first gap too', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.pictures(30, 10, 10, 60, 10);
  p.meter.end('deal');
  const deal = p.moment('deal');
  assert.deepEqual([deal.shown, deal.missed, deal.over50, deal.worst], [5, 7, 1, 60]);
  assert.equal(Math.round(deal.onTime), 42);
});

test('two pictures in one period are one frame, never more than there were', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.pictures(10, 1, 9, 10);
  p.meter.end('deal');
  const deal = p.moment('deal');
  assert.deepEqual([deal.shown, deal.missed], [3, 0]);
});

test('rest between moments is not judged, and the wait before end() is told', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.pictures(10);
  p.pass(300);
  p.meter.end('deal');
  p.pictures(5000, 10);
  p.meter.start('hold');
  p.pictures(10);
  p.meter.end('hold');
  const { whole } = p.meter.result();
  assert.deepEqual([whole.shown, whole.missed, whole.onTime], [2, 0, 100]);
  assert.equal(p.moment('deal').tail, 300);
});

test('a moment without a picture has no share, not a perfect one', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.pass(500);
  p.meter.end('deal');
  assert.equal(p.moment('deal').onTime, null);
  assert.equal(p.meter.line(), 'Nothing moved.');
});

test('moments that overlap count once in the whole', async () => {
  const p = page();
  await p.rested();
  p.meter.start('whole');
  p.meter.start('night-pick');
  p.pictures(10, 10);
  p.meter.start('night-talk');
  p.pictures(10);
  p.meter.end('night-pick');
  p.pictures(20);
  p.meter.end('night-talk');
  p.meter.end('whole');
  assert.equal(p.moment('night-pick').shown, 3);
  assert.deepEqual([p.moment('night-talk').shown, p.moment('night-talk').missed], [2, 1]);
  const { whole, moments } = p.meter.result();
  assert.deepEqual([whole.shown, whole.missed, moments.length], [4, 1, 2]);
});

test('a touch is timed from its own event to the first picture after it, at rest too', async () => {
  const p = page();
  await p.rested();
  p.pass(100);
  p.touch(p.fake.performance.now() - 15);
  p.pictures(25, 10);
  p.meter.start('hold');
  p.touch();
  p.pictures(30);
  p.meter.end('hold');
  const { whole } = p.meter.result();
  assert.deepEqual([whole.touch.count, whole.touch.median, whole.touch.worst], [2, 35, 40]);
  assert.deepEqual([p.moment('hold').touch.count, p.moment('hold').touch.worst], [1, 30]);
});

test('a touch nothing answers is counted, and the page\'s own buttons are not', async () => {
  const p = page();
  await p.rested();
  p.touch(undefined, { closest: () => ({}) });
  p.touch();
  p.pictures(1500);
  const { whole } = p.meter.result();
  assert.deepEqual([whole.touch.count, whole.touch.unanswered], [0, 1]);
});

test('a hidden page counts nothing', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.pictures(10);
  p.touch();
  p.show('hidden');
  p.pictures(800);
  p.show('visible');
  p.pictures(4000, 10);
  p.meter.end('deal');
  const deal = p.moment('deal');
  assert.deepEqual([deal.shown, deal.missed, deal.worst, deal.hidden], [2, 0, 10, true]);
  assert.equal(p.meter.result().whole.touch.count, 0);
});

test('script time goes to the picture it made, handed over in its frame or after it', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.fake.requestAnimationFrame(() => { p.pass(4); p.meter.picture(); p.pass(2); });
  p.frame();
  p.fake.requestAnimationFrame(() => p.pass(3));
  p.frame();
  p.pass(5);
  p.meter.work(5);
  p.meter.picture();
  p.meter.end('deal');
  const { script } = p.moment('deal');
  assert.deepEqual([script.count, script.median, script.worst], [2, 7, 8]);
});

test('a new run starts from nothing and keeps the rate', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.pictures(50);
  p.meter.reset();
  const { rate, moments, whole } = p.meter.result();
  assert.deepEqual([rate.period, moments.length, whole.shown], [BEAT, 0, 0]);
});

test('the words: never rounded up to 100, and a table a person can paste', async () => {
  const p = page();
  await p.rested();
  p.meter.start('vote-end');
  p.pictures(...Array(999).fill(10), 20);
  p.meter.end('vote-end');
  assert.equal(p.meter.line(), 'Smooth: 99 of 100 frames on time');
  const lines = p.meter.text().split('\n');
  assert.match(lines[1], /^Screen at rest: 100 a second \(10\.00 ms\); the run's median gap: 10\.00 ms$/);
  assert.match(lines[3], /^vote-end +99 +1 +0 +20/);
  assert.match(lines.at(-1), /^whole /);
});

test('the words: a freeze after the last picture is told, a short one is not', async () => {
  const p = page();
  await p.rested();
  for (const [name, freeze] of [['deal', 50], ['hold', 400]]) {
    p.meter.start(name);
    p.pictures(10, 10);
    p.pass(freeze);
    p.meter.end(name);
  }
  const lines = p.meter.text().split('\n');
  assert.match(lines.find((l) => l.startsWith('hold')), / 400 ms from the last picture to the end$/);
  assert.doesNotMatch(lines.find((l) => l.startsWith('deal')), /last picture/);
});

test('the words: a run at another rate than at rest says so, from a fifth on', async () => {
  for (const [gap, said] of [[12, false], [8, false], [13, true], [7, true], [20, true]]) {
    const p = page();
    await p.rested();
    p.meter.start('deal');
    p.pictures(gap, gap, gap);
    p.meter.end('deal');
    assert.equal(p.meter.result().rate.changed, said, `${gap} ms`);
    assert.equal(p.meter.text().includes(`Pictures came every ${gap} ms`), said, `${gap} ms`);
  }
});

test('at rest it asks the page for no frame', async () => {
  const p = page();
  await p.rested();
  p.meter.start('deal');
  p.pictures(10);
  p.meter.end('deal');
  p.touch();
  assert.equal(p.waiting.length, 0);
});
