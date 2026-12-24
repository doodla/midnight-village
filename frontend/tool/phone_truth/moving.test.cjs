// moving.js with the real meter on a page made of a clock: what counts as moving.
// `node --test tool/phone_truth/moving.test.cjs`; run by `just web-smoke` before the build.
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const makeMeter = require('./meter.js');
const makeMoving = require('./moving.js');

async function played() {
  let clock = 0;
  let frames = [];
  let timers = [];
  const heard = [];
  const fake = {
    performance: { now: () => clock },
    requestAnimationFrame: (callback) => frames.push(callback),
    setTimeout: (callback, ms) => {
      const timer = { callback, at: clock + ms };
      timers.push(timer);
      return timer;
    },
    clearTimeout: (timer) => { timers = timers.filter((other) => other !== timer); },
    addEventListener: (type, listener) => heard.push(listener),
    document: { visibilityState: 'visible', addEventListener: () => {} },
  };
  const pass = (ms) => {
    for (let i = 0; i < ms; i++) {
      clock++;
      for (const timer of timers.filter(({ at }) => at <= clock)) {
        timers = timers.filter((other) => other !== timer);
        timer.callback();
      }
    }
  };
  const tick = () => {
    pass(10);
    const due = frames;
    frames = [];
    for (const callback of due) callback(clock);
  };
  const meter = makeMeter(fake);
  const rest = meter.rest();
  while (frames.length) tick();
  await rest;
  const moving = makeMoving(fake, meter);
  const moves = (count, late = 0) => {
    const draw = (left) => fake.requestAnimationFrame(() => {
      if (left > 1) draw(left - 1);
      pass(late);
      moving.picture();
    });
    draw(count);
    for (let i = 0; i < count; i++) tick();
  };
  return {
    moving, moves, pass, fake, tick,
    touch: () => { for (const listener of heard) listener({ timeStamp: clock, target: null }); },
    moment: (name) => meter.result().moments.find((moment) => moment.name === name),
    whole: () => meter.result().whole,
  };
}

test('standing still is in no share, however long', async () => {
  const p = await played();
  p.moving.step('deal');
  p.pass(3000);
  p.moves(5);
  p.pass(9000);
  p.moves(5);
  p.pass(9000);
  const deal = p.moment('deal');
  assert.deepEqual([deal.runs, deal.shown, deal.missed, deal.worst], [2, 10, 0, 10]);
  assert.ok(p.moving.still());
});

test('a slow first picture counts from the asking', async () => {
  const p = await played();
  p.moving.step('talk');
  p.moves(1, 180);
  p.pass(1000);
  const change = p.moment('night-talk');
  assert.deepEqual([change.shown, change.missed, change.worst], [1, 18, 190]);
});

test('the first picture of a change is told apart from those after it', async () => {
  const p = await played();
  p.moving.step('talk');
  p.moves(1, 180);
  p.pass(1000);
  p.moves(3, 20);
  p.pass(1000);
  assert.deepEqual(p.moving.starts(), { 'night-talk': { first: 190, later: 30 } });
  assert.equal(p.moment('night-talk').worst, 190);
});

test('a picture that comes long after its frame is waited for', async () => {
  const p = await played();
  p.moving.step('vote');
  p.fake.requestAnimationFrame(() => {});
  p.tick();
  p.pass(300);
  p.moving.picture();
  p.pass(100);
  assert.equal(p.moment('talk-vote').worst, 310);
});

test('a touch gives what follows its own moment, until the next step', async () => {
  const p = await played();
  p.moving.step('night');
  p.moves(3);
  p.pass(500);
  p.touch();
  p.moves(4);
  p.pass(500);
  p.moving.step('talk');
  p.moves(2);
  p.pass(500);
  assert.deepEqual(
    ['card-night', 'night-pick', 'night-talk'].map((name) => p.moment(name).shown), [3, 4, 2]);
  assert.equal(p.whole().shown, 9);
});

test('the page is told of every stretch, measured or not, and of each moment once', async () => {
  const p = await played();
  const told = [];
  p.moving.onMoving = () => told.push('moving');
  p.moving.onStill = () => told.push('still');
  p.moving.onMoment = (name) => told.push(name);
  p.moves(3);
  p.pass(500);
  p.moving.step('vote');
  p.moves(3);
  p.touch();
  p.touch();
  p.moves(3);
  p.pass(500);
  assert.deepEqual(told, ['moving', 'still', 'talk-vote', 'moving', 'vote-pick', 'still']);
});

test('nothing is measured before the first step or after the last', async () => {
  const p = await played();
  p.moves(5);
  p.pass(500);
  p.moving.step('table');
  p.moving.step('over');
  p.moves(5);
  p.pass(500);
  assert.equal(p.whole().shown, 0);
});
